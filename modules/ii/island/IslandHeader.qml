pragma ComponentBehavior: Bound

import QtQuick
import Qt5Compat.GraphicalEffects
import Quickshell
import Quickshell.Widgets
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import UniversalOS.LiquidGlass 1.0

/**
 * The 34px header: [left wing]  time · status glyph  [right wing].
 * The time is our camera - it never leaves the centre (boring.notch ContentView.swift
 * MusicLiveActivity / InlineHUD: album art left, spectrum right, HUD icon left, bar right).
 * Only the wings change with the state; they crossfade, the centre never moves.
 */
Item {
    id: root

    // "idle", "open", "recordSheet" (the recording's choice or card), or a peek name.
    property string notchState: "idle"
    property string loadedState: "idle"
    property ShellScreen screenData: null
    readonly property real wing: IslandController.wingFor(root.loadedState)
    readonly property string glyph: IslandController.ambientGlyph
    readonly property bool isDot: root.glyph === "circle"
    // a peek shows its point: the time and the status glyph step back to meta
    readonly property bool pointShown: !["idle", "open", "notAnswering", "recordSheet"].includes(root.loadedState)

    implicitHeight: 38

    // At rest the wings still change - music starts, a timer runs -
    // while notchState stays "idle". Those are a state change as far as the header is concerned,
    // so they crossfade too. Kept out of notchState itself: IslandController.geometryFor and
    // wingFor switch on that string and would not know the name.
    readonly property string idleSub: (IslandController.mediaVisible ? "m" : "")
        + (IslandController.focusRunning ? "t" : "")
    property string loadedIdleSub: root.idleSub   // bound until the first crossfade hands it over

    readonly property bool onlyLeftPair: TopPanelManager.isOpen && TopPanelManager.activePanel === "workspaces"
    readonly property bool onlyCenterPair: TopPanelManager.isOpen && (TopPanelManager.activePanel === "shelf" || TopPanelManager.activePanel === "center" || TopPanelManager.activePanel === "media")
    readonly property bool onlyRightPair: TopPanelManager.isOpen && (TopPanelManager.activePanel === "control" || TopPanelManager.activePanel === "notifications")
    readonly property bool hideCentreGroup: !root.onlyCenterPair && (GlobalMenu.barActive || root.onlyLeftPair || root.onlyRightPair)
    readonly property bool hideRightGroup: GlobalMenu.barActive || root.onlyLeftPair || root.onlyCenterPair
    readonly property bool hideLeftGroup: root.onlyRightPair || root.onlyCenterPair

    // When volume/track/reload/greeting fires, keep the left action bar and right status cluster intact
    // and swap only the relevant slot next to or in place of the clock.
    readonly property bool volumeInMediaSlot: IslandController.transientShowing
        && IslandController.transientState === "volume"
        && !GlobalStates.gridOver
        && !GlobalMenu.barActive
    readonly property bool userInClockSlot: IslandController.transientShowing
        && (IslandController.transientState === "reload" || IslandController.transientState === "greeting")
        && !GlobalStates.gridOver
        && !GlobalMenu.barActive
    readonly property bool notifInRightSlot: IslandController.transientShowing
        && IslandController.transientState === "notification"
        && !GlobalStates.gridOver
        && !GlobalMenu.barActive
    readonly property string displayUserName: {
        const raw = (SystemInfo.username && SystemInfo.username !== "user")
            ? SystemInfo.username
            : (Quickshell.env("USER") || "User");
        return String(raw).trim().toUpperCase() || "USER";
    }

    // Symmetric slide+fade state for the right side (Battery/Wi-Fi/BT + Bell <-> inline Notification)
    property bool shownNotifBanner: false
    property var shownNotifPayload: ({})
    property real rightSwapOpacity: 1
    property real rightSwapOffsetY: 0

    function syncNotifSnapshot() {
        root.shownNotifBanner = root.notifInRightSlot;
        if (root.notifInRightSlot)
            root.shownNotifPayload = Object.assign({}, IslandController.payload ?? ({}));
    }

    Component.onCompleted: root.syncNotifSnapshot()

    onNotchStateChanged: {
        // Keep the wings stationary for volume/track/reload/greeting/notification because dedicated slots
        // handle them inside the top bar without wiping the action bar.
        if ((root.notchState === "volume"
                || (GlobalMenu.enabled && ["track", "reload", "greeting", "notification"].includes(root.notchState)))
                && root.loadedState === "idle")
            return;
        if (root.notchState === "idle" && root.loadedState === "idle")
            return;
        root.swapWings();
    }

    onNotifInRightSlotChanged: {
        if (root.notifInRightSlot !== root.shownNotifBanner)
            rightSlotSwapAnim.restart();
    }

    Connections {
        target: IslandController
        function onPayloadChanged() {
            if (root.notifInRightSlot && root.shownNotifBanner)
                rightSlotSwapAnim.restart();
        }
    }

    SequentialAnimation {
        id: rightSlotSwapAnim
        ParallelAnimation {
            NumberAnimation {
                target: root
                property: "rightSwapOpacity"
                to: 0
                duration: 85
                easing.type: Easing.OutCubic
            }
            NumberAnimation {
                target: root
                property: "rightSwapOffsetY"
                to: -5
                duration: 85
                easing.type: Easing.OutCubic
            }
        }
        ScriptAction {
            script: {
                root.syncNotifSnapshot();
                root.rightSwapOffsetY = 5;
            }
        }
        ParallelAnimation {
            NumberAnimation {
                target: root
                property: "rightSwapOpacity"
                to: 1
                duration: 185
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Appearance.animationCurves.expressiveEffects
            }
            NumberAnimation {
                target: root
                property: "rightSwapOffsetY"
                to: 0
                duration: 185
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Appearance.animationCurves.expressiveEffects
            }
        }
    }
    onIdleSubChanged: if (root.notchState === "idle") root.swapWings()

    function swapWings() {
        if (wingSwap.running)
            wingSwap.complete();
        wingSwap.restart();
    }

    // Contents finish 20ms before the shape does: 100 out, 80 hold, 140 in.
    SequentialAnimation {
        id: wingSwap
        NumberAnimation {
            targets: [leftWing, rightWing]
            property: "opacity"
            to: 0
            duration: 100
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Appearance.animationCurves.emphasizedAccel
        }
        PauseAnimation {
            duration: 80
        }
        ScriptAction {
            script: {
                root.loadedState = root.notchState;
                root.loadedIdleSub = root.idleSub;
            }
        }
        NumberAnimation {
            targets: [leftWing, rightWing]
            property: "opacity"
            to: 1
            duration: 140
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Appearance.animationCurves.expressiveEffects
        }
    }

    component GlassHoverPill: Item {
        id: gPill
        property bool active: false
        property bool hovered: false
        readonly property bool shown: active || hovered
        readonly property real radius: height / 2
        opacity: shown ? 1 : 0
        visible: opacity > 0.01

        Behavior on opacity {
            NumberAnimation { duration: 120; easing.type: Easing.OutCubic }
        }

        Rectangle {
            anchors.fill: parent
            radius: gPill.radius
            border.width: 1
            border.color: ColorUtils.transparentize(Tacit.inkMain, gPill.active ? 0.55 : 0.72)
            gradient: Gradient {
                GradientStop { position: 0.0; color: ColorUtils.transparentize(Tacit.inkMain, gPill.active ? 0.80 : 0.88) }
                GradientStop { position: 0.45; color: ColorUtils.transparentize(Tacit.inkMain, gPill.active ? 0.94 : 0.97) }
                GradientStop { position: 1.0; color: ColorUtils.transparentize(Tacit.inkMain, gPill.active ? 0.88 : 0.94) }
            }
            // Curved top specular lens highlight
            Rectangle {
                anchors.top: parent.top
                anchors.topMargin: 1
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: parent.radius * 0.5
                anchors.rightMargin: parent.radius * 0.5
                height: 1
                radius: 0.5
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: "transparent" }
                    GradientStop { position: 0.5; color: ColorUtils.transparentize(Tacit.inkMain, gPill.active ? 0.35 : 0.55) }
                    GradientStop { position: 1.0; color: "transparent" }
                }
            }
            // Soft bottom inner reflection lip
            Rectangle {
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 1
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: parent.radius * 0.7
                anchors.rightMargin: parent.radius * 0.7
                height: 1
                radius: 0.5
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: "transparent" }
                    GradientStop { position: 0.5; color: ColorUtils.transparentize(Tacit.inkMain, gPill.active ? 0.64 : 0.76) }
                    GradientStop { position: 1.0; color: "transparent" }
                }
            }
        }
    }

    // ---------------------------------------------------------------- independent shelf group
    // Sits to the left of the centre clock, integrated with centerTrigger and mediaTrigger.
    // Shows the latest item added to DropShelf and disappears automatically when empty.
    Item {
        id: shelfTrigger
        clip: true
        readonly property bool isActive: TopPanelManager.activePanel === "shelf"
        readonly property bool shown: !GlobalStates.gridOver && root.loadedState === "idle" && DropShelf.items.length > 0
        readonly property string livePath: DropShelf.items.length > 0 ? String(DropShelf.items[DropShelf.items.length - 1] ?? "") : ""
        readonly property int liveCount: DropShelf.items.length

        property string shownPath: ""
        property int shownCount: 0
        property real swapOpacity: 1
        property real swapOffsetY: 0

        readonly property bool shownIsImage: /\.(png|jpe?g|webp|bmp|gif)$/i.test(shelfTrigger.shownPath)
        readonly property bool shownIsDir: shelfTrigger.shownPath.endsWith("/")
        readonly property string shownName: shelfTrigger.shownPath.replace(/\/$/, "").split("/").pop()

        function syncShownShelf() {
            shelfTrigger.shownPath = shelfTrigger.livePath;
            shelfTrigger.shownCount = shelfTrigger.liveCount;
        }

        Component.onCompleted: shelfTrigger.syncShownShelf()

        onLivePathChanged: {
            if (shelfTrigger.shownPath.length === 0 || shelfTrigger.livePath.length === 0) {
                shelfTrigger.syncShownShelf();
                return;
            }
            if (shelfTrigger.livePath !== shelfTrigger.shownPath)
                shelfSwapAnim.restart();
        }
        onLiveCountChanged: {
            if (!shelfSwapAnim.running)
                shelfTrigger.shownCount = shelfTrigger.liveCount;
        }

        SequentialAnimation {
            id: shelfSwapAnim
            ParallelAnimation {
                NumberAnimation {
                    target: shelfTrigger
                    property: "swapOpacity"
                    to: 0
                    duration: 85
                    easing.type: Easing.OutCubic
                }
                NumberAnimation {
                    target: shelfTrigger
                    property: "swapOffsetY"
                    to: -5
                    duration: 85
                    easing.type: Easing.OutCubic
                }
            }
            ScriptAction {
                script: {
                    shelfTrigger.syncShownShelf();
                    shelfTrigger.swapOffsetY = 5;
                }
            }
            ParallelAnimation {
                NumberAnimation {
                    target: shelfTrigger
                    property: "swapOpacity"
                    to: 1
                    duration: 185
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Appearance.animationCurves.expressiveEffects
                }
                NumberAnimation {
                    target: shelfTrigger
                    property: "swapOffsetY"
                    to: 0
                    duration: 185
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Appearance.animationCurves.expressiveEffects
                }
            }
        }

        readonly property real maxAvailableW: root.onlyCenterPair
            ? Math.max(0, centerTrigger.x - 32)
            : Math.max(0, centerTrigger.x - (workspacesButton.x + workspacesButton.width + 16))
        readonly property real maxPillW: Math.min(200, shelfTrigger.maxAvailableW)
        readonly property real nameMaxW: Math.max(40, shelfTrigger.maxPillW - shelfThumbBox.width - (shelfCountText.visible ? shelfCountText.implicitWidth + 6 : 0) - 25)
        readonly property real nameW: shelfTrigger.shownName.length > 0 ? Math.min(shelfPillName.implicitWidth, shelfTrigger.nameMaxW) : 0

        visible: shelfTrigger.shown && shelfTrigger.maxAvailableW > 40
        opacity: root.hideCentreGroup ? 0 : 1
        enabled: !root.hideCentreGroup && shelfTrigger.shown
        Behavior on opacity { NumberAnimation { duration: 140 } }
        anchors.right: centerTrigger.left
        anchors.rightMargin: 8
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: Math.min(shelfThumbBox.width + (shelfTrigger.nameW > 0 ? shelfTrigger.nameW + 7 : 0) + (shelfCountText.visible ? shelfCountText.implicitWidth + 6 : 0) + 18, shelfTrigger.maxPillW)

        GlassHoverPill {
            anchors.fill: parent
            anchors.topMargin: 5
            anchors.bottomMargin: 5
            active: shelfTrigger.isActive
            hovered: shelfTriggerHover.hovered
        }

        HoverHandler {
            id: shelfTriggerHover
            enabled: !root.hideCentreGroup && shelfTrigger.shown
            onHoveredChanged: TopPanelManager.setTriggerHovered("shelf", hovered, root.screenData)
        }
        Component.onDestruction: {
            if (shelfTriggerHover.hovered)
                TopPanelManager.setTriggerHovered("shelf", false, root.screenData);
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: TopPanelManager.toggle("shelf", root.screenData, false)
        }

        Row {
            id: shelfPillRow
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: 9
            anchors.right: parent.right
            anchors.rightMargin: 9
            spacing: 7
            opacity: shelfTrigger.swapOpacity
            transform: Translate {
                y: shelfTrigger.swapOffsetY
            }

            Item {
                id: shelfThumbBox
                anchors.verticalCenter: parent.verticalCenter
                width: 20
                height: 20

                Rectangle {
                    anchors.fill: parent
                    radius: 6
                    color: Appearance.colors.colLayer2
                    visible: !shelfTrigger.shownIsImage || shelfThumbImg.status !== Image.Ready
                    MaterialSymbol {
                        anchors.centerIn: parent
                        text: shelfTrigger.shownIsDir ? "folder" : "draft"
                        iconSize: 13
                        color: Tacit.inkMain
                    }
                }

                StyledImage {
                    id: shelfThumbImg
                    anchors.fill: parent
                    visible: shelfTrigger.shownIsImage && status === Image.Ready
                    source: shelfTrigger.shownIsImage ? FileUtils.fileUrl(shelfTrigger.shownPath) : ""
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    cache: true
                    sourceSize.width: 40
                    sourceSize.height: 40
                    layer.enabled: true
                    layer.effect: OpacityMask {
                        maskSource: Rectangle {
                            width: 20
                            height: 20
                            radius: 6
                        }
                    }
                }
            }

            StyledText {
                id: shelfPillName
                anchors.verticalCenter: parent.verticalCenter
                visible: shelfTrigger.shownName.length > 0
                width: shelfTrigger.nameW
                text: shelfTrigger.shownName
                font.family: Appearance.font.family.main
                font.pixelSize: 13
                font.weight: Font.DemiBold
                elide: Text.ElideMiddle
                maximumLineCount: 1
                color: Tacit.inkMain
            }

            StyledText {
                id: shelfCountText
                anchors.verticalCenter: parent.verticalCenter
                visible: shelfTrigger.shownCount > 1
                text: `+${shelfTrigger.shownCount - 1}`
                font.family: Appearance.font.family.numbers
                font.pixelSize: 11
                font.weight: Font.DemiBold
                color: Tacit.inkMeta
            }
        }
    }

    // ---------------------------------------------------------------- centre trigger
    // Covers ONLY the centre clock. Hovering (300ms) or clicking opens the "center" panel
    // (Super + M: shelf, recents, recording). Music is now its own independent group beside it.
    Item {
        id: centerTrigger
        readonly property bool isActive: TopPanelManager.activePanel === "center"
        x: centre.x - 10
        width: centre.width + 20
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        visible: !GlobalStates.gridOver
        opacity: root.hideCentreGroup ? 0 : 1
        enabled: !root.hideCentreGroup
        Behavior on opacity { NumberAnimation { duration: 140 } }

        GlassHoverPill {
            anchors.fill: parent
            anchors.topMargin: 5
            anchors.bottomMargin: 5
            active: centerTrigger.isActive
            hovered: centerTriggerHover.hovered && root.loadedState === "idle"
        }

        HoverHandler {
            id: centerTriggerHover
            enabled: !root.hideCentreGroup
            onHoveredChanged: {
                IslandController.notchHovered = hovered;
                if (root.loadedState === "idle" && !centre.live)
                    TopPanelManager.setTriggerHovered("center", hovered, root.screenData);
            }
        }
        Component.onDestruction: {
            if (centerTriggerHover.hovered)
                TopPanelManager.setTriggerHovered("center", false, root.screenData);
        }

        MouseArea {
            anchors.fill: parent
            enabled: !centre.live && root.loadedState === "idle"
            cursorShape: Qt.PointingHandCursor
            onClicked: TopPanelManager.toggle("center", root.screenData, false)
        }
    }

    // ---------------------------------------------------------------- independent music group
    // Sits to the right of the centre clock, completely separate from centerTrigger.
    // Shows album art + track title + spectrum; hovering (300ms) or clicking opens the "media" playback menu.
    Item {
        id: mediaTrigger
        clip: true
        readonly property bool isActive: TopPanelManager.activePanel === "media"
        readonly property bool shown: !GlobalStates.gridOver && root.loadedState === "idle" && IslandController.mediaPresent
        readonly property string livePlayerId: MprisController.activePlayer?.dbusName ?? ""
        readonly property string liveTitle: MprisController.activePlayer?.trackTitle || ""
        readonly property string liveArtUrl: MprisController.activePlayer?.trackArtUrl ?? ""
        readonly property string liveMediaKey: `${mediaTrigger.livePlayerId}|${mediaTrigger.liveTitle}`
        property string shownMediaKey: ""
        property string shownTitle: mediaTrigger.liveTitle
        property string shownArtUrl: mediaTrigger.liveArtUrl
        property real swapOpacity: 1
        property real swapOffsetY: 0

        function syncShownMedia() {
            mediaTrigger.shownMediaKey = mediaTrigger.liveMediaKey;
            mediaTrigger.shownTitle = mediaTrigger.liveTitle;
            mediaTrigger.shownArtUrl = mediaTrigger.liveArtUrl;
        }

        onLiveMediaKeyChanged: {
            if (mediaTrigger.shownMediaKey.length === 0) {
                mediaTrigger.syncShownMedia();
                return;
            }
            if (mediaTrigger.liveMediaKey !== mediaTrigger.shownMediaKey && mediaTrigger.liveTitle.length > 0)
                mediaSwapAnim.restart();
            else if (mediaTrigger.liveTitle.length === 0)
                mediaTrigger.syncShownMedia();
        }

        onLiveArtUrlChanged: {
            if (!mediaSwapAnim.running && mediaTrigger.liveMediaKey === mediaTrigger.shownMediaKey)
                mediaTrigger.shownArtUrl = mediaTrigger.liveArtUrl;
        }

        SequentialAnimation {
            id: mediaSwapAnim
            ParallelAnimation {
                NumberAnimation {
                    target: mediaTrigger
                    property: "swapOpacity"
                    to: 0
                    duration: 85
                    easing.type: Easing.OutCubic
                }
                NumberAnimation {
                    target: mediaTrigger
                    property: "swapOffsetY"
                    to: -5
                    duration: 85
                    easing.type: Easing.OutCubic
                }
            }
            ScriptAction {
                script: {
                    mediaTrigger.syncShownMedia();
                    mediaTrigger.swapOffsetY = 5;
                }
            }
            ParallelAnimation {
                NumberAnimation {
                    target: mediaTrigger
                    property: "swapOpacity"
                    to: 1
                    duration: 185
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Appearance.animationCurves.expressiveEffects
                }
                NumberAnimation {
                    target: mediaTrigger
                    property: "swapOffsetY"
                    to: 0
                    duration: 185
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Appearance.animationCurves.expressiveEffects
                }
            }
        }

        readonly property real maxAvailableW: root.onlyCenterPair
            ? Math.max(0, root.width - (centerTrigger.x + centerTrigger.width + 32))
            : Math.max(0, rightCluster.x - (centerTrigger.x + centerTrigger.width + 16) - (root.loadedIdleSub.includes("t") ? 72 : 8))
        readonly property real maxPillW: Math.min(250, mediaTrigger.maxAvailableW)
        readonly property real titleMaxW: Math.max(40, mediaTrigger.maxPillW - mediaPillArt.width - (mediaPillSpec.visible ? mediaPillSpec.width + 7 : 0) - 25)
        readonly property real titleW: mediaTrigger.shownTitle.length > 0 ? Math.min(mediaPillTitle.implicitWidth, mediaTrigger.titleMaxW) : 0

        visible: mediaTrigger.shown && mediaTrigger.maxAvailableW > 40
        opacity: (root.hideCentreGroup || root.volumeInMediaSlot) ? 0 : 1
        enabled: !root.hideCentreGroup && !root.volumeInMediaSlot
        Behavior on opacity { NumberAnimation { duration: 140 } }
        anchors.left: centerTrigger.right
        anchors.leftMargin: 8
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: Math.min(mediaPillArt.width + (mediaTrigger.titleW > 0 ? mediaTrigger.titleW + 7 : 0) + (mediaPillSpec.visible ? mediaPillSpec.width + 7 : 0) + 18, mediaTrigger.maxPillW)

        function syncAnchor() {
            // Only snapshot resting screen X while no panel is open; updating during a morph
            // would feed back into IslandContent's animated x/width and break the animation.
            if (TopPanelManager.isOpen)
                return;
            const pt = mediaTrigger.mapToItem(null, mediaTrigger.width / 2, 0);
            TopPanelManager.mediaAnchorX = pt.x;
        }
        Component.onCompleted: {
            mediaTrigger.syncShownMedia();
            Qt.callLater(syncAnchor);
        }

        GlassHoverPill {
            anchors.fill: parent
            anchors.topMargin: 5
            anchors.bottomMargin: 5
            active: mediaTrigger.isActive
            hovered: mediaTriggerHover.hovered
        }

        HoverHandler {
            id: mediaTriggerHover
            enabled: !root.hideCentreGroup && !root.volumeInMediaSlot
            onHoveredChanged: {
                if (hovered && !TopPanelManager.isOpen)
                    mediaTrigger.syncAnchor();
                TopPanelManager.setTriggerHovered("media", hovered, root.screenData);
            }
        }
        Component.onDestruction: {
            if (mediaTriggerHover.hovered)
                TopPanelManager.setTriggerHovered("media", false, root.screenData);
        }

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.MiddleButton
            cursorShape: Qt.PointingHandCursor
            onClicked: event => {
                if (event.button === Qt.MiddleButton) {
                    MprisController.togglePlaying();
                    return;
                }
                if (!TopPanelManager.isOpen)
                    mediaTrigger.syncAnchor();
                TopPanelManager.toggle("media", root.screenData, false);
            }
        }

        Row {
            id: mediaPillRow
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: 9
            anchors.right: parent.right
            anchors.rightMargin: 9
            spacing: 7
            opacity: mediaTrigger.swapOpacity
            transform: Translate {
                y: mediaTrigger.swapOffsetY
            }

            StripArt {
                id: mediaPillArt
                anchors.verticalCenter: parent.verticalCenter
                source: mediaTrigger.shownArtUrl
                opacity: MprisController.isPlaying ? 1 : 0.55
                Behavior on opacity {
                    Anim { type: Anim.DefaultEffects }
                }
            }

            StyledText {
                id: mediaPillTitle
                anchors.verticalCenter: parent.verticalCenter
                visible: mediaTrigger.shownTitle.length > 0
                width: mediaTrigger.titleW
                text: mediaTrigger.shownTitle
                font.family: Appearance.font.family.main
                font.pixelSize: 13
                font.weight: Font.DemiBold
                elide: Text.ElideRight
                maximumLineCount: 1
                color: MprisController.isPlaying ? Tacit.inkMain : Tacit.inkSec
            }

            Visualizer {
                id: mediaPillSpec
                visible: MprisController.isPlaying
                anchors.verticalCenter: parent.verticalCenter
                vertical: false
                isMaterial: false
                barCount: 4
                dotSize: 2
                dotSpacing: 2
                maxVisualizerValue: 1000
                maxBarHeight: 13
                implicitWidth: barCount * (dotSize + dotSpacing)
                implicitHeight: 14
                layer.enabled: true
                layer.effect: ColorOverlay {
                    color: Tacit.inkMeta
                }
            }
        }
    }

    // ---------------------------------------------------------------- centre
    // Transient volume HUD occupying the exact music pill slot beside the clock.
    Item {
        id: volumeHudPill
        readonly property real maxAvailableW: root.onlyCenterPair
            ? Math.max(0, root.width - (centerTrigger.x + centerTrigger.width + 32))
            : Math.max(0, rightCluster.x - (centerTrigger.x + centerTrigger.width + 16) - (root.loadedIdleSub.includes("t") ? 72 : 8))
        readonly property bool muted: Audio.sink?.audio.muted ?? false
        readonly property real value: Audio.sink?.audio.volume ?? 0
        readonly property string glyph: muted ? "volume_off" : (value < 0.01 ? "volume_mute" : (value < 0.5 ? "volume_down" : "volume_up"))

        anchors.left: centerTrigger.right
        anchors.leftMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        height: 26
        width: Math.min(200, Math.max(0, volumeHudPill.maxAvailableW))
        visible: opacity > 0.01 && volumeHudPill.maxAvailableW > 80
        opacity: root.volumeInMediaSlot ? 1 : 0
        Behavior on opacity {
            NumberAnimation { duration: 150; easing.type: Easing.BezierSpline; easing.bezierCurve: Appearance.animationCurves.expressiveEffects }
        }

        Item {
            anchors.fill: parent
            anchors.leftMargin: 8
            anchors.rightMargin: 8

            MaterialSymbol {
                id: volIcon
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: volumeHudPill.glyph
                iconSize: 16
                color: volumeHudPill.muted ? Tacit.inkMeta : Tacit.inkMain
            }

            StripBar {
                anchors.left: volIcon.right
                anchors.leftMargin: 8
                anchors.right: volPct.left
                anchors.rightMargin: 10
                anchors.verticalCenter: parent.verticalCenter
                value: volumeHudPill.muted ? 0 : Math.min(1, volumeHudPill.value)
            }

            StripNum {
                id: volPct
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: 44
                horizontalAlignment: Text.AlignRight
                point: true
                text: `${Math.round(volumeHudPill.value * 100)}%`
            }
        }
    }

    // The clock stays in the exact centre; screen recording's timer takes its place while recording.
    Item {
        id: centre
        readonly property bool live: IslandController.recording
        property bool shownUserBanner: false
        property real swapOpacity: 1
        property real swapOffsetY: 0
        Component.onCompleted: centre.shownUserBanner = root.userInClockSlot

        Connections {
            target: root
            function onUserInClockSlotChanged() {
                if (root.userInClockSlot !== centre.shownUserBanner)
                    centreSwapAnim.restart();
            }
        }

        SequentialAnimation {
            id: centreSwapAnim
            ParallelAnimation {
                NumberAnimation {
                    target: centre
                    property: "swapOpacity"
                    to: 0
                    duration: 85
                    easing.type: Easing.OutCubic
                }
                NumberAnimation {
                    target: centre
                    property: "swapOffsetY"
                    to: -5
                    duration: 85
                    easing.type: Easing.OutCubic
                }
            }
            ScriptAction {
                script: {
                    centre.shownUserBanner = root.userInClockSlot;
                    centre.swapOffsetY = 5;
                }
            }
            ParallelAnimation {
                NumberAnimation {
                    target: centre
                    property: "swapOpacity"
                    to: 1
                    duration: 185
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Appearance.animationCurves.expressiveEffects
                }
                NumberAnimation {
                    target: centre
                    property: "swapOffsetY"
                    to: 0
                    duration: 185
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Appearance.animationCurves.expressiveEffects
                }
            }
        }

        x: Math.round((root.width - width) / 2)
        width: centre.live ? liveRow.width : (centre.shownUserBanner ? userClockBanner.implicitWidth : clockFace.width)
        height: parent.height
        visible: !GlobalStates.gridOver
        opacity: root.hideCentreGroup ? 0 : 1
        Behavior on opacity { NumberAnimation { duration: 140 } }

        StripClock {
            id: clockFace
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.verticalCenter: parent.verticalCenter
            back: root.pointShown
            visible: !centre.live && !centre.shownUserBanner
            opacity: centre.swapOpacity
            transform: Translate {
                y: centre.swapOffsetY
            }
        }

        // Replaces the clock temporarily on startup ("greeting") and shell reload ("reload")
        Row {
            id: userClockBanner
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.verticalCenter: parent.verticalCenter
            spacing: 5
            visible: !centre.live && centre.shownUserBanner
            opacity: centre.swapOpacity
            transform: Translate {
                y: centre.swapOffsetY
            }

            Repeater {
                model: root.displayUserName.split("")
                StyledText {
                    id: uLetter
                    required property string modelData
                    required property int index
                    text: uLetter.modelData
                    font.family: Appearance.font.family.title
                    font.variableAxes: Appearance.font.variableAxes.title
                    font.pixelSize: 15
                    font.weight: Font.DemiBold
                    color: IslandController.contentColor
                    opacity: 1
                    transform: Translate { id: uRise; y: 0 }
                    Connections {
                        target: centre
                        function onShownUserBannerChanged() {
                            if (centre.shownUserBanner)
                                letterInAnim.restart();
                        }
                    }
                    SequentialAnimation {
                        id: letterInAnim
                        ScriptAction {
                            script: {
                                uLetter.opacity = 0;
                                uRise.y = 4;
                            }
                        }
                        PauseAnimation { duration: uLetter.index * 32 }
                        ParallelAnimation {
                            NumberAnimation { target: uLetter; property: "opacity"; to: 1; duration: Appearance.animation.elementMoveFast.duration; easing.type: Easing.BezierSpline; easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve }
                            NumberAnimation { target: uRise; property: "y"; to: 0; duration: Appearance.animation.elementMoveFast.duration; easing.type: Easing.BezierSpline; easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve }
                        }
                    }
                }
            }
        }

        Row {
            id: liveRow
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.verticalCenter: parent.verticalCenter
            // No Row spacing: each gap is the padding of the item after it. A revealed Stop is a child whose width
            // goes to 0, and a Row's spacing before a zero-width child is still laid out (and dropped only when the
            // child finally hides), which shifted the dot and time by 4 px as the word went. With the gap inside the
            // animated width, the row's width is the dot and the time exactly whenever the hand leaves.
            spacing: 0
            opacity: centre.live ? 1 : 0
            visible: opacity > 0
            Behavior on opacity {
                NumberAnimation { duration: 160 }
            }
            Item {
                width: 9
                height: 9
                anchors.verticalCenter: parent.verticalCenter
                // the mock's glow: a wider, fainter disc under the dot
                Rectangle {
                    anchors.centerIn: parent
                    width: 15
                    height: 15
                    radius: 7.5
                    color: Qt.alpha(root.recordRed, 0.22)
                }
                Rectangle {
                    id: liveDot
                    anchors.fill: parent
                    radius: 4.5
                    color: root.recordRed
                    // three breaths as it starts, then still (an endless one repaints the notch every frame)
                    SequentialAnimation {
                        running: centre.live
                        loops: 3
                        NumberAnimation { target: liveDot; property: "opacity"; to: 0.55; duration: 1300; easing.type: Easing.InOutSine }
                        NumberAnimation { target: liveDot; property: "opacity"; to: 1; duration: 1300; easing.type: Easing.InOutSine }
                    }
                }
            }
            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                text: IslandController.recordElapsed
                // the gap after the dot (liveRow has no spacing: see there)
                leftPadding: 8
                font.family: Appearance.font.family.numbers
                font.pixelSize: 16
                font.weight: Font.DemiBold
                font.variableAxes: ({ "wght": 600 })
                font.features: ({ "tnum": 1 })
                color: Tacit.inkMain
            }
            // "Stop" under the hand, as the mock has it, brought out by the notch's own hover (IslandController's
            // notchHovered, from IslandContent's HoverHandler) rather than the stop area's own: a MouseArea's
            // containsMouse missed the pointer arriving in the notch - the notch sits on the screen's edge, so arriving
            // is all a pointer does - and the one way out of a recording stayed hidden until the pointer was moved
            // around inside it (2026-11-01). The notch makes room for it while the hand is there, and sits at the
            // clock's box otherwise, so at rest the time keeps the middle.
            // Its width carries the gap before it and runs on the notch's own fold curve at the notch's own 450 ms
            // (IslandContent's geometry for a closed state): the expressive spatial curves overshoot, and on the way
            // out the box dipped below zero, was clamped and came back above it, so the row widened and narrowed again
            // after the word had gone - the recording's time bounced twice (2026-11-01).
            Item {
                anchors.verticalCenter: parent.verticalCenter
                width: IslandController.notchHovered ? stopWord.implicitWidth : 0
                height: stopWord.implicitHeight
                clip: true
                visible: width > 0
                Behavior on width {
                    NumberAnimation { duration: 450; easing.type: Easing.BezierSpline; easing.bezierCurve: Appearance.animationCurves.emphasizedDecel }
                }
                StripWords {
                    id: stopWord
                    text: "Stop"
                    // the gap after the time (liveRow has no spacing: see there), inside the width this fades with
                    leftPadding: 8
                    point: true
                    color: Tacit.accent
                    opacity: IslandController.notchHovered ? 1 : 0
                    Behavior on opacity {
                        NumberAnimation { duration: 450; easing.type: Easing.BezierSpline; easing.bezierCurve: Appearance.animationCurves.emphasizedDecel }
                    }
                }
            }
        }
    }
    readonly property color recordRed: "#e8705e"

    // Inline notification banner inside the top bar (replaces rightCluster + notifButton)
    Item {
        id: inlineNotifBanner
        clip: true
        readonly property var payload: root.shownNotifPayload ?? ({})
        readonly property string summary: String(payload.summary ?? "").replace(/\s+/g, " ").trim()
        readonly property string body: String(payload.body ?? "").replace(/\s+/g, " ").trim()
        readonly property string appName: String(payload.appName ?? "").trim()
        readonly property string iconSource: {
            const ic = String(payload.appIcon ?? "").trim();
            if (ic.length > 0) {
                if (ic.startsWith("file://")) return ic;
                if (ic.startsWith("/")) return `file://${ic}`;
                const p = Quickshell.iconPath(ic, "");
                if (p.length > 0) return p;
            }
            if (appName.length > 0) {
                const g = AppSearch.guessIcon(appName);
                if (g && g.length > 0) return Quickshell.iconPath(g, "");
            }
            return "";
        }
        readonly property real leftBound: mediaTrigger.visible
            ? (mediaTrigger.x + mediaTrigger.width + 14)
            : (centerTrigger.x + centerTrigger.width + 14)
        readonly property real maxW: Math.max(120, Math.min(460, root.width - 12 - inlineNotifBanner.leftBound))

        anchors.right: parent.right
        anchors.rightMargin: 8
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: Math.min(inlineNotifBanner.maxW, notifBannerRow.implicitWidth + 20)
        visible: !GlobalStates.gridOver && root.shownNotifBanner
        opacity: GlobalMenu.barActive ? 0 : root.rightSwapOpacity
        enabled: visible && !GlobalMenu.barActive
        transform: Translate {
            y: root.rightSwapOffsetY
        }

        GlassHoverPill {
            anchors.fill: parent
            anchors.topMargin: 5
            anchors.bottomMargin: 5
            active: false
            hovered: notifBannerMouse.containsMouse
        }

        MouseArea {
            id: notifBannerMouse
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            cursorShape: Qt.PointingHandCursor
            onClicked: event => {
                IslandController.dismiss();
                if (event.button === Qt.LeftButton)
                    TopPanelManager.open("notifications", root.screenData, true, false);
            }
        }

        Row {
            id: notifBannerRow
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
            anchors.rightMargin: 10
            spacing: 7

            IconImage {
                visible: inlineNotifBanner.iconSource.length > 0
                anchors.verticalCenter: parent.verticalCenter
                implicitSize: 16
                source: inlineNotifBanner.iconSource
                smooth: true
                mipmap: true
            }

            MaterialSymbol {
                visible: inlineNotifBanner.iconSource.length === 0
                anchors.verticalCenter: parent.verticalCenter
                text: "notifications_active"
                iconSize: 16
                color: Appearance.colors.colPrimary
            }

            StyledText {
                id: notifSummaryText
                anchors.verticalCenter: parent.verticalCenter
                text: inlineNotifBanner.summary.length > 0 ? inlineNotifBanner.summary : inlineNotifBanner.appName
                font.family: Appearance.font.family.main
                font.pixelSize: 13
                font.weight: Font.DemiBold
                color: Tacit.inkMain
                elide: Text.ElideRight
                maximumLineCount: 1
                width: Math.min(implicitWidth, Math.max(80, inlineNotifBanner.maxW - 44))
            }

            StyledText {
                visible: inlineNotifBanner.body.length > 0 && notifSummaryText.width < inlineNotifBanner.maxW - 90
                anchors.verticalCenter: parent.verticalCenter
                text: `· ${inlineNotifBanner.body}`
                font.family: Appearance.font.family.main
                font.pixelSize: 13
                font.weight: Font.DemiBold
                color: Tacit.inkSec
                elide: Text.ElideRight
                maximumLineCount: 1
                width: Math.min(implicitWidth, Math.max(0, inlineNotifBanner.maxW - notifSummaryText.width - 52))
            }
        }
    }

    // Separate top-right Notification button (to the right of the battery group).
    // Hovering (300ms) or clicking morphs the top bar into the Notification Center.
    Item {
        id: notifButton
        readonly property bool isActive: TopPanelManager.activePanel === "notifications"
        readonly property bool hasUnread: Notifications.unread > 0
        anchors.right: parent.right
        anchors.rightMargin: root.onlyRightPair ? 16 : 6
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: 30
        visible: !GlobalStates.gridOver && !root.shownNotifBanner
        opacity: root.hideRightGroup ? 0 : root.rightSwapOpacity
        enabled: !root.hideRightGroup && !root.shownNotifBanner
        transform: Translate {
            y: root.rightSwapOffsetY
        }
        Behavior on opacity { NumberAnimation { duration: 140 } }

        GlassHoverPill {
            anchors.fill: parent
            anchors.topMargin: 5
            anchors.bottomMargin: 5
            active: notifButton.isActive
            hovered: notifBtnHover.hovered
        }

        HoverHandler {
            id: notifBtnHover
            enabled: !root.hideRightGroup && !root.shownNotifBanner
            onHoveredChanged: TopPanelManager.setTriggerHovered("notifications", hovered, root.screenData)
        }
        Component.onDestruction: {
            if (notifBtnHover.hovered)
                TopPanelManager.setTriggerHovered("notifications", false, root.screenData);
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: TopPanelManager.toggle("notifications", root.screenData, false)
        }

        MaterialSymbol {
            anchors.centerIn: parent
            text: Notifications.silent ? "notifications_paused" : "notifications"
            iconSize: 17
            color: (notifButton.isActive || notifBtnHover.hovered || notifButton.hasUnread)
                ? Tacit.inkMain
                : Tacit.inkMeta
        }

        Rectangle {
            visible: notifButton.hasUnread && !Notifications.silent
            width: 6
            height: 6
            radius: 3
            anchors.top: parent.top
            anchors.topMargin: 8
            anchors.right: parent.right
            anchors.rightMargin: 5
            color: Appearance.colors.colPrimary
        }
    }

    // Permanent top-right battery/status group (separate from the notifications button).
    // Hovering (300ms) or clicking opens the "control" TopFloatingPanel (Super + N) at top-right.
    Item {
        id: rightCluster
        readonly property bool isActive: TopPanelManager.activePanel === "control"
        anchors.right: notifButton.left
        anchors.rightMargin: 6
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: rightClusterRow.implicitWidth + 20
        visible: !GlobalStates.gridOver && !root.shownNotifBanner
        opacity: root.hideRightGroup ? 0 : root.rightSwapOpacity
        enabled: !root.hideRightGroup && !root.shownNotifBanner
        transform: Translate {
            y: root.rightSwapOffsetY
        }
        Behavior on opacity { NumberAnimation { duration: 140 } }

        GlassHoverPill {
            anchors.fill: parent
            anchors.topMargin: 5
            anchors.bottomMargin: 5
            active: rightCluster.isActive
            hovered: rightClusterHover.hovered
        }

        HoverHandler {
            id: rightClusterHover
            enabled: !root.hideRightGroup && !root.shownNotifBanner
            onHoveredChanged: TopPanelManager.setTriggerHovered("control", hovered, root.screenData)
        }
        Component.onDestruction: {
            if (rightClusterHover.hovered)
                TopPanelManager.setTriggerHovered("control", false, root.screenData);
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: TopPanelManager.toggle("control", root.screenData, false)
        }

        Row {
            id: rightClusterRow
            anchors.centerIn: parent
            spacing: 10

            Loader {
                id: statusSlot
                anchors.verticalCenter: parent.verticalCenter
                active: root.glyph !== "" && !["bolt", "battery_full", "battery_alert", "battery_charging_full", "do_not_disturb_on", "notifications_off"].includes(root.glyph)
                visible: active && !["open", "recordSheet"].includes(root.loadedState)

                sourceComponent: MaterialSymbol {
                    id: statusGlyph
                    text: root.glyph
                    fill: root.isDot ? 1 : 0
                    iconSize: root.isDot ? 8 : 18
                    color: root.isDot ? Appearance.colors.colPrimary : statusGlyph.attention && !root.pointShown ? Tacit.inkMain : Tacit.inkMeta

                    readonly property bool attention: ["fiber_manual_record", "mic", "battery_alert", "circle", "progress_activity", "back_hand", "rate_review"].includes(root.glyph)
                    function breathe() {
                        if (attention && !breath.running)
                            breath.start();
                    }
                    onAttentionChanged: attention ? breathe() : breath.stop()
                    Connections {
                        target: root
                        function onGlyphChanged() { statusGlyph.breathe(); }
                    }
                    Component.onCompleted: breathe()
                    SequentialAnimation {
                        id: breath
                        loops: 3
                        alwaysRunToEnd: true
                        ParallelAnimation {
                            NumberAnimation { target: statusGlyph; property: "opacity"; to: 0.55; duration: 2600; easing.type: Easing.InOutSine }
                            NumberAnimation { target: statusGlyph; property: "scale"; to: 1.035; duration: 2600; easing.type: Easing.InOutSine }
                        }
                        ParallelAnimation {
                            NumberAnimation { target: statusGlyph; property: "opacity"; to: 1.0; duration: 2600; easing.type: Easing.InOutSine }
                            NumberAnimation { target: statusGlyph; property: "scale"; to: 1.0; duration: 2600; easing.type: Easing.InOutSine }
                        }
                    }
                }
            }

            // Do Not Disturb (only shown when active)
            MaterialSymbol {
                anchors.verticalCenter: parent.verticalCenter
                visible: Notifications.silent
                text: "do_not_disturb_on"
                iconSize: 16
                color: Tacit.inkMain
            }

            // Bluetooth status
            MaterialSymbol {
                anchors.verticalCenter: parent.verticalCenter
                visible: BluetoothStatus.available
                text: BluetoothStatus.connected ? "bluetooth_connected" : "bluetooth"
                fill: BluetoothStatus.connected ? 1 : 0
                iconSize: 18
                color: BluetoothStatus.connected
                    ? Tacit.inkMain
                    : (BluetoothStatus.enabled ? Tacit.inkSec : Tacit.inkFaint)
            }

            // Wi-Fi / network status
            MaterialSymbol {
                anchors.verticalCenter: parent.verticalCenter
                text: {
                    if (Network.ethernet)
                        return "lan";
                    if (!Network.wifiEnabled || Network.wifiStatus === "disabled")
                        return "wifi_off";
                    if (Network.wifiStatus !== "connected")
                        return "wifi_find";
                    const s = Network.active?.strength ?? 0;
                    return s > 65 ? "wifi" : (s > 35 ? "wifi_2_bar" : "wifi_1_bar");
                }
                fill: 1
                iconSize: 18
                color: (Network.ethernet || (Network.wifiEnabled && Network.wifiStatus === "connected"))
                    ? Tacit.inkMain
                    : Tacit.inkFaint
            }

            // Permanent battery icon + percentage on the right of the top bar
            Row {
                visible: Battery.available
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4

                MaterialSymbol {
                    anchors.verticalCenter: parent.verticalCenter
                    text: Battery.isPluggedIn ? "bolt" : (Battery.percentage <= 0.2 ? "battery_alert" : "battery_full")
                    iconSize: 16
                    color: !Battery.isPluggedIn && Battery.percentage <= 0.2 ? Tacit.inkMain : Tacit.inkMeta
                }
                WingText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: `${Math.round(Battery.percentage * 100)}%`
                    font.family: Appearance.font.family.numbers
                    font.pixelSize: 14
                    color: Tacit.inkMain
                }
            }
        }
    }

    // a recording's stop: the whole notch at rest, the time and its Stop when a peek or the sheet has wings beside it.
    // Under the wings, so their own controls keep their clicks.
    MouseArea {
        id: liveArea
        readonly property bool whole: root.loadedState === "idle"
        visible: centre.live && centre.visible
        x: liveArea.whole ? 0 : centre.x - 6
        width: liveArea.whole ? root.width : centre.width + 12
        height: root.height
        cursorShape: Qt.PointingHandCursor
        onClicked: IslandController.stopRecording()
    }

    // ---------------------------------------------------------------- workspaces overview button (left of action bar)
    // Hovering (300ms) or clicking morphs the top bar into the "workspaces" panel on the left (Super + Tab).
    Item {
        id: workspacesButton
        readonly property bool isActive: TopPanelManager.activePanel === "workspaces"
        anchors.left: parent.left
        anchors.leftMargin: 12
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: 34
        visible: !GlobalStates.gridOver
        opacity: root.hideLeftGroup ? 0 : 1
        enabled: !root.hideLeftGroup
        Behavior on opacity { NumberAnimation { duration: 140 } }

        GlassHoverPill {
            anchors.fill: parent
            anchors.topMargin: 5
            anchors.bottomMargin: 5
            active: workspacesButton.isActive
            hovered: workspacesBtnHover.hovered
        }

        HoverHandler {
            id: workspacesBtnHover
            enabled: !root.hideLeftGroup
            onHoveredChanged: TopPanelManager.setTriggerHovered("workspaces", hovered, root.screenData)
        }
        Component.onDestruction: {
            if (workspacesBtnHover.hovered)
                TopPanelManager.setTriggerHovered("workspaces", false, root.screenData);
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: TopPanelManager.toggle("workspaces", root.screenData, false)
        }

        MaterialSymbol {
            anchors.centerIn: parent
            text: "grid_view"
            iconSize: 18
            color: (workspacesButton.isActive || workspacesBtnHover.hovered) ? Tacit.inkMain : Tacit.inkSec
        }
    }

    // ---------------------------------------------------------------- wings
    Loader {
        id: leftWing
        // fades under the workspace sheet and back in once the sheet is gone into the notch
        opacity: (GlobalStates.gridOver || root.hideLeftGroup) ? 0 : 1
        enabled: !root.hideLeftGroup
        Behavior on opacity {
            NumberAnimation { duration: Appearance.animationCurves.expressiveFastEffectsDuration; easing.type: Easing.BezierSpline; easing.bezierCurve: Appearance.animationCurves.expressiveFastEffects }
        }
        anchors.left: workspacesButton.right
        anchors.leftMargin: 4
        width: (GlobalMenu.barActive || root.onlyLeftPair)
            ? Math.max(0, root.width - (workspacesButton.x + workspacesButton.width + 14))
            : Math.max(0, (shelfTrigger.visible ? shelfTrigger.x : centerTrigger.x) - (workspacesButton.x + workspacesButton.width + 12))
        anchors.verticalCenter: parent.verticalCenter
        height: 28
        sourceComponent: root.leftFor(root.loadedState)
    }

    Loader {
        id: rightWing
        // fades under the workspace sheet and back in once the sheet is gone into the notch
        opacity: GlobalStates.gridOver ? 0 : 1
        Behavior on opacity {
            NumberAnimation { duration: Appearance.animationCurves.expressiveFastEffectsDuration; easing.type: Easing.BezierSpline; easing.bezierCurve: Appearance.animationCurves.expressiveFastEffects }
        }
        anchors.left: mediaTrigger.visible ? mediaTrigger.right : centre.right
        anchors.leftMargin: 8
        anchors.right: rightCluster.left
        anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        height: 24
        sourceComponent: root.rightFor(root.loadedState)
    }

    function leftFor(state) {
        switch (state) {
        case "idle":
            if (GlobalMenu.enabled)
                return globalMenuWing;
            if (root.loadedIdleSub.includes("m"))
                return artWing;
            if (root.loadedIdleSub.includes("t"))
                return timerGlyphWing;
            return null;
        case "open":
            return dateWing;
        case "volume":
            if (GlobalMenu.enabled)
                return globalMenuWing;
            return meterLabelWing;
        case "brightness":
            return meterLabelWing;
        case "track":
            if (GlobalMenu.enabled)
                return globalMenuWing;
            return trackTitleWing;
        case "activity":
            return activityNameWing;
        case "greeting":
            return GlobalMenu.enabled ? globalMenuWing : greetingWing;
        case "reload":
            return GlobalMenu.enabled ? globalMenuWing : reloadMarkWing;
        case "brief":
            return briefLeftWing;
        case "workspace":
            return workspaceLabelWing;
        case "notification":
            return GlobalMenu.enabled ? globalMenuWing : notificationTextWing;
        case "notAnswering":    // the prompt under the header says it all
        case "recordSheet":     // the time alone over the recording's choice or card
            return null;
        case "flow":            // with the sand, no words; without it, "Listening"
            return IslandController.sandReady ? null : messageTextWing;
        }
        return messageTextWing;
    }

    function rightFor(state) {
        switch (state) {
        case "idle":
            if (root.loadedIdleSub.includes("t"))
                return timerWing;
            return null;
        case "open":
            // boring.notch OpenNotchHUD: a volume/brightness change while open takes the right
            // side of the header (BoringHeader.swift:38-40); the sheet stays put. Every other
            // peek that lands while open shows here too, compactly - it must not be lost.
            if (!IslandController.transientShowing)
                return batteryWing;
            if (IslandController.transientState === "volume" || IslandController.transientState === "brightness")
                return meterBarWing;
            return openPeekWing;
        case "volume":
            return null;
        case "brightness":
            return meterBarWing;
        case "track":
            return GlobalMenu.enabled ? null : trackArtistWing;
        case "activity":
            return activityBarWing;
        case "greeting":
            return GlobalMenu.enabled ? null : greetingDateWing;
        case "reload":
            return GlobalMenu.enabled ? null : reloadWordWing;
        case "brief":
            return briefRightWing;
        case "workspace":
            return workspaceNumeralWing;
        case "notification":
            return GlobalMenu.enabled ? null : notificationAppWing;
        case "wallpaper":
            return undoPillWing;
        case "window":
            return IslandController.payload?.pill ? windowPillWing : messageGlyphWing;
        case "update":
            return updateAnswerWing;
        case "updated":
            return IslandController.payload?.notes ? updatedNotesWing : messageGlyphWing;
        case "flow":
            if (IslandController.sandReady)     // the sand says it
                return null;
            return IslandController.payload?.writing ? flowWritingWing : flowLevelWing;
        case "notAnswering":
        case "recordSheet":
            return null;
        }
        return messageGlyphWing;
    }

    // A peek's one line as its point (left) and the rest (right): "Merged · Wedding#361", "9%. Plug in.", a text and its
    // value, or "Buds Pro connected" as the thing and what happened. An agent's "Needs you · menu" turns round, the name
    // first; an ask and Flow keep their whole line.
    function parts(state, p) {
        let point = (p?.text ?? "").replace(/\s+/g, " ").trim();
        let rest = (p?.value ?? "") + "";
        const dot = point.indexOf(" · ");
        if (state === "flow") {
            // whole
        } else if (dot > 0) {
            const after = point.slice(dot + 3);
            const before = point.slice(0, dot);
            if (state === "session") {
                point = after;
                rest = root.lower(before);
            } else {
                point = before;
                rest = rest.length > 0 ? `${after} · ${rest}` : after;
            }
        } else if (["battery", "charger", "chargerFault", "timerDone"].includes(state)) {
            const m = point.match(/^(.+?)\. (.+)$/);
            if (m) {
                point = m[1];
                rest = rest.length > 0 ? rest : root.lower(m[2]);
            }
        }
        if (rest.length === 0 && ["network", "timerDone", "activityDone", "activityFail"].includes(state)) {
            const m = point.replace(/\.$/, "").match(/^(.+) (connected|disconnected|on|off|dropped|done|failed)$/);
            if (m) {
                point = m[1];
                rest = m[2];
            } else if (state === "network" && (p?.icon ?? "").startsWith("wifi")) {
                rest = "Wi-Fi";
            }
        }
        if (state === "layout" && rest.length === 0)
            rest = "keyboard";
        return { "point": point.replace(/\.$/, ""), "rest": rest.replace(/\.$/, "") };
    }
    function lower(s) {
        return s.length > 0 ? s.charAt(0).toLowerCase() + s.slice(1) : s;
    }

    component WingText: StyledText {
        font.family: Appearance.font.family.condensed
        font.pixelSize: 15
        font.weight: Font.DemiBold
        font.variableAxes: ({ "wght": 600 })
        elide: Text.ElideRight
        maximumLineCount: 1   // a wing is one line
        color: IslandController.contentColor
    }

    // -- idle
    Component {
        id: globalMenuWing
        Item {
            id: menuStripWrap
            clip: true

            readonly property string liveAppKey: `${GlobalMenu.focusedClass}|${GlobalMenu.appName}`
            property string shownAppKey: ""
            property string shownAppName: GlobalMenu.appName
            property string shownIconSource: GlobalMenu.appIconSource
            property string shownIconSymbol: GlobalMenu.appIconSymbol
            property var shownTopItems: GlobalMenu.topItems
            property real swapOpacity: 1
            property real swapOffsetY: 0

            function syncShownApp() {
                menuStripWrap.shownAppKey = menuStripWrap.liveAppKey;
                menuStripWrap.shownAppName = GlobalMenu.appName;
                menuStripWrap.shownIconSource = GlobalMenu.appIconSource;
                menuStripWrap.shownIconSymbol = GlobalMenu.appIconSymbol;
                menuStripWrap.shownTopItems = GlobalMenu.topItems;
            }

            Component.onCompleted: menuStripWrap.syncShownApp()

            onLiveAppKeyChanged: {
                if (menuStripWrap.shownAppKey.length === 0) {
                    menuStripWrap.syncShownApp();
                    return;
                }
                if (menuStripWrap.liveAppKey !== menuStripWrap.shownAppKey)
                    appSwapAnim.restart();
            }

            Connections {
                target: GlobalMenu
                function onTopItemsChanged() {
                    if (!appSwapAnim.running && menuStripWrap.liveAppKey === menuStripWrap.shownAppKey)
                        menuStripWrap.shownTopItems = GlobalMenu.topItems;
                }
                function onAppIconSourceChanged() {
                    if (!appSwapAnim.running && menuStripWrap.liveAppKey === menuStripWrap.shownAppKey)
                        menuStripWrap.shownIconSource = GlobalMenu.appIconSource;
                }
                function onAppIconSymbolChanged() {
                    if (!appSwapAnim.running && menuStripWrap.liveAppKey === menuStripWrap.shownAppKey)
                        menuStripWrap.shownIconSymbol = GlobalMenu.appIconSymbol;
                }
            }

            SequentialAnimation {
                id: appSwapAnim
                ParallelAnimation {
                    NumberAnimation {
                        target: menuStripWrap
                        property: "swapOpacity"
                        to: 0
                        duration: 85
                        easing.type: Easing.OutCubic
                    }
                    NumberAnimation {
                        target: menuStripWrap
                        property: "swapOffsetY"
                        to: -5
                        duration: 85
                        easing.type: Easing.OutCubic
                    }
                }
                ScriptAction {
                    script: {
                        menuStripWrap.syncShownApp();
                        menuStripWrap.swapOffsetY = 5;
                    }
                }
                ParallelAnimation {
                    NumberAnimation {
                        target: menuStripWrap
                        property: "swapOpacity"
                        to: 1
                        duration: 185
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: Appearance.animationCurves.expressiveEffects
                    }
                    NumberAnimation {
                        target: menuStripWrap
                        property: "swapOffsetY"
                        to: 0
                        duration: 185
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: Appearance.animationCurves.expressiveEffects
                    }
                }
            }

            Row {
                id: menuRow
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2
                opacity: menuStripWrap.swapOpacity
                transform: Translate {
                    y: menuStripWrap.swapOffsetY
                }

                function syncBarWidth() {
                    if (menuRow.implicitWidth > 0)
                        GlobalMenu.actionBarWidth = menuRow.implicitWidth;
                }
                onImplicitWidthChanged: menuRow.syncBarWidth()
                onWidthChanged: menuRow.syncBarWidth()
                Component.onCompleted: Qt.callLater(menuRow.syncBarWidth)

                // Keep compact timer glyph on the far left when active (music lives right of the clock)
                TimerGlyph {
                    visible: root.loadedIdleSub.includes("t")
                    anchors.verticalCenter: parent.verticalCenter
                }

                // Active application name (bold & clickable, like macOS)
                Item {
                    id: appMenuBtn
                    readonly property bool isOpen: GlobalMenu.isOpen && GlobalMenu.openMenuId === GlobalMenu.appMenuItem.id
                    readonly property bool isHighlighted: GlobalMenu.barFocused && GlobalMenu.highlightedTopIndex === 0
                    anchors.verticalCenter: parent.verticalCenter
                    implicitWidth: appContentRow.implicitWidth + 18
                    implicitHeight: 28

                    function syncX() {
                        const pt = appMenuBtn.mapToItem(null, 0, 0);
                        GlobalMenu.registerTopButtonX(0, pt.x, root.screenData);
                    }
                    Component.onCompleted: Qt.callLater(syncX)
                    onXChanged: Qt.callLater(syncX)

                    GlassHoverPill {
                        anchors.fill: parent
                        active: appMenuBtn.isOpen || appMenuBtn.isHighlighted
                        hovered: appBtnMouse.containsMouse
                    }

                    Row {
                        id: appContentRow
                        anchors.centerIn: parent
                        spacing: 6

                        IconImage {
                            visible: menuStripWrap.shownIconSource.length > 0
                            anchors.verticalCenter: parent.verticalCenter
                            implicitSize: 15
                            source: menuStripWrap.shownIconSource
                            smooth: true
                            mipmap: true
                        }

                        MaterialSymbol {
                            visible: menuStripWrap.shownIconSymbol.length > 0
                            anchors.verticalCenter: parent.verticalCenter
                            text: menuStripWrap.shownIconSymbol
                            iconSize: 15
                            color: Tacit.inkMain
                        }

                        StyledText {
                            id: appNameText
                            anchors.verticalCenter: parent.verticalCenter
                            text: menuStripWrap.shownAppName
                            font.family: Appearance.font.family.main
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            color: Tacit.inkMain
                            elide: Text.ElideRight
                            maximumLineCount: 1
                        }
                    }

                    MouseArea {
                        id: appBtnMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: {
                            const pt = appMenuBtn.mapToItem(null, 0, 0);
                            GlobalMenu.hoverTopMenu(GlobalMenu.appMenuItem, pt.x, root.screenData);
                        }
                        onExited: {
                            if (!GlobalMenu.isOpen)
                                GlobalMenu.cancelHoverOpen();
                        }
                        onClicked: {
                            const pt = appMenuBtn.mapToItem(null, 0, 0);
                            GlobalMenu.openTopMenu(GlobalMenu.appMenuItem, pt.x, root.screenData);
                        }
                    }
                }

                // Top-level application menus (File, Edit, View, ...)
                Repeater {
                    model: menuStripWrap.shownTopItems
                    delegate: Item {
                        id: menuBtn
                        required property var modelData
                        required property int index
                        readonly property int topIndex: menuBtn.index + 1
                        readonly property bool isOpen: GlobalMenu.isOpen && GlobalMenu.openMenuId === modelData?.id
                        readonly property bool isHighlighted: GlobalMenu.barFocused && GlobalMenu.highlightedTopIndex === menuBtn.topIndex

                        anchors.verticalCenter: parent.verticalCenter
                        implicitWidth: btnText.implicitWidth + 18
                        implicitHeight: 28

                        function syncX() {
                            const pt = menuBtn.mapToItem(null, 0, 0);
                            GlobalMenu.registerTopButtonX(menuBtn.topIndex, pt.x, root.screenData);
                        }
                        Component.onCompleted: Qt.callLater(syncX)
                        onXChanged: Qt.callLater(syncX)

                        GlassHoverPill {
                            anchors.fill: parent
                            active: menuBtn.isOpen || menuBtn.isHighlighted
                            hovered: btnMouse.containsMouse
                        }

                        StyledText {
                            id: btnText
                            anchors.centerIn: parent
                            text: menuBtn.modelData?.label ?? ""
                            font.family: Appearance.font.family.main
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            color: (menuBtn.isOpen || menuBtn.isHighlighted || btnMouse.containsMouse) ? Tacit.inkMain : Tacit.inkSec
                            maximumLineCount: 1
                        }

                        MouseArea {
                            id: btnMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onEntered: {
                                const pt = menuBtn.mapToItem(null, 0, 0);
                                GlobalMenu.hoverTopMenu(menuBtn.modelData, pt.x, root.screenData);
                            }
                            onExited: {
                                if (!GlobalMenu.isOpen)
                                    GlobalMenu.cancelHoverOpen();
                            }
                            onClicked: {
                                const pt = menuBtn.mapToItem(null, 0, 0);
                                GlobalMenu.openTopMenu(menuBtn.modelData, pt.x, root.screenData);
                            }
                        }
                    }
                }

                HoverHandler {
                    onHoveredChanged: GlobalMenu.barHovered = hovered
                }
            }

            Component.onDestruction: GlobalMenu.barHovered = false
        }
    }

    Component {
        id: idleMediaRightWing
        Item {
            // Music sits between the centre clock and whatever is on the right (timer / status glyph)
            Row {
                id: mediaNearClock
                anchors.left: parent.left
                anchors.leftMargin: 6
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8

                StripArt {
                    anchors.verticalCenter: parent.verticalCenter
                    source: MprisController.activePlayer?.trackArtUrl ?? ""
                    opacity: MprisController.isPlaying ? 1 : 0.5
                    Behavior on opacity {
                        Anim { type: Anim.DefaultEffects }
                    }
                }

                Visualizer {
                    anchors.verticalCenter: parent.verticalCenter
                    vertical: false
                    isMaterial: false
                    barCount: 5
                    dotSize: 2
                    dotSpacing: 2
                    maxVisualizerValue: 1000
                    maxBarHeight: 14
                    implicitWidth: barCount * (dotSize + dotSpacing)
                    implicitHeight: 16
                    opacity: MprisController.isPlaying ? 1 : 0.4
                    layer.enabled: true
                    layer.effect: ColorOverlay {
                        color: Tacit.inkMeta
                    }
                }
            }

            // If a timer is also running, keep it anchored on the far right of this wing
            Row {
                visible: root.loadedIdleSub.includes("t")
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 5
                readonly property bool pomodoro: TimerService.pomodoroRunning
                readonly property int secondsLeft: pomodoro ? TimerService.pomodoroSecondsLeft : TimerService.countdownSecondsLeft

                TimerGlyph {
                    anchors.verticalCenter: parent.verticalCenter
                    iconSize: 16
                }
                StripNum {
                    anchors.verticalCenter: parent.verticalCenter
                    text: TimerService.formatSeconds(Math.max(0, parent.secondsLeft))
                }
            }
        }
    }

    Component {
        id: artWing
        Item {
            StripArt {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                source: MprisController.activePlayer?.trackArtUrl ?? ""
                opacity: MprisController.isPlaying ? 1 : 0.5
                Behavior on opacity {
                    Anim {
                        type: Anim.DefaultEffects
                    }
                }
            }
        }
    }
    Component {
        id: spectrumWing
        Item {
            Visualizer {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                vertical: false
                isMaterial: false
                barCount: 5
                dotSize: 2
                dotSpacing: 2
                maxVisualizerValue: 1000
                maxBarHeight: 14
                implicitWidth: barCount * (dotSize + dotSpacing)
                implicitHeight: 16
                opacity: MprisController.isPlaying ? 1 : 0.4
                // the shared widget draws in the accent; here it takes the quiet ink (light means AI at work)
                layer.enabled: true
                layer.effect: ColorOverlay {
                    color: Tacit.inkMeta
                }
            }
        }
    }

    // A running timer at rest, symmetric around the clock: glyph in the left wing, time left
    // in the right. With media showing the art keeps the left wing and the glyph joins the
    // time on the right. Pomodoro break = coffee; numbers in the content colour like the clock.
    component TimerGlyph: MaterialSymbol {
        text: TimerService.pomodoroRunning && TimerService.pomodoroBreak ? "coffee" : "timer"
        iconSize: 17
        color: Tacit.inkMeta
    }
    Component {
        id: timerGlyphWing
        Item {
            TimerGlyph {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
            }
        }
    }
    Component {
        id: timerWing
        Item {
            readonly property bool pomodoro: TimerService.pomodoroRunning
            readonly property int secondsLeft: pomodoro ? TimerService.pomodoroSecondsLeft : TimerService.countdownSecondsLeft
            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 5
                TimerGlyph {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: IslandController.mediaVisible
                    iconSize: 16
                }
                StripNum {
                    anchors.verticalCenter: parent.verticalCenter
                    text: TimerService.formatSeconds(Math.max(0, parent.parent.secondsLeft))
                }
            }
        }
    }

    // -- open (boring.notch BoringHeader: date where their tabs were, battery right)
    Component {
        id: dateWing
        Item {
            WingText {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: Qt.formatDate(new Date(), "ddd d MMM")
                color: IslandController.subtextColor
            }
        }
    }
    Component {
        id: batteryWing
        Item {
            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4
                MaterialSymbol {
                    visible: Battery.available
                    anchors.verticalCenter: parent.verticalCenter
                    text: Battery.isPluggedIn ? "bolt" : (Battery.percentage <= 0.2 ? "battery_alert" : "battery_full")
                    iconSize: 16
                    color: !Battery.isPluggedIn && Battery.percentage <= 0.2 ? Tacit.inkMain : IslandController.subtextColor
                }
                WingText {
                    visible: Battery.available
                    anchors.verticalCenter: parent.verticalCenter
                    // Time left, not just percent: a 4 AM session on battery wants to know
                    // when to plug in. Battery's measured estimate, shown only once it has one; plugged in
                    // while the pack still drains says so instead of a time to full.
                    text: {
                        const pct = `${Math.round(Battery.percentage * 100)}%`;
                        if (Battery.drainingOnAc)
                            return `${pct} · not charging`;
                        const secs = Battery.isCharging ? Battery.timeToFull : Battery.timeToEmpty;
                        if (!(secs > 60))
                            return pct;
                        const m = Math.round(secs / 60);
                        const span = m >= 60 ? `${Math.floor(m / 60)}h ${m % 60}m` : `${m}m`;
                        return Battery.isCharging ? `${pct} · ${span} to full` : `${pct} · ${span}`;
                    }
                    font.family: Appearance.font.family.numbers
                    color: IslandController.subtextColor
                }
            }
        }
    }

    // A peek while open: glyph + one line, right-aligned, in place of the battery.
    Component {
        id: openPeekWing
        Item {
            id: wingItem
            readonly property var p: IslandController.payload
            readonly property string line: {
                const state = IslandController.transientState;
                if (state === "track")
                    return wingItem.p?.title ?? "";
                if (state === "workspace")
                    return `Workspace ${wingItem.p?.number ?? ""}`;
                if (state === "activity")
                    return wingItem.p?.name ?? "";
                if (state === "notification")
                    return wingItem.p?.summary ?? "";
                return wingItem.p?.text ?? "";
            }
            readonly property string icon: {
                const state = IslandController.transientState;
                if (state === "track")
                    return "music_note";
                if (state === "workspace")
                    return "grid_view";
                if (state === "activity")
                    return "progress_activity";
                if (state === "notification")
                    return "notifications";
                if (state === "greeting")
                    return "waving_hand";
                return wingItem.p?.icon ?? "info";
            }
            WingText {
                anchors.left: parent.left
                anchors.right: peekGlyph.left
                anchors.rightMargin: 6
                anchors.verticalCenter: parent.verticalCenter
                horizontalAlignment: Text.AlignRight
                text: parent.line
            }
            MaterialSymbol {
                id: peekGlyph
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: parent.icon
                iconSize: 18
                color: IslandController.contentColor
            }
        }
    }

    // -- volume / brightness (boring.notch InlineHUD: icon + name left, bar + % right)
    component Meter: QtObject {
        readonly property string kind: IslandController.payload?.kind ?? "volume"
        readonly property bool isGamma: kind === "gamma"
        readonly property bool isBrightness: kind === "brightness" || isGamma
        readonly property bool muted: !isBrightness && (Audio.sink?.audio.muted ?? false)
        readonly property real value: isGamma ? Hyprsunset.gamma / 100 : isBrightness ? IslandController.focusedBrightness : (Audio.sink?.audio.volume ?? 0)
        readonly property string glyph: {
            if (isGamma)
                return "contrast";
            if (isBrightness)
                return "brightness_6";
            if (muted)
                return "volume_off";
            if (value < 0.01)
                return "volume_mute";
            if (value < 0.5)
                return "volume_down";
            return "volume_up";
        }
    }
    Component {
        id: meterLabelWing
        Item {
            Meter { id: meter }
            StripWords {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: meter.isGamma ? "Gamma" : meter.isBrightness ? "Brightness" : (meter.muted ? "Muted" : "Volume")
            }
        }
    }
    Component {
        id: meterBarWing
        Item {
            Meter { id: meter }
            StripBar {
                anchors.left: parent.left
                anchors.right: numeral.left
                anchors.rightMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                value: meter.value
            }
            StripNum {
                id: numeral
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: 40
                horizontalAlignment: Text.AlignRight
                point: true
                text: `${Math.round(meter.value * 100)}%`
            }
        }
    }

    // -- new track (boring.notch inline sneak peek: art + title left, artist right)
    Component {
        id: trackTitleWing
        Item {
            StripArt {
                id: art
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                source: IslandController.payload?.art ?? ""
            }
            StripWords {
                anchors.left: art.right
                anchors.leftMargin: 8
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                point: true
                text: IslandController.payload?.title ?? ""
            }
        }
    }
    Component {
        id: trackArtistWing
        Item {
            StripWords {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                horizontalAlignment: Text.AlignRight
                text: IslandController.payload?.artist ?? ""
            }
        }
    }

    // -- one-line messages (battery, charger, timerDone, network, activityDone/Fail...): the point left - a download or a
    // screenshot with the thing itself, an agent waiting with a dot - and the rest right, in place of a glyph
    Component {
        id: messageTextWing
        Item {
            id: messageItem
            readonly property string path: root.loadedState === "download" ? (IslandController.payload?.path ?? "") : ""
            readonly property bool showsThing: /\.(png|jpe?g|webp|bmp|gif|pdf)$/i.test(messageItem.path)
            readonly property bool waiting: root.loadedState === "session" && IslandController.payload?.icon === "back_hand"
            StripArt {
                id: thing
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                visible: messageItem.showsThing
                source: messageItem.showsThing ? messageItem.path : ""
                wide: IslandController.screenshotDir.length > 0 && messageItem.path.startsWith(IslandController.screenshotDir + "/")
                veil: /\.pdf$/i.test(messageItem.path) ? 0.3 : 0.15
            }
            StripDot {
                id: waitDot
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                visible: messageItem.waiting
            }
            StripWords {
                anchors.left: parent.left
                anchors.leftMargin: messageItem.showsThing ? thing.width + 8 : messageItem.waiting ? waitDot.width + 8 : 0
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                point: true
                // a file's name keeps its end (".pdf")
                elide: messageItem.path !== "" ? Text.ElideMiddle : Text.ElideRight
                text: root.parts(root.loadedState, IslandController.payload).point
            }
        }
    }
    Component {
        id: messageGlyphWing
        Item {
            StripWords {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                horizontalAlignment: Text.AlignRight
                text: root.parts(root.loadedState, IslandController.payload).rest
            }
        }
    }

    // -- wallpaper: the one peek with a control. A slip of the hand changed the whole desktop;
    // the way back is a pill, not a hint.
    Component {
        id: undoPillWing
        Item {
            StripPill {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: "Undo"
                ring: true
                action: () => IslandController.wallpaperUndo()
            }
        }
    }

    // -- the window band (WindowBand.qml): the way back from what a gesture did - Reopen, Show or Undo
    Component {
        id: windowPillWing
        Item {
            StripPill {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: IslandController.payload?.pill ?? ""
                ring: true
                action: () => {
                    const p = IslandController.payload;
                    IslandController.dismiss();
                    WindowBand.act(p?.verb ?? "", p?.address ?? "");
                }
            }
        }
    }

    // -- updates downloaded: installed while the computer restarts, now or tonight (Updates.qml)
    Component {
        id: updateAnswerWing
        Item {
            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 12
                StripPill {
                    text: "Tonight"
                    action: () => { IslandController.dismiss(); Updates.tonight(); }
                }
                StripPill {
                    text: "Restart"
                    ring: true
                    action: () => Updates.restartNow()
                }
            }
        }
    }

    // -- updated: what changed, in Settings
    Component {
        id: updatedNotesWing
        Item {
            StripPill {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: "What's new"
                action: () => { IslandController.dismiss(); Updates.openNotes(); }
            }
        }
    }

    // -- Flow (dictation): five bars that move with your voice, then the turning shape
    Component {
        id: flowLevelWing
        Item {
            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 3
                Repeater {
                    // the middle bars reach highest, so a word reads as a swell
                    model: [0.55, 0.8, 1.0, 0.8, 0.55]
                    delegate: Rectangle {
                        required property real modelData
                        width: 3
                        radius: 1.5
                        height: Math.max(4, 18 * Math.min(1, Dictation.level * 1.6) * modelData)
                        anchors.verticalCenter: parent.verticalCenter
                        color: Tacit.inkMain
                        Behavior on height { NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }
                    }
                }
            }
        }
    }
    Component {
        id: flowWritingWing
        Item {
            MaterialLoadingIndicator {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                implicitSize: 22
                colBg: "transparent"
                colShape: IslandController.contentColor
                loading: true
            }
        }
    }

    // -- workspace
    Component {
        id: workspaceLabelWing
        Item {
            MaterialSymbol {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: "grid_view"
                iconSize: 16
                color: IslandController.subtextColor
            }
        }
    }
    Component {
        id: workspaceNumeralWing
        Item {
            StripNum {
                id: numeral
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                point: true
                text: IslandController.payload?.number ?? 0
                onTextChanged: entry.restart()
                Component.onCompleted: entry.restart()
                SpringAnimation {
                    id: entry
                    target: numeral
                    property: "scale"
                    from: 0.7
                    to: 1.0
                    spring: 6.0
                    damping: 0.28
                    mass: 0.9
                    epsilon: 0.01
                }
            }
        }
    }

    // -- live activity
    Component {
        id: activityNameWing
        Item {
            StripWords {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                point: true
                text: {
                    const name = IslandController.payload?.name ?? "";
                    const detail = IslandController.payload?.text ?? "";
                    return detail.length > 0 ? `${name} · ${detail}` : name;
                }
            }
        }
    }
    Component {
        id: activityBarWing
        Item {
            id: activityWing
            readonly property int percent: Math.max(0, Math.min(100, IslandController.payload?.percent ?? 0))
            // no percent to tell (an agent working): the sand dot, still (light means AI at work)
            readonly property bool spinning: (IslandController.payload?.percent ?? 0) < 0
            StripDot {
                visible: activityWing.spinning
                anchors.right: parent.right
                anchors.rightMargin: 4
                anchors.verticalCenter: parent.verticalCenter
                sand: true
            }
            StripBar {
                visible: !activityWing.spinning
                anchors.left: parent.left
                anchors.right: numeral.left
                anchors.rightMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                value: activityWing.percent / 100
            }
            StripNum {
                id: numeral
                visible: !activityWing.spinning
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: 40
                horizontalAlignment: Text.AlignRight
                text: `${activityWing.percent}%`
            }
        }
    }

    // -- after a reload: the Tacit mark, spaced caps (the wordmark's form), letters arriving left to
    // right; "updated" in light lowercase on the other side of the clock.
    Component {
        id: reloadMarkWing
        Item {
            Row {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                spacing: 5
                Repeater {
                    model: ["T", "A", "C", "I", "T"]
                    StyledText {
                        id: letter
                        required property string modelData
                        required property int index
                        text: letter.modelData
                        font.family: Appearance.font.family.title
                        font.variableAxes: Appearance.font.variableAxes.title
                        font.pixelSize: 15
                        color: IslandController.contentColor
                        opacity: 0
                        transform: Translate { id: rise; y: 3 }
                        SequentialAnimation {
                            running: true
                            PauseAnimation { duration: 120 + letter.index * 40 }
                            ParallelAnimation {
                                NumberAnimation { target: letter; property: "opacity"; to: 1; duration: Appearance.animation.elementMoveFast.duration; easing.type: Easing.BezierSpline; easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve }
                                NumberAnimation { target: rise; property: "y"; to: 0; duration: Appearance.animation.elementMoveFast.duration; easing.type: Easing.BezierSpline; easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve }
                            }
                        }
                    }
                }
            }
        }
    }
    Component {
        id: reloadWordWing
        Item {
            StripWords {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: "updated"
                opacity: 0
                NumberAnimation on opacity {
                    to: 1
                    // after the last letter
                    duration: Appearance.animation.elementMoveFast.duration
                    running: false
                    id: wordIn
                }
                Timer { interval: 120 + 5 * 40; running: true; onTriggered: wordIn.start() }
            }
        }
    }

    // -- greeting
    Component {
        id: greetingWing
        Item {
            StripWords {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                point: true
                text: (IslandController.payload?.text ?? "").replace(/\.$/, "")
            }
        }
    }
    // The restart brief: uncommitted repos, text only.
    Component {
        id: briefLeftWing
        Item {
            StripWords {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                point: true
                text: IslandController.payload?.left ?? ""
            }
        }
    }
    Component {
        id: briefRightWing
        Item {
            StripWords {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                horizontalAlignment: Text.AlignRight
                text: IslandController.payload?.right ?? ""
            }
        }
    }
    Component {
        id: greetingDateWing
        Item {
            StripWords {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                horizontalAlignment: Text.AlignRight
                text: Qt.formatDate(new Date(), "ddd d MMM")
            }
        }
    }

    // -- notification (off by default; popups live top-right)
    Component {
        id: notificationTextWing
        Item {
            StripWords {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                point: true
                text: IslandController.payload?.summary ?? ""
            }
        }
    }
    Component {
        id: notificationAppWing
        Item {
            StripWords {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                horizontalAlignment: Text.AlignRight
                text: IslandController.payload?.appName ?? ""
            }
        }
    }
}
