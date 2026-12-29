pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Widgets
import UniversalOS.Kit
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.sidebarRight
import qs.modules.ii.overview

/**
 * Unified morphing Liquid Glass top bar.
 *
 * At rest: full-width 38px floating Liquid Glass top bar (Global Menu left, Clock+Music center,
 * Status+Battery right, plus room for future trigger slots).
 * When ANY top panel opens (via hover, click, or shortcut like Super+M / Super+N):
 * THIS SAME Liquid Glass surface smoothly morphs its (x, width, height, radius) into the
 * target floating panel at its aligned position (center, right, left, or custom X), with
 * live Hyprland Liquid Glass refraction tracking every frame.
 *
 * To add future floating panels:
 *   1. Add a trigger in IslandHeader calling TopPanelManager.setTriggerHovered("myId", ...) / toggle("myId", ...).
 *   2. Add a case in specFor(id) and a child/Loader inside panelHolder below.
 */
Item {
    id: root

    property ShellScreen screenData: null
    property bool windowVisible: true
    property var monitorData: null

    readonly property bool isActiveScreen: TopPanelManager.activeScreen === null || TopPanelManager.activeScreen === root.screenData
    readonly property bool open: TopPanelManager.isOpen && root.isActiveScreen
    readonly property string activePanel: root.open ? TopPanelManager.activePanel : ""
    property string shownPanel: ""

    onActivePanelChanged: {
        if (root.activePanel.length > 0)
            root.shownPanel = root.activePanel;
    }

    // Preload Control Center after shell settles so morphing into Super+N is instant
    property bool settled: false
    Timer {
        interval: 3500
        running: true
        onTriggered: root.settled = true
    }

    readonly property bool peekShowing: IslandController.transientShowing && !root.open
    readonly property string headerState: root.peekShowing ? IslandController.transientState : "idle"
    readonly property var headerGeometry: IslandController.geometryFor(root.headerState)

    readonly property real screenW: root.screenData?.width ?? 1920
    readonly property real screenH: root.screenData?.height ?? 1080
    readonly property real horizontalMargin: Math.max(Config.options.island.topMargin, 8)
    readonly property real restingWidth: Math.max(200, root.screenW - 2 * root.horizontalMargin)

    readonly property real controlWidth: Kit.tokens.height.action * 7 + Kit.tokens.space.s * 6 + Kit.tokens.space.l * 2
    readonly property real controlMaxHeight: Math.max(260, root.screenH - IslandController.effectiveTopMargin - 24)
    readonly property real controlHeight: Math.min(root.controlMaxHeight, Math.max(240, controlLoader.item?.implicitHeight ?? 520))

    // Extensible panel geometry registry
    function specFor(panelId) {
        const lg = Appearance.liquidGlass.enabled;
        switch (panelId) {
        case "workspaces":
            return {
                align: "left",
                width: Math.min(Math.max(workspacesLoader.item?.implicitWidth ?? 520, GlobalMenu.actionBarWidth + 72), root.restingWidth),
                height: Math.min((workspacesLoader.item?.implicitHeight ?? 260) + 6, root.controlMaxHeight),
                radius: lg ? 26 : 22
            };
        case "shelf":
            return {
                align: "center",
                width: Math.min(Math.max(shelfSheet.implicitWidth, 560), root.restingWidth),
                height: Math.min(shelfSheet.implicitHeight + 38, root.controlMaxHeight),
                radius: lg ? 28 : 22
            };
        case "center":
            return {
                align: "center",
                width: Math.min(centerSheet.implicitWidth, root.restingWidth),
                height: Math.min(centerSheet.implicitHeight, root.controlMaxHeight),
                radius: lg ? 28 : 22
            };
        case "control":
            return {
                align: "right",
                width: Math.min(root.controlWidth, root.restingWidth),
                height: Math.min(root.controlMaxHeight, root.controlHeight + 42),
                radius: lg ? 38 : 30
            };
        case "notifications":
            return {
                align: "right",
                width: Math.min(notifSheet.implicitWidth, root.restingWidth),
                height: Math.min(root.controlMaxHeight, notifSheet.implicitHeight + 42),
                radius: lg ? 38 : 30
            };
        case "media":
            return {
                align: "center",
                width: Math.min(Math.max(mediaSheet.implicitWidth, 560), root.restingWidth),
                height: Math.min(mediaSheet.implicitHeight + 38, root.controlMaxHeight),
                radius: lg ? 28 : 22
            };
        default:
            return {
                align: "center",
                width: root.restingWidth,
                height: 38,
                radius: root.headerGeometry.r
            };
        }
    }

    readonly property bool keepHeaderStrip: root.open && !(root.activePanel === "center" && TopPanelManager.centerView === "record")
    readonly property bool menuShrunk: GlobalMenu.barActive && root.isActiveScreen && !root.open
    readonly property bool barHoverBoost: !root.open && (morphHover.hovered || GlobalMenu.barActive)
    readonly property real barHeight: root.barHoverBoost ? 42 : 38
    readonly property var activeSpec: root.specFor(root.activePanel)
    readonly property real targetWidth: root.open
        ? root.activeSpec.width
        : (root.menuShrunk && GlobalMenu.actionBarWidth > 0
            ? Math.min(root.restingWidth, Math.max(150, GlobalMenu.actionBarWidth + 68))
            : root.restingWidth)
    readonly property real promptHeight: root.peekShowing && root.headerState === "notAnswering" ? 108 : 0
    readonly property real targetHeight: root.open ? root.activeSpec.height : (root.barHeight + root.promptHeight)
    readonly property real targetRadius: root.open
        ? root.activeSpec.radius
        : (Appearance.liquidGlass.enabled ? root.barHeight / 2 : root.headerGeometry.r)
    readonly property real targetX: {
        if (!root.open)
            return root.horizontalMargin;
        const w = root.targetWidth;
        const align = root.activeSpec.align ?? "center";
        if (align === "left")
            return root.horizontalMargin;
        if (align === "right")
            return Math.max(root.horizontalMargin, root.screenW - w - root.horizontalMargin);
        if (align === "custom")
            return Math.min(Math.max(root.activeSpec.customX ?? root.horizontalMargin, root.horizontalMargin), Math.max(root.horizontalMargin, root.screenW - w - root.horizontalMargin));
        return Math.round((root.screenW - w) / 2);
    }

    readonly property int geometryDuration: root.open
        ? Appearance.animationCurves.expressiveDefaultSpatialDuration
        : (root.menuShrunk
            ? 360
            : ((root.peekShowing || root.barHoverBoost) ? Appearance.animationCurves.expressiveFastSpatialDuration : 260))
    readonly property list<real> geometryCurve: root.open
        ? Appearance.animationCurves.expressiveDefaultSpatial
        : (root.menuShrunk
            ? Appearance.animationCurves.emphasizedDecel
            : ((root.peekShowing || root.barHoverBoost) ? Appearance.animationCurves.expressiveFastSpatial : Appearance.animationCurves.emphasizedDecel))

    readonly property real targetY: IslandController.effectiveTopMargin - (root.open ? 0 : (root.barHeight - 38) / 2)

    // Animated morph geometry — single Liquid Glass silhouette transforms smoothly between bar and panel
    x: root.targetX
    y: root.targetY
    width: root.targetWidth
    height: root.targetHeight
    property real radius: root.targetRadius
    property real fillet: root.open ? 0 : root.headerGeometry.f

    Behavior on x {
        NumberAnimation {
            duration: root.geometryDuration
            easing.type: Easing.BezierSpline
            easing.bezierCurve: root.geometryCurve
        }
    }
    Behavior on y {
        NumberAnimation {
            duration: root.geometryDuration
            easing.type: Easing.BezierSpline
            easing.bezierCurve: root.geometryCurve
        }
    }
    Behavior on width {
        NumberAnimation {
            duration: root.open ? Appearance.animationCurves.expressiveDefaultSpatialDuration : (root.menuShrunk ? 340 : 260)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: root.open
                ? Appearance.animationCurves.expressiveDefaultSpatial
                : Appearance.animationCurves.emphasizedDecel
        }
    }
    Behavior on height {
        NumberAnimation {
            duration: root.geometryDuration
            easing.type: Easing.BezierSpline
            easing.bezierCurve: root.geometryCurve
        }
    }
    Behavior on radius {
        NumberAnimation {
            duration: root.geometryDuration
            easing.type: Easing.BezierSpline
            easing.bezierCurve: root.geometryCurve
        }
    }

    // Keyboard focus when opened by hotkey/click
    focus: root.open && TopPanelManager.pinned
    Keys.onPressed: event => {
        if (!root.open)
            return;
        if (event.key === Qt.Key_Escape) {
            TopPanelManager.close();
            event.accepted = true;
            return;
        }
        if (root.activePanel === "center")
            centerSheet.handleKey(event);
        else if (root.activePanel === "workspaces") {
            if (event.key === Qt.Key_Left) {
                Hyprland.dispatch('hl.dsp.focus({workspace = "r-1"})');
                event.accepted = true;
            } else if (event.key === Qt.Key_Right) {
                Hyprland.dispatch('hl.dsp.focus({workspace = "r+1"})');
                event.accepted = true;
            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                TopPanelManager.close();
                event.accepted = true;
            }
        }
    }

    // Parent HoverHandler keeps hover true over every child button/slider inside the morphed panel
    HoverHandler {
        id: morphHover
        onHoveredChanged: {
            TopPanelManager.morphContainerHovered = hovered;
            if (root.open)
                TopPanelManager.setPanelHovered(root.activePanel, hovered);
        }
    }

    Component.onDestruction: {
        if (morphHover.hovered)
            TopPanelManager.morphContainerHovered = false;
    }

    onOpenChanged: {
        TopPanelManager.morphContainerHovered = morphHover.hovered;
        if (root.open) {
            TopPanelManager.setPanelHovered(root.activePanel, morphHover.hovered);
            if (TopPanelManager.pinned)
                root.forceActiveFocus();
        } else {
            TopPanelManager.setPanelHovered(root.shownPanel, false);
        }
    }

    // Single live Liquid Glass surface tracking root.x / root.width / root.height EVERY frame
    DockedRect {
        id: background
        anchors.fill: parent
        visible: !GlobalStates.gridOver
        floating: Appearance.liquidGlass.enabled
        glassMode: Appearance.liquidGlass.mode
        darkMode: Appearance.liquidGlass.isDark
        optics: root.open ? Appearance.liquidGlass.panelOptics : Appearance.liquidGlass.rodOptics
        useCompositorPlugin: Appearance.liquidGlass.enabled && root.windowVisible && !GlobalStates.gridOver
        compositorId: "shell:island:" + (root.screenData?.name ?? "default")
        compositorMonitor: root.screenData?.name ?? ""
        compositorX: (root.monitorData?.x ?? 0) + root.x
        compositorY: (root.monitorData?.y ?? 0) + root.y
        shadowEnabled: root.open
        interactive: false
        designUnit: 0.85
        hoverWobble: false
        dropletEnabled: false
        dropletAngle: 0.0
        dropletSizeRatio: 0.36
        cornerRadius: root.radius
        fillet: Appearance.liquidGlass.enabled ? 0 : root.fillet
        color: IslandController.bodyColor
        Behavior on color {
            enabled: !background.floating
            ColorAnimation {
                duration: Appearance.animationCurves.expressiveDefaultEffectsDuration
            }
        }
        borderWidth: 0
    }

    // Bar background interactions (volume wheel, middle-click media, click peek to dismiss)
    MouseArea {
        id: barMouseArea
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton
        onWheel: event => {
            if (root.open) {
                event.accepted = false;
                return;
            }
            if (event.angleDelta.y > 0)
                Audio.incrementVolume();
            else if (event.angleDelta.y < 0)
                Audio.decrementVolume();
        }
        onClicked: event => {
            if (event.button === Qt.MiddleButton && !root.open) {
                MprisController.togglePlaying();
                return;
            }
            if (root.peekShowing)
                root.handlePeekClick();
        }
    }

    function handlePeekClick() {
        const path = IslandController.transientState === "download" ? (IslandController.payload?.path ?? "") : "";
        if (path.length > 0)
            Quickshell.execDetached(["xdg-open", path]);
        if (IslandController.transientState === "activity")
            IslandController.demoteActivity();
        if (IslandController.transientState === "notAnswering")
            return;
        if (IslandController.transientState === "wallpaper") {
            IslandController.wallpaperUndo();
            return;
        }
        if (IslandController.transientState === "flow") {
            Dictation.cancel();
            IslandController.dismiss();
            return;
        }
        IslandController.dismiss();
    }

    // Dragging files over the resting top bar morphs it into the center DropShelf panel
    DropArea {
        anchors.fill: parent
        enabled: !root.open
        keys: ["text/uri-list"]
        onEntered: drag => {
            drag.accepted = drag.hasUrls;
            if (!drag.accepted)
                return;
            TopPanelManager.open("shelf", root.screenData, false, false);
        }
        onDropped: drop => {
            if (drop.hasUrls) {
                const vpnFiles = drop.urls.filter(u => Vpn.isVpnFile(u));
                for (const u of vpnFiles)
                    Vpn.importFile(u);
                const rest = drop.urls.filter(u => !Vpn.isVpnFile(u));
                if (rest.length > 0)
                    DropShelf.addItems(rest);
                drop.accept();
            } else {
                drop.accepted = false;
            }
        }
    }

    ClippingRectangle {
        id: contentHolder
        anchors.fill: parent
        color: "transparent"
        radius: root.radius

        // Responsive cursor spotlight that softly illuminates the Liquid Glass around the pointer
        CursorGlow {
            z: 0
            glowSize: 220
            cursorX: morphHover.point.position.x
            cursorY: morphHover.point.position.y
            active: morphHover.hovered && !GlobalStates.gridOver
        }

        Loader {
            id: sandLayer
            anchors.fill: parent
            active: Dictation.active
            source: "SandLayer.qml"
            onStatusChanged: IslandController.sandReady = status === Loader.Ready
        }

        // Layer 1: Top bar header (stays visible for paired panels: Workspaces+ActionBar & Control+Notifications)
        Item {
            id: headerWrap
            z: 2
            anchors.top: parent.top
            anchors.topMargin: (root.keepHeaderStrip && (root.activePanel === "control" || root.activePanel === "notifications")) ? 6 : 0
            anchors.left: parent.left
            anchors.right: parent.right
            height: root.open ? 38 : Math.min(root.barHeight, Math.max(38, root.height - root.promptHeight))
            opacity: (root.open && !root.keepHeaderStrip) ? 0 : 1
            visible: opacity > 0.01
            enabled: !root.open || root.keepHeaderStrip

            Behavior on anchors.topMargin {
                NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
            }

            Behavior on opacity {
                NumberAnimation {
                    duration: root.open ? 110 : 180
                    easing.type: Easing.OutCubic
                }
            }

            IslandHeader {
                id: header
                anchors.fill: parent
                notchState: root.headerState
                screenData: root.screenData
            }
        }

        // Layer 2: Active morphed panel content (fades & scales cleanly in from top)
        Item {
            id: panelHolder
            anchors.fill: parent
            opacity: root.open ? 1 : 0
            scale: root.open ? 1 : 0.88
            transformOrigin: Item.Top
            visible: opacity > 0.01

            Behavior on opacity {
                NumberAnimation {
                    duration: root.open ? 220 : 130
                    easing.type: Easing.OutCubic
                }
            }
            Behavior on scale {
                Anim {}
            }

            // Panel "shelf" (Independent DropShelf pill left of clock)
            IslandShelfSheet {
                id: shelfSheet
                anchors.fill: parent
                anchors.topMargin: 38
                opacity: root.shownPanel === "shelf" ? 1 : 0
                visible: opacity > 0.01
                enabled: root.shownPanel === "shelf"
                active: (root.open || panelHolder.opacity > 0.01) && root.shownPanel === "shelf"
                Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
            }

            // Panel "center" (Super + Space / Calendar / Recents / Record)
            IslandCenterSheet {
                id: centerSheet
                anchors.fill: parent
                screenData: root.screenData
                opacity: root.shownPanel === "center" ? 1 : 0
                visible: opacity > 0.01
                enabled: root.shownPanel === "center"
                active: (root.open || panelHolder.opacity > 0.01) && root.shownPanel === "center"
                Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
            }

            // Panel "control" (Super + N / Control Center)
            Loader {
                id: controlLoader
                anchors.fill: parent
                anchors.topMargin: 42
                opacity: root.shownPanel === "control" ? 1 : 0
                visible: opacity > 0.01
                enabled: root.shownPanel === "control"
                active: (root.settled && Config?.options.sidebar.keepRightSidebarLoaded)
                    || ((root.open || panelHolder.opacity > 0.01) && root.shownPanel === "control")
                Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

                sourceComponent: SidebarRightContent {
                    embedded: true
                    sidebarWidth: root.controlWidth
                    maxHeight: root.controlMaxHeight
                    compositorEnabled: false
                    compositorMonitor: root.screenData?.name ?? ""
                }
            }

            // Panel "notifications" (Top-right bell button / Notification Center)
            IslandNotificationsSheet {
                id: notifSheet
                anchors.fill: parent
                anchors.topMargin: 42
                maxHeight: Math.min(root.controlMaxHeight, Math.round(root.screenH * 0.58))
                opacity: root.shownPanel === "notifications" ? 1 : 0
                visible: opacity > 0.01
                enabled: root.shownPanel === "notifications"
                Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
            }

            // Panel "media" (Independent music pill next to clock / Playback controls)
            IslandMediaSheet {
                id: mediaSheet
                anchors.fill: parent
                anchors.topMargin: 38
                opacity: root.shownPanel === "media" ? 1 : 0
                visible: opacity > 0.01
                enabled: root.shownPanel === "media"
                active: (root.open || panelHolder.opacity > 0.01) && root.shownPanel === "media"
                Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
            }

            // Panel "workspaces" (Super + Tab / top-left grid_view button)
            Loader {
                id: workspacesLoader
                anchors.fill: parent
                opacity: root.shownPanel === "workspaces" ? 1 : 0
                visible: opacity > 0.01
                enabled: root.shownPanel === "workspaces"
                active: root.settled || ((root.open || panelHolder.opacity > 0.01) && root.shownPanel === "workspaces")
                Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                sourceComponent: OverviewWidget {
                    embedded: true
                    screen: root.screenData
                }
            }
        }

        // Rare "app not answering" prompt under the resting bar
        Item {
            id: promptBody
            anchors.top: headerWrap.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            height: 108
            readonly property var n: IslandController.notAnswering
            readonly property int secs: IslandController.notAnsweringFor
            visible: opacity > 0
            opacity: root.promptHeight > 0 ? 1 : 0
            Behavior on opacity {
                Anim { type: Anim.DefaultEffects }
            }
            Column {
                x: 28
                y: 6
                spacing: 4
                StyledText {
                    text: `${promptBody.n?.name ?? ""} isn't answering`
                    font.pixelSize: 17
                    font.weight: Font.DemiBold
                    color: IslandController.contentColor
                }
                StyledText {
                    text: {
                        const s = Math.max(1, promptBody.secs);
                        if (s < 60)
                            return s === 1 ? "It stopped 1 second ago." : `It stopped ${s} seconds ago.`;
                        const m = Math.round(s / 60);
                        return m === 1 ? "It stopped 1 minute ago." : `It stopped ${m} minutes ago.`;
                    }
                    font.pixelSize: 14
                    color: IslandController.subtextColor
                }
            }
            Row {
                x: 28
                y: 58
                spacing: 10
                Repeater {
                    model: [
                        { label: "Wait", which: "wait" },
                        { label: "Close it", which: "close" }
                    ]
                    delegate: Item {
                        id: promptBtn
                        required property var modelData
                        width: btnLabel.implicitWidth + 36
                        height: btnLabel.implicitHeight + 18
                        scale: btnArea.pressed ? 0.96 : 1
                        Behavior on scale { Anim { type: Anim.FastEffects } }
                        Rectangle {
                            anchors.fill: parent
                            radius: height / 2
                            color: "transparent"
                            border.width: 1.5
                            border.color: btnArea.containsMouse ? Tacit.inkMain : Tacit.inkSec
                            Behavior on border.color { Anim { type: Anim.FastEffects } }
                        }
                        StyledText {
                            id: btnLabel
                            anchors.centerIn: parent
                            text: promptBtn.modelData.label
                            font.pixelSize: 15
                            font.weight: Font.DemiBold
                            color: Tacit.inkMain
                        }
                        MouseArea {
                            id: btnArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: IslandController.answerNotAnswering(promptBtn.modelData.which)
                        }
                    }
                }
            }
        }
    }
}
