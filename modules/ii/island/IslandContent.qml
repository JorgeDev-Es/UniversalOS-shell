pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Widgets
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

/**
 * The quiet notch, after boring.notch (ContentView.swift). One 34px header docked into the
 * top edge, the time always in its centre; a sheet opens under it.
 *
 *   rest    [art]  time · glyph  [spectrum]      wings only while playing
 *   peek    [icon + name]  time  [bar + %]       width only, 1.5-4s, then back
 *   hover   the sheet opens (0.3s dwell) and closes 100ms after the pointer leaves
 *   click   opens too; a click on a peek dismisses it
 *
 * The sheet OVERLAYS windows like a menu (no reflow, nothing moves under the pointer); the
 * reserve is the header alone. Shape first, content after.
 */
Item {
    id: root

    // boring.notch: minimumHoverDuration 0.3s opens (Constants.swift:79, openNotchOnHover
    // default true); leaving closes after 100ms (ContentView.swift handleHover). While open,
    // peeks do not touch the header (their sneak peek is suppressed when open).
    property bool open: false
    // No tabs: the notch decides. A drag over it, or files already parked, and the sheet IS the
    // shelf; empty the shelf and the next open is the player. The choice is made when the sheet
    // opens and stays until it closes, so clearing the shelf or a drag leaving never swaps the
    // content under the pointer.
    property bool dragOver: false
    property bool droppedThisDrag: false
    property string view: "home"
    // the recording's sheet (states/IslandRecord.qml): "choose" from Super+Shift+R, "saved" when one has just ended
    property string recordMode: "choose"
    property bool recordActed: false
    // A tile being dragged OUT of the shelf keeps the sheet open until the drag ends, and a
    // sheet opened for a drop on the desktop stays until the pointer has visited it.
    property bool rowDragging: false  // a recents row being dragged out

    // Keyboard: the selected row while the sheet was opened from a key. Up/Down move over
    // sessions then arrivals, Enter does what a click does, Esc closes. Focus is released
    // the moment the sheet closes, however it closes.
    property int selected: -1
    readonly property int rowCount: IslandController.openRecents.length
    // Which screen this notch is on, and whether the keyboard belongs to it: a key-driven open
    // is one sheet on one monitor, and only that one may take the keyboard or give it back.
    property ShellScreen screenData: null
    property bool windowVisible: true
    property var monitorData: null
    readonly property bool keyScreen: root.screenData === null
        || IslandController.keyboardScreen === ""
        || IslandController.keyboardScreen === root.screenData.name
    // Another screen just took the keyboard: this notch's key-driven sheet is not the one being
    // typed into any more, so it does not stay open behind it.
    onKeyScreenChanged: if (!root.keyScreen && root.open && root.view === "record") root.open = false;
    onOpenChanged: {
        if (!root.open) {
            root.selected = -1;
            if (root.keyScreen)
                IslandController.keyboard = false;
            // the card went unused: it folds away into a line
            if (root.view === "record" && root.recordMode === "saved" && !root.recordActed && root.keyScreen) {
                const dir = Persistent.states.record.file.replace(/\/[^\/]*$/, "").replace(/^.*\//, "");
                IslandController.request("recordSaved", { "text": `Recording saved · in ${dir}`, "icon": "movie" }, 60);
            }
        } else if (IslandController.keyboard) {
            root.selected = root.rowCount > 0 ? 0 : -1;
            root.forceActiveFocus();
        }
    }
    focus: IslandController.keyboard && root.open
    Keys.onPressed: event => {
        if (!IslandController.keyboard || !root.open)
            return;
        if (root.view === "record") {
            if (event.key === Qt.Key_Escape) {
                root.pinnedUntilVisit = false;
                root.open = false;
                event.accepted = true;
            } else if (sheetLoader.item?.keyPressed) {
                sheetLoader.item.keyPressed(event);
            }
            return;
        }
        if (event.key === Qt.Key_Down || event.key === Qt.Key_Tab) {
            if (root.rowCount > 0)
                root.selected = (root.selected + 1) % root.rowCount;
            event.accepted = true;
        } else if (event.key === Qt.Key_Up || event.key === Qt.Key_Backtab) {
            if (root.rowCount > 0)
                root.selected = (root.selected - 1 + root.rowCount) % root.rowCount;
            event.accepted = true;
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            root.activateSelected();
            event.accepted = true;
        } else if (event.key === Qt.Key_Escape) {
            root.pinnedUntilVisit = false;
            root.open = false;
            event.accepted = true;
        }
    }
    function activateSelected() {
        if (root.selected < 0 || root.selected >= IslandController.openRecents.length)
            return;
        Recents.activate(IslandController.openRecents[root.selected]);
        root.pinnedUntilVisit = false;
        root.open = false;
    }
    readonly property bool draggingOut: (sheetLoader.item?.draggingOut ?? false) || root.rowDragging
    property bool pinnedUntilVisit: false
    onDraggingOutChanged: {
        if (!root.draggingOut && !islandHover.hovered)
            leaveTimer.restart();
    }
    // One line per transition in ~/.cache/qs-startup.log; cheap, and the only way to tell a
    // stuck sheet from a spurious hover after the fact.

    readonly property bool peekShowing: IslandController.transientShowing && !root.open
    // A peek does not open the notch, so the dwell timer is not armed while one is up - and the
    // pointer arriving during one is an edge that never comes again. Watch the condition: when
    // the peek resolves and the pointer is still here, the dwell starts then.
    onPeekShowingChanged: {
        if (root.peekShowing)
            hoverTimer.stop();
        else if (islandHover.hovered && Config.options.island.hoverExpand && !IslandController.recording)
            hoverTimer.restart();
    }
    readonly property string headerState: root.open
        ? (root.view === "record" ? "recordSheet" : "open")
        : (root.peekShowing ? IslandController.transientState : "idle")

    readonly property var headerGeometry: IslandController.geometryFor(root.headerState)
    readonly property var openGeometry: IslandController.geometryFor("open")
    property real radius: root.open ? root.openGeometry.r : root.headerGeometry.r
    // The cove stays 6 open and closed (theirs grows to 19; see IslandController.geometryFor).
    property real fillet: root.open ? root.openGeometry.f : root.headerGeometry.f

    // boring.notch: open = spring(response 0.42, damping 0.8) - a touch of overshoot; close =
    // spring(0.45, damping 1.0) - none (ContentView.swift:123-124). Peeks morph on the fast
    // spatial curve like every other width change in the shell.
    readonly property int geometryDuration: root.open
        ? Appearance.animationCurves.expressiveDefaultSpatialDuration
        : (root.peekShowing ? Appearance.animationCurves.expressiveFastSpatialDuration : 450)
    readonly property list<real> geometryCurve: root.open
        ? Appearance.animationCurves.expressiveDefaultSpatial
        : (root.peekShowing ? Appearance.animationCurves.expressiveFastSpatial : Appearance.animationCurves.emphasizedDecel)

    readonly property real horizontalMargin: Math.max(Config.options.island.topMargin, 8)
    implicitWidth: root.open ? (root.view === "record" ? (root.recordMode === "saved" ? 520 : 660) : root.openGeometry.w) : Math.max(200, (root.screenData?.width ?? 1920) - 2 * root.horizontalMargin)

    readonly property bool timerRunning: IslandController.focusRunning
    // an app not answering: the prompt's body under the header
    readonly property real promptHeight: root.peekShowing && root.headerState === "notAnswering" ? 108 : 0
    implicitHeight: 34 + root.promptHeight + (root.open ? (root.view === "shelf" ? 150 + IslandController.openRowsHeight + (root.timerRunning ? 36 : 0) : root.view === "record" ? (root.recordMode === "saved" ? 94 : 82) : root.openGeometry.h) : 0)

    Behavior on implicitWidth {
        NumberAnimation {
            duration: root.geometryDuration
            easing.type: Easing.BezierSpline
            easing.bezierCurve: root.geometryCurve
        }
    }
    Behavior on implicitHeight {
        id: heightBehavior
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
    Behavior on fillet {
        NumberAnimation {
            duration: root.geometryDuration
            easing.type: Easing.BezierSpline
            easing.bezierCurve: root.geometryCurve
        }
    }

    // Compile the sheets once at startup so the first open is never cold.
    property var warmStates: []
    Component.onCompleted: {
        const c = Qt.createComponent(Qt.resolvedUrl("states/IslandSheet.qml"), Component.Asynchronous);
        root.warmStates.push(c);
        // The shelf is the heaviest and the one a drag always loads.
        root.warmStates.push(Qt.createComponent(Qt.resolvedUrl("states/IslandShelf.qml"), Component.Asynchronous));
        const r = Qt.createComponent(Qt.resolvedUrl("states/IslandRecord.qml"), Component.Asynchronous);
        r.statusChanged.connect(() => { if (r.status === Component.Error) console.warn("[Island] Record:", r.errorString()); });
        root.warmStates.push(r);
    }

    // Docked into the top edge as ONE silhouette (body + coves, one fill, one outline that
    // follows the coves) -- see DockedRect.qml. Closed, the 6px cove is a seam you feel rather
    // than see; open, the 19px cove is the curve you asked for from caelestia.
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
        compositorX: (root.monitorData?.x ?? 0) + ((root.screenData?.width ?? 1920) - root.width) * 0.5
        compositorY: (root.monitorData?.y ?? 0) + IslandController.effectiveTopMargin
        shadowEnabled: root.open
        interactive: !root.open
        designUnit: 0.85
        hoverWobble: Appearance.liquidGlass.enabled && !root.open
        dropletEnabled: Appearance.liquidGlass.enabled && !root.open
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
        // No outline. Neither reference has one (boring.notch is a black cut-out, caelestia's
        // panels are unstroked), and ours was darker than a light window behind the sheet, so
        // it read as a black fringe down the right wall and around the bottom-right curve.
        // The frost over the compositor blur is the separation.
        borderWidth: 0

        Connections {
            target: root
            function onOpenChanged() {
                if (!Appearance.liquidGlass.enabled)
                    return;
                background.triggerGlow(0, 0);
                if (!root.open)
                    background.triggerDropletPulse(0.42);
            }
        }
    }

    // Hover lives on a handler, not on the MouseArea below: buttons in the strip and the sheet
    // would otherwise steal the hover and fold the notch as the pointer reaches them.
    HoverHandler {
        id: islandHover
        onHoveredChanged: {
            // a recording widens the notch for its Stop only while the hand is on it, so at rest the time keeps the
            // middle (IslandController.centreWidth)
            IslandController.notchHovered = islandHover.hovered;
            if (islandHover.hovered) {
                leaveTimer.stop();
                if (root.pinnedUntilVisit) {
                    root.pinnedUntilVisit = false;
                    pinTimer.stop();
                }
                // boring.notch: hovering a sneak peek does not open the notch. Nor does hovering a recording: the
                // resting notch is its Stop.
                if (Config.options.island.hoverExpand && !root.peekShowing && !IslandController.recording)
                    hoverTimer.restart();
            } else {
                hoverTimer.stop();
                leaveTimer.restart();
            }
        }
    }

    Timer {
        id: hoverTimer
        interval: 300
        repeat: false
        // a window held by its band on the way to the notch must not meet the sheet opening over it
        onTriggered: if (!IslandController.recording && !IslandController.recordArming && WindowBand.dragAddress === "") root.openSheet()
    }

    function openSheet() {
        if (!root.open) {
            root.view = (root.dragOver || DropShelf.items.length > 0) ? "shelf" : "home";
            IslandController.snapshotRows(!root.dragOver, root.view === "shelf");
        }
        root.open = true;
    }

    Timer {
        id: leaveTimer
        interval: 100
        repeat: false
        onTriggered: root.fold()
    }

    function fold() {
        hoverTimer.stop();
        leaveTimer.stop();
        if (root.draggingOut || root.pinnedUntilVisit)
            return;
        if (root.view === "record" && root.recordMode === "choose" && root.open)   // so does the recording's choice
            return;
        root.open = false;
    }

    // Files dropped on the desktop used to open a floating shelf window at the drop point; the
    // notch is the shelf now. Open here, pinned until the pointer comes and goes, or 6s.
    // The flag is a pulse, not a state: it is cleared here the moment it arrives. The old window
    // (dropover/DropShelfPanel) binds its visibility to the same flag, so the panel family loads
    // it only when the notch is off.
    Connections {
        target: GlobalStates

        function onDropShelfOpenChanged() {
            if (!GlobalStates.dropShelfOpen)
                return;
            GlobalStates.dropShelfOpen = false;
            root.view = "shelf";
            if (!root.open)
                IslandController.snapshotRows(false, true);
            root.open = true;
            root.pinnedUntilVisit = true;
            pinTimer.restart();
        }
    }

    Connections {
        id: requests
        target: IslandController

        function onOpenRequested() {
            if (!root.keyScreen)
                return;
            root.openSheet();
            root.pinnedUntilVisit = true;
            pinTimer.restart();
        }

        function onCloseRequested() {
            pinTimer.stop();
            root.pinnedUntilVisit = false;
            root.open = false;
        }

        function onFoldRequested() {
            root.fold();
        }

        // Super+Shift+R: the recording's choice, with the keyboard; the key again puts it away
        function onRecordRequested() {
            if (!root.keyScreen)
                return;
            pinTimer.stop();
            root.pinnedUntilVisit = false;
            if (root.open && root.view === "record" && root.recordMode === "choose") {
                root.open = false;
                return;
            }
            root.recordMode = "choose";
            root.view = "record";
            root.open = true;
            root.forceActiveFocus();
        }

        // a recording ended: its card, until the pointer has come and gone (or 6 s); over another open sheet only the line
        function onRecordSaved() {
            if (!root.keyScreen)
                return;
            if (root.open) {
                IslandController.request("recordSaved", { "text": "Recording saved", "icon": "movie" }, 60);
                return;
            }
            root.recordActed = false;
            root.recordMode = "saved";
            root.view = "record";
            root.open = true;
            root.pinnedUntilVisit = true;
            pinTimer.restart();
        }
    }

    Timer {
        id: pinTimer
        interval: 6000
        repeat: false
        onTriggered: {
            root.pinnedUntilVisit = false;
            if (!islandHover.hovered)
                root.fold();
        }
    }

    // Interactions sit under the content, so buttons inside the strip and the sheet win the click.
    MouseArea {
        id: islandMouseArea
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton

        onWheel: event => {
            if (event.angleDelta.y > 0)
                Audio.incrementVolume();
            else if (event.angleDelta.y < 0)
                Audio.decrementVolume();
        }
        onClicked: event => {
            if (event.button === Qt.MiddleButton) {
                MprisController.togglePlaying();
                return;
            }
            root.activate();
        }
    }

    function activate() {
        // A click on a peek dismisses it (a running job is told "not now" and keeps going in
        // the glyph slot). Otherwise a click opens without waiting for the dwell, or closes.
        if (root.peekShowing) {
            // A file that just arrived: the click opens it. Everything else: "not now".
            const path = IslandController.transientState === "download" ? (IslandController.payload?.path ?? "") : "";
            if (path.length > 0)
                Quickshell.execDetached(["xdg-open", path]);
            if (IslandController.transientState === "activity")
                IslandController.demoteActivity();
            // the not-answering prompt is answered with its buttons, never by a click beside them
            if (IslandController.transientState === "notAnswering")
                return;
            if (IslandController.transientState === "wallpaper") {
                IslandController.wallpaperUndo();
                return;
            }
            // Flow listening or writing: a click cancels it
            if (IslandController.transientState === "flow") {
                Dictation.cancel();
                IslandController.dismiss();
                return;
            }
            IslandController.dismiss();
            return;
        }
        // boring.notch: a tap only ever opens (ContentView.swift onTapGesture -> doOpen); an
        // open notch closes by leaving or Esc, never by a click that might have been aimed at
        // a control.
        hoverTimer.stop();
        root.openSheet();
    }

    // Files dragged over the notch: open on the shelf (boring.notch onChange(anyDropZoneTargeting)
    // -> currentView = .shelf; doOpen()). A drag that leaves without dropping closes the notch
    // 500ms later; a drop keeps it open until the pointer leaves as usual.
    property bool textDragOver: false
    // the sheet's height is the controller's: it needs to know to keep the hint's band
    onTextDragOverChanged: IslandController.textDragOver = root.textDragOver
    function isOwn(item) {
        for (let p = item; p; p = p.parent)
            if (p === root)
                return true;
        return false;
    }
    DropArea {
        anchors.fill: parent
        keys: ["text/uri-list"]

        onEntered: drag => {
            drag.accepted = drag.hasUrls;
            if (!drag.accepted)
                return;
            leaveTimer.stop();
            hoverTimer.stop();
            root.dragOver = true;
            root.textDragOver = false;
            root.droppedThisDrag = false;
            root.view = "shelf";
            if (!root.open)
                IslandController.snapshotRows(false, true);
            root.open = true;
        }
        onExited: {
            root.dragOver = false;
            root.textDragOver = false;
            dragLeaveTimer.restart();
        }
        onDropped: drop => {
            // A tile dragged off the shelf and let go on the notch itself: nothing to do, and
            // touching the list here would destroy the tile mid-drop.
            if (root.isOwn(drop.source)) {
                drop.accepted = false;
                return;
            }
            if (drop.hasUrls) {
                // a WireGuard .conf or an .ovpn is a VPN to add, not a file to park
                const vpnFiles = drop.urls.filter(u => Vpn.isVpnFile(u));
                for (const u of vpnFiles)
                    Vpn.importFile(u);
                const rest = drop.urls.filter(u => !Vpn.isVpnFile(u));
                if (rest.length > 0)
                    DropShelf.addItems(rest);
            } else {
                drop.accepted = false;
                return;
            }
            drop.accept();
            root.droppedThisDrag = true;
            root.dragOver = false;
            root.textDragOver = false;
        }
    }

    Timer {
        id: dragLeaveTimer
        interval: 500
        repeat: false
        onTriggered: {
            if (root.droppedThisDrag) {
                root.droppedThisDrag = false;
                return;
            }
            if (!islandHover.hovered)
                root.fold();
        }
    }

    // quickshell:islandCollapse (Esc). The island never takes keyboard focus, so Esc reaches it
    // through a compositor global shortcut owned by IslandController.
    Connections {
        target: IslandController

        function onCollapseExpansion() {
            if (root.view === "record" && root.open) {
                root.pinnedUntilVisit = false;
                root.open = false;
                return;
            }
            root.fold();
        }
    }

    // Stencil/shader rounded clipping from Quickshell.Widgets. color must stay transparent -
    // ClippingRectangle paints its own background under the content and defaults to opaque white.
    ClippingRectangle {
        id: contentHolder
        anchors.fill: parent
        color: "transparent"
        radius: root.radius
        topLeftRadius: 0
        topRightRadius: 0

        // Flow listening: the voice as sand behind the time (SandLayer.qml). Without the component (an older shell
        // start), the load fails and the notch keeps Flow's level bars.
        Loader {
            id: sandLayer
            anchors.fill: parent
            active: Dictation.active
            source: "SandLayer.qml"
            onStatusChanged: IslandController.sandReady = status === Loader.Ready
        }

        // The header: the time in the centre, wings for the state. Always the top 34px.
        IslandHeader {
            id: header
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: 34
            notchState: root.headerState
        }

        // An app stopped answering: which, for how long, Wait or Close it.
        Item {
            id: promptBody
            anchors.top: header.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            height: 108
            readonly property var n: IslandController.notAnswering
            readonly property int secs: IslandController.notAnsweringFor
            visible: opacity > 0
            opacity: root.promptHeight > 0 ? 1 : 0
            Behavior on opacity {
                Anim {
                    type: Anim.DefaultEffects
                }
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
                        activeFocusOnTab: true
                        scale: btnArea.pressed ? 0.96 : 1
                        Behavior on scale { Anim { type: Anim.FastEffects } }
                        Keys.onReturnPressed: IslandController.answerNotAnswering(promptBtn.modelData.which)
                        Keys.onSpacePressed: IslandController.answerNotAnswering(promptBtn.modelData.which)
                        Rectangle {
                            anchors.fill: parent
                            radius: height / 2
                            color: "transparent"
                            border.width: promptBtn.activeFocus ? 2 : 1.5
                            border.color: btnArea.containsMouse || promptBtn.activeFocus ? Tacit.inkMain : Tacit.inkSec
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

        // The sheet, under the header. boring.notch: scale 0.8 from the top + opacity, 350ms.
        Item {
            id: sheetHolder
            anchors.top: header.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            opacity: root.open ? 1 : 0
            scale: root.open ? 1 : 0.8
            transformOrigin: Item.Top
            Behavior on opacity {
                Anim {
                    type: Anim.DefaultEffects
                }
            }
            Behavior on scale {
                Anim {}
            }

            // One drag source for everything the notch hands out. The sheet is destroyed the
            // moment the notch folds, and Qt reads the source's mime data when the target asks
            // for the file: a tile whose sheet had gone took the shell down in
            // QWaylandDataSource::data_source_send. This item stays as long as the notch does.
            Item {
                id: dragProxy
                Drag.dragType: Drag.Automatic
                Drag.supportedActions: Qt.CopyAction
            }

            Loader {
                id: sheetLoader
                anchors.fill: parent
                anchors.bottomMargin: root.view === "record" ? 0 : (root.timerRunning ? 38 : 0) + IslandController.openRowsHeight
                active: root.open || sheetHolder.opacity > 0
                asynchronous: root.view !== "record"
                source: root.view === "shelf" ? "states/IslandShelf.qml" : root.view === "record" ? "states/IslandRecord.qml" : "states/IslandSheet.qml"
                onLoaded: {
                    if (root.view === "record") {
                        item.mode = Qt.binding(() => root.recordMode);
                        item.screenName = root.screenData?.name ?? "";
                        item.dragProxy = dragProxy;
                        item.close.connect(() => { root.pinnedUntilVisit = false; root.open = false; });
                        item.acted.connect(() => root.recordActed = true);
                    }
                    if (root.view === "home") {
                        item.raise.connect(() => root.fold());
                        item.textDragOver = Qt.binding(() => root.textDragOver);
                    }
                    if (root.view === "shelf") {
                        item.dragProxy = dragProxy;
                        item.dragOver = Qt.binding(() => root.dragOver);
                        item.openFile.connect(path => {
                            if (path.length > 0)
                                Quickshell.execDetached(["xdg-open", path]);
                            root.pinnedUntilVisit = false;
                            root.open = false;
                        });
                        DropShelf.prune();
                    }
                }
            }

            // Recent arrivals (Recents): type glyph, label, source app, age, optional run button.
            // Click does the obvious thing (open / back on the clipboard) and folds; middle
            // click goes back to the window it came from; right click drops the row. Every
            // row drags out (text or file), like a shelf tile.
            Column {
                id: recentRows
                visible: root.view !== "record"
                anchors.left: parent.left
                anchors.leftMargin: 20
                anchors.right: parent.right
                anchors.rightMargin: 20
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 8 + (root.timerRunning ? 38 : 0)
                spacing: 0

                Repeater {
                    model: IslandController.openRecents
                    delegate: Item {
                        id: recentRow
                        required property var modelData
                        required property int index
                        readonly property var item: modelData
                        readonly property bool draggable: item.kind !== "image" && item.kind !== "secret" && item.kind !== "downloading"
                        width: recentRows.width
                        height: 34

                        // unseen: a dot in the left margin, primary
                        Rectangle {
                            anchors.right: parent.left
                            anchors.rightMargin: 7
                            anchors.verticalCenter: parent.verticalCenter
                            width: 6
                            height: 6
                            radius: 3
                            visible: !recentRow.item.seen
                            color: Appearance.colors.colPrimary
                        }

                        Rectangle {
                            id: recentCard
                            width: parent.width
                            height: parent.height
                            radius: 8
                            color: recentArea.containsMouse || root.selected === recentRow.index ? Appearance.colors.colLayer1Hover : "transparent"

                            Drag.active: recentRow.draggable && recentArea.drag.active
                            Drag.dragType: Drag.Automatic
                            // Rows come and go while a drag is out; a dead source segfaults Qt.
                            Component.onDestruction: if (recentCard.Drag.active) recentCard.Drag.cancel()
                            Drag.mimeData: recentRow.item.path.length > 0
                                ? { "text/uri-list": "file://" + recentRow.item.path }
                                : { "text/plain": recentRow.item.text }
                            Drag.supportedActions: Qt.CopyAction

                            // type: a swatch for a colour, a glyph for everything else
                            Rectangle {
                                id: swatch
                                anchors.left: parent.left
                                anchors.leftMargin: 1
                                anchors.verticalCenter: parent.verticalCenter
                                width: 16
                                height: 16
                                radius: 5
                                visible: recentRow.item.kind === "color"
                                color: visible ? recentRow.item.text.trim() : "transparent"
                                border.width: 1
                                border.color: Appearance.colors.colOutlineVariant
                            }
                            MaterialSymbol {
                                id: recentGlyph
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                visible: recentRow.item.kind !== "color"
                                text: Recents.glyphFor(recentRow.item.kind)
                                iconSize: 18
                                color: recentRow.item.kind === "error" ? Appearance.colors.colError
                                    : recentRow.item.kind === "secret" ? Appearance.colors.colTertiary : IslandController.subtextColor
                            }
                            StyledText {
                                anchors.left: parent.left
                                anchors.leftMargin: 26
                                anchors.right: recentMeta.left
                                anchors.rightMargin: 12
                                anchors.verticalCenter: parent.verticalCenter
                                text: Recents.label(recentRow.item)
                                horizontalAlignment: Text.AlignLeft   // right-to-left text must not drift to the edge
                                elide: Text.ElideRight
                                font.family: recentRow.item.kind === "command" || recentRow.item.kind === "error"
                                    ? Appearance.font.family.monospace : Appearance.font.family.main
                                font.pixelSize: recentRow.item.kind === "command" || recentRow.item.kind === "error" ? 14 : 15
                                color: IslandController.contentColor
                            }
                            Row {
                                id: recentMeta
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 8
                                // where it came from
                                IconImage {
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: recentRow.item.app.length > 0
                                    implicitSize: 16
                                    source: recentRow.item.app.length > 0
                                        ? Quickshell.iconPath(AppSearch.guessIcon(recentRow.item.app), "image-missing") : ""
                                }
                                StyledText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: Recents.age(recentRow.item)
                                    font.family: Appearance.font.family.numbers
                                    font.pixelSize: 14
                                    color: IslandController.subtextColor
                                }
                                // a command goes to a terminal prompt
                                IslandControlButton {
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: recentRow.item.kind === "command"
                                    implicitWidth: 26
                                    implicitHeight: 26
                                    glyph: "play_arrow"
                                    iconSize: 16
                                    onActivated: {
                                        Recents.run(recentRow.item);
                                        root.pinnedUntilVisit = false;
                                        root.open = false;
                                    }
                                }
                            }
                            MouseArea {
                                id: recentArea
                                anchors.fill: parent
                                anchors.rightMargin: recentRow.item.kind === "command" ? 34 : 0
                                hoverEnabled: true
                                acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                                cursorShape: Qt.PointingHandCursor
                                drag.target: recentRow.draggable ? parent : null
                                drag.threshold: 8
                                onPressed: event => {
                                    if (event.button === Qt.LeftButton && recentRow.draggable)
                                        parent.grabToImage(() => {});
                                }
                                onReleased: {
                                    if (parent.Drag.active)
                                        parent.Drag.drop();
                                    parent.x = 0;
                                    parent.y = 0;
                                }
                                onClicked: event => {
                                    if (event.button === Qt.LeftButton) {
                                        Recents.activate(recentRow.item);
                                        root.pinnedUntilVisit = false;
                                        root.open = false;
                                    } else if (event.button === Qt.MiddleButton) {
                                        Recents.back(recentRow.item);
                                        root.pinnedUntilVisit = false;
                                        root.open = false;
                                    } else {
                                        Recents.remove(recentRow.item);
                                    }
                                }
                                drag.onActiveChanged: root.rowDragging = recentArea.drag.active
                            }
                        }
                    }
                }
            }

            // A running timer gets its own row under whichever view is open: time left, pause, stop.
            Item {
                id: timerRow
                anchors.left: parent.left
                anchors.leftMargin: 20
                anchors.right: parent.right
                anchors.rightMargin: 20
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 8
                height: 30
                visible: root.timerRunning && root.view !== "record"

                readonly property bool pomodoro: TimerService.pomodoroRunning
                readonly property int secondsLeft: pomodoro ? TimerService.pomodoroSecondsLeft : TimerService.countdownSecondsLeft

                MaterialSymbol {
                    id: timerGlyph
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    text: timerRow.pomodoro && TimerService.pomodoroBreak ? "coffee" : "timer"
                    iconSize: 18
                    color: Appearance.colors.colTertiary
                }
                StyledText {
                    anchors.left: timerGlyph.right
                    anchors.leftMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    text: `${TimerService.formatSeconds(Math.max(0, timerRow.secondsLeft))} · ${timerRow.pomodoro ? (TimerService.pomodoroBreak ? "break" : "focus") : "countdown"}`
                    font.pixelSize: 14
                    color: IslandController.contentColor
                }
                Row {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 8

                    IslandControlButton {
                        implicitWidth: 28
                        implicitHeight: 28
                        visible: timerRow.pomodoro
                        glyph: "pause"
                        iconSize: 16
                        onActivated: TimerService.togglePomodoro()
                    }
                    IslandControlButton {
                        implicitWidth: 28
                        implicitHeight: 28
                        glyph: "stop"
                        iconSize: 16
                        onActivated: timerRow.pomodoro ? TimerService.resetPomodoro() : TimerService.toggleCountdown()
                    }
                }
            }
        }
    }
}
