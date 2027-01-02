import QtQuick
import Quickshell
import Quickshell.Io
import qs
import UniversalOS.Libs
import UniversalOS.Libs.Functions
import UniversalOS.Native
import qs.modules.common.widgets.widgetCanvas

AbstractWidget {
    id: root

    required property string configEntryName
    required property int screenWidth
    required property int screenHeight
    required property int scaledScreenWidth
    required property int scaledScreenHeight
    required property real wallpaperScale

    property Item wallpaperItem: null

    property bool visibleWhenLocked: Config.options.lock.showWidgets
    property var configEntry: Config.options.background.widgets[configEntryName]
    property string placementStrategy: configEntry.placementStrategy
    property real targetX: Math.max(0, Math.min(configEntry.x, scaledScreenWidth - width))
    property real targetY : Math.max(0, Math.min(configEntry.y, scaledScreenHeight - height))
    x: targetX
    y: targetY
    visible: opacity > 0
    opacity: (GlobalStates.screenLocked && !visibleWhenLocked) ? 0 : 1
    Behavior on opacity {
        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
    }
    scale: (draggable && containsPress) ? 1.05 : 1
    Behavior on scale {
        animation: Appearance.animation.elementResize.numberAnimation.createObject(this)
    }

    draggable: placementStrategy === "free" && !Config.options.background.widgetsLocked
    function restoreXYBinding() {
        root.x = Qt.binding(() => root.targetX);
        root.y = Qt.binding(() => root.targetY);
    }

    function commitPosition() {
        configEntry.x = root.x;
        configEntry.y = root.y;
        root.targetX = Qt.binding(() => Math.max(0, Math.min(configEntry.x, scaledScreenWidth - width)));
        root.targetY = Qt.binding(() => Math.max(0, Math.min(configEntry.y, scaledScreenHeight - height)));
        root.restoreXYBinding();
    }

    onReleased: root.commitPosition()

    property bool needsColText: false
    property color dominantColor: Appearance.colors.colPrimary
    property bool dominantColorIsDark: dominantColor.hslLightness < 0.5
    property color colText: {
        const onNormalBackground = (GlobalStates.screenLocked && Config.options.lock.blur.enable)
        const adaptiveColor = ColorUtils.colorWithLightness(Appearance.colors.colPrimary, (dominantColorIsDark ? 0.8 : 0.12))
        return onNormalBackground ? Appearance.colors.colOnLayer0 : adaptiveColor;
    }

    property bool wallpaperIsVideo: Config.options.background.wallpaperPath.endsWith(".mp4") || Config.options.background.wallpaperPath.endsWith(".webm") || Config.options.background.wallpaperPath.endsWith(".mkv") || Config.options.background.wallpaperPath.endsWith(".avi") || Config.options.background.wallpaperPath.endsWith(".mov")
    property string wallpaperPath: wallpaperIsVideo ? Config.options.background.thumbnailPath : Config.options.background.wallpaperPath
    
    onWallpaperPathChanged: refreshPlacementIfNeeded()
    onPlacementStrategyChanged: refreshPlacementIfNeeded()
    Connections {
        target: Config
        function onReadyChanged() { refreshPlacementIfNeeded() }
    }
    property int regionReqSeq: 0
    property string regionReqId: ""
    property int regionContentWidth: 300
    property int regionContentHeight: 300
    property int regionHorizontalPadding: 200
    property int regionVerticalPadding: 200
    function refreshPlacementIfNeeded() {
        if (!Config.ready) return;
        if (root.placementStrategy === "free" && !root.needsColText) return;
        root.regionReqSeq++;
        root.regionReqId = `lbr-${root.configEntryName}-${root.regionReqSeq}`;
        NativeImage.findLeastBusyRegion(
            root.regionReqId,
            FileUtils.trimFileProtocol(root.wallpaperPath),
            root.regionContentWidth,
            root.regionContentHeight,
            Math.round(root.scaledScreenWidth),
            Math.round(root.scaledScreenHeight),
            10,
            "fill",
            root.regionHorizontalPadding,
            root.regionVerticalPadding,
            root.placementStrategy === "mostBusy"
        );
    }
    Connections {
        target: NativeImage
        function onLeastBusyRegionReady(requestId, parsedContent) {
            if (requestId !== root.regionReqId || !parsedContent || parsedContent.center_x === undefined) return;
            root.dominantColor = parsedContent.dominant_color || Appearance.colors.colPrimary;
            if (root.placementStrategy === "free") return;
            root.targetX = parsedContent.center_x * root.wallpaperScale - root.width / 2;
            root.targetY = parsedContent.center_y * root.wallpaperScale - root.height / 2;
        }
    }
}