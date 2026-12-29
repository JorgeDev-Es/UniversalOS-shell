pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Widgets
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

/**
 * Inner content for the "center" morphed panel (Super + M / Super + Shift + R / center hover):
 * clean header (date + battery estimate), media player / drop shelf / screen recording,
 * recent arrivals, and running timer row.
 */
Item {
    id: sheet

    property ShellScreen screenData: null
    property bool active: false

    readonly property string view: TopPanelManager.centerView
    readonly property string recordMode: TopPanelManager.recordMode
    readonly property bool timerRunning: IslandController.focusRunning
    readonly property var openGeometry: IslandController.geometryFor("open")
    property bool dragOver: false
    property bool textDragOver: false
    property bool rowDragging: false
    property int selected: -1
    readonly property int rowCount: IslandController.openRecents.length
    readonly property bool draggingOut: (sheetLoader.item?.draggingOut ?? false) || sheet.rowDragging

    onTextDragOverChanged: IslandController.textDragOver = sheet.textDragOver
    onDraggingOutChanged: TopPanelManager.centerDraggingOut = sheet.draggingOut

    readonly property real headerHeight: sheet.view === "record" ? 0 : 34
    implicitWidth: sheet.view === "record"
        ? (sheet.recordMode === "saved" ? 520 : 660)
        : sheet.openGeometry.w
    implicitHeight: sheet.headerHeight + (
        sheet.view === "shelf"
            ? 150 + IslandController.openRowsHeight + (sheet.timerRunning ? 36 : 0)
            : sheet.view === "record"
                ? (sheet.recordMode === "saved" ? 94 : 82)
                : sheet.openGeometry.h
    )

    // Pre-compile heavy states at startup
    property var warmStates: []
    Component.onCompleted: {
        sheet.warmStates.push(Qt.createComponent(Qt.resolvedUrl("states/IslandSheet.qml"), Component.Asynchronous));
        sheet.warmStates.push(Qt.createComponent(Qt.resolvedUrl("states/IslandShelf.qml"), Component.Asynchronous));
        sheet.warmStates.push(Qt.createComponent(Qt.resolvedUrl("states/IslandRecord.qml"), Component.Asynchronous));
    }

    onActiveChanged: {
        if (!sheet.active) {
            sheet.selected = -1;
            sheet.dragOver = false;
            sheet.textDragOver = false;
        } else if (TopPanelManager.keyboard) {
            sheet.selected = sheet.rowCount > 0 ? 0 : -1;
        }
    }

    function handleKey(event) {
        if (sheet.view === "record") {
            if (sheetLoader.item?.keyPressed)
                sheetLoader.item.keyPressed(event);
            return;
        }
        if (event.key === Qt.Key_Down || event.key === Qt.Key_Tab) {
            if (sheet.rowCount > 0)
                sheet.selected = (sheet.selected + 1) % sheet.rowCount;
            event.accepted = true;
        } else if (event.key === Qt.Key_Up || event.key === Qt.Key_Backtab) {
            if (sheet.rowCount > 0)
                sheet.selected = (sheet.selected - 1 + sheet.rowCount) % sheet.rowCount;
            event.accepted = true;
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            if (sheet.selected >= 0 && sheet.selected < IslandController.openRecents.length) {
                Recents.activate(IslandController.openRecents[sheet.selected]);
                TopPanelManager.close();
            }
            event.accepted = true;
        }
    }

    function isOwn(item) {
        for (let p = item; p; p = p.parent)
            if (p === sheet)
                return true;
        return false;
    }

    // Drag proxy stays alive outside sheetLoader so Qt never segfaults mid-drag
    Item {
        id: dragProxy
        Drag.dragType: Drag.Automatic
        Drag.supportedActions: Qt.CopyAction
    }

    DropArea {
        anchors.fill: parent
        keys: ["text/uri-list"]
        onEntered: drag => {
            drag.accepted = drag.hasUrls;
            if (!drag.accepted)
                return;
            sheet.dragOver = true;
            TopPanelManager.centerView = "shelf";
        }
        onExited: {
            sheet.dragOver = false;
        }
        onDropped: drop => {
            if (sheet.isOwn(drop.source)) {
                drop.accepted = false;
                return;
            }
            if (drop.hasUrls) {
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
            sheet.dragOver = false;
        }
    }

    // Clean header inside the morphed center panel: date left, clock center, battery right
    Item {
        id: sheetHeader
        visible: sheet.headerHeight > 0
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        height: sheet.headerHeight

        StyledText {
            anchors.left: parent.left
            anchors.leftMargin: 20
            anchors.verticalCenter: parent.verticalCenter
            text: Qt.formatDate(new Date(), "ddd d MMM")
            font.family: Appearance.font.family.condensed
            font.pixelSize: 14
            color: IslandController.subtextColor
        }

        StripClock {
            anchors.centerIn: parent
        }

        Row {
            visible: Battery.available
            anchors.right: parent.right
            anchors.rightMargin: 20
            anchors.verticalCenter: parent.verticalCenter
            spacing: 5

            MaterialSymbol {
                anchors.verticalCenter: parent.verticalCenter
                text: Battery.isPluggedIn ? "bolt" : (Battery.percentage <= 0.2 ? "battery_alert" : "battery_full")
                iconSize: 15
                color: !Battery.isPluggedIn && Battery.percentage <= 0.2 ? Tacit.inkMain : IslandController.subtextColor
            }
            StyledText {
                anchors.verticalCenter: parent.verticalCenter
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
                font.pixelSize: 13
                color: IslandController.subtextColor
            }
        }
    }

    Item {
        anchors.top: sheetHeader.visible ? sheetHeader.bottom : parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom

        Loader {
            id: sheetLoader
            anchors.fill: parent
            anchors.bottomMargin: sheet.view === "record" ? 0 : (sheet.timerRunning ? 38 : 0) + IslandController.openRowsHeight
            active: sheet.active
            asynchronous: sheet.view !== "record"
            source: sheet.view === "shelf"
                ? "states/IslandShelf.qml"
                : sheet.view === "record"
                    ? "states/IslandRecord.qml"
                    : "states/IslandSheet.qml"

            onLoaded: {
                if (sheet.view === "record") {
                    item.mode = Qt.binding(() => sheet.recordMode);
                    item.screenName = sheet.screenData?.name ?? "";
                    item.dragProxy = dragProxy;
                    item.close.connect(() => TopPanelManager.close());
                    item.acted.connect(() => TopPanelManager.recordActed = true);
                }
                if (sheet.view === "home") {
                    item.raise.connect(() => TopPanelManager.close());
                    item.textDragOver = Qt.binding(() => sheet.textDragOver);
                }
                if (sheet.view === "shelf") {
                    item.dragProxy = dragProxy;
                    item.dragOver = Qt.binding(() => sheet.dragOver);
                    item.openFile.connect(path => {
                        if (path.length > 0)
                            Quickshell.execDetached(["xdg-open", path]);
                        TopPanelManager.close();
                    });
                    DropShelf.prune();
                }
            }
        }

        Column {
            id: recentRows
            visible: sheet.view !== "record"
            anchors.left: parent.left
            anchors.leftMargin: 20
            anchors.right: parent.right
            anchors.rightMargin: 20
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 8 + (sheet.timerRunning ? 38 : 0)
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
                        color: recentArea.containsMouse || sheet.selected === recentRow.index ? Appearance.colors.colLayer1Hover : "transparent"

                        Drag.active: recentRow.draggable && recentArea.drag.active
                        Drag.dragType: Drag.Automatic
                        Component.onDestruction: if (recentCard.Drag.active) recentCard.Drag.cancel()
                        Drag.mimeData: recentRow.item.path.length > 0
                            ? { "text/uri-list": "file://" + recentRow.item.path }
                            : { "text/plain": recentRow.item.text }
                        Drag.supportedActions: Qt.CopyAction

                        Rectangle {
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
                            horizontalAlignment: Text.AlignLeft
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
                            IslandControlButton {
                                anchors.verticalCenter: parent.verticalCenter
                                visible: recentRow.item.kind === "command"
                                implicitWidth: 26
                                implicitHeight: 26
                                glyph: "play_arrow"
                                iconSize: 16
                                onActivated: {
                                    Recents.run(recentRow.item);
                                    TopPanelManager.close();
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
                                    TopPanelManager.close();
                                } else if (event.button === Qt.MiddleButton) {
                                    Recents.back(recentRow.item);
                                    TopPanelManager.close();
                                } else {
                                    Recents.remove(recentRow.item);
                                }
                            }
                            drag.onActiveChanged: sheet.rowDragging = recentArea.drag.active
                        }
                    }
                }
            }
        }

        Item {
            id: timerRow
            anchors.left: parent.left
            anchors.leftMargin: 20
            anchors.right: parent.right
            anchors.rightMargin: 20
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 8
            height: 30
            visible: sheet.timerRunning && sheet.view !== "record"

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
