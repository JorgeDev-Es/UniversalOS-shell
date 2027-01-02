pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs
import qs.services
import UniversalOS.Libs
import UniversalOS.Libs.Widgets
import qs.modules.common.widgets

/**
 * Unified coordinator for all floating panels anchored under the top bar
 * ("center" for media/shelf/record, "control" for Super+N control center,
 * and any future top-bar floating menus).
 *
 * Guarantees:
 *   - Mutual exclusion: at most one floating panel (or GlobalMenu dropdown) is open at a time.
 *   - Consistent hover UX: 300ms dwell to open, seamless glide across the gap, 140ms leave to close.
 *   - Pinning: clicking a trigger or pressing a hotkey pins the panel open until dismissed (click away, Esc, or toggle).
 *   - Hover-opened panels never take keyboard focus or GlobalFocusGrab; pinned panels do.
 */
Singleton {
    id: root

    // Currently open panel id ("" = none, "center", "control", or future ids)
    property string activePanel: ""
    property ShellScreen activeScreen: null
    property bool pinned: false
    property bool keyboard: false

    // Center-panel sub-state (home | shelf | record)
    property string centerView: "home"
    property string recordMode: "choose"
    property bool recordActed: false
    property bool centerDraggingOut: false

    // Hover tracking
    property string hoveredTrigger: ""
    property ShellScreen hoveredTriggerScreen: null
    property string hoveredPanel: ""
    // Anchor X (centre of trigger in screen coordinates) for custom-aligned panels like "media"
    property real mediaAnchorX: 0
    // Live hover state of the morphing top-bar/panel container itself (always true while pointer is inside it)
    property bool morphContainerHovered: false

    onMorphContainerHoveredChanged: {
        if (root.morphContainerHovered) {
            hoverCloseTimer.stop();
        } else if (root.isOpen && !root.pinned && root.hoveredTrigger.length === 0) {
            hoverCloseTimer.restart();
        }
    }

    readonly property bool isOpen: root.activePanel.length > 0
    readonly property bool hoverSuppressed: GlobalStates.screenLocked
        || GlobalStates.sessionOpen
        || GlobalStates.gridOver
        || GlobalMenu.isOpen
        || GlobalMenu.barFocused
        || IslandController.recording
        || IslandController.recordArming
        || WindowBand.dragAddress !== ""

    // If suppression clears while the pointer is already resting on a bar trigger (e.g. moving
    // from a hover-opened File menu back onto Workspaces), resume hover-open automatically.
    onHoverSuppressedChanged: {
        if (root.hoverSuppressed || root.hoveredTrigger.length === 0)
            return;
        if (root.activePanel === root.hoveredTrigger || !Config.options.island.hoverExpand)
            return;
        const paired = root.isPairedSwitch(root.activePanel, root.hoveredTrigger);
        if (root.activePanel.length > 0 && root.pinned && !paired)
            return;
        hoverOpenTimer.interval = root.activePanel.length > 0 ? 110 : 300;
        hoverOpenTimer.restart();
    }

    function resolveScreen(screen) {
        if (screen)
            return screen;
        const focused = Hyprland.focusedMonitor?.name ?? "";
        if (focused.length > 0) {
            const match = Quickshell.screens.find(s => s.name === focused);
            if (match)
                return match;
        }
        return Quickshell.screens[0] ?? null;
    }

    function open(panelId, screen, pin, withKeyboard) {
        if (!panelId || GlobalStates.screenLocked)
            return;
        hoverOpenTimer.stop();
        hoverCloseTimer.stop();

        const targetScreen = root.resolveScreen(screen);
        const switching = root.activePanel !== panelId;
        root.activeScreen = targetScreen;
        root.pinned = Boolean(pin);
        root.keyboard = Boolean(withKeyboard);
        // Set activePanel BEFORE closing GlobalMenu so IslandHeader's onlyLeftPair is already true
        // when GlobalMenu.barActive turns false (preventing a 1-frame hideLeftGroup flash).
        root.activePanel = panelId;
        GlobalMenu.close();
        if (switching)
            root.hoveredPanel = root.morphContainerHovered ? panelId : "";

        if (GlobalStates.overviewOpen) {
            GlobalStates.workspacesHoverOpened = false;
            GlobalStates.overviewOpen = false;
        }

        if (panelId === "control") {
            if (!GlobalStates.sidebarRightOpen)
                GlobalStates.sidebarRightOpen = true;
        } else if (GlobalStates.sidebarRightOpen) {
            GlobalStates.sidebarRightOpen = false;
        }

        if (panelId === "notifications") {
            if (!GlobalStates.notificationCenterOpen)
                GlobalStates.notificationCenterOpen = true;
        } else if (GlobalStates.notificationCenterOpen) {
            GlobalStates.notificationCenterOpen = false;
        }

        if (panelId === "center" && switching && root.centerView !== "record") {
            root.centerView = "home";
            IslandController.snapshotRows(true, false);
        }
    }

    function openCenter(view, screen, pin, withKeyboard) {
        if (view === "shelf") {
            root.open("shelf", screen, pin, withKeyboard);
            return;
        }
        root.centerView = view || "home";
        if (root.centerView !== "record")
            IslandController.snapshotRows(true, false);
        root.open("center", screen, pin, withKeyboard);
    }

    function toggle(panelId, screen, withKeyboard) {
        if (root.activePanel === panelId && root.pinned) {
            root.close();
            return;
        }
        root.open(panelId, screen, true, withKeyboard);
    }

    function close() {
        hoverOpenTimer.stop();
        hoverCloseTimer.stop();
        if (root.activePanel === "center" && root.centerView === "record" && root.recordMode === "saved" && !root.recordActed) {
            const dir = Persistent.states.record.file.replace(/\/[^\/]*$/, "").replace(/^.*\//, "");
            IslandController.request("recordSaved", { "text": `Recording saved · in ${dir}`, "icon": "movie" }, 60);
        }
        root.activePanel = "";
        root.pinned = false;
        root.keyboard = false;
        root.hoveredPanel = "";
        root.centerDraggingOut = false;
        root.centerView = "home";
        IslandController.keyboard = false;
        if (GlobalStates.sidebarRightOpen)
            GlobalStates.sidebarRightOpen = false;
        if (GlobalStates.notificationCenterOpen)
            GlobalStates.notificationCenterOpen = false;
    }

    function foldIfHover() {
        if (root.pinned || root.centerDraggingOut)
            return;
        if (root.activePanel === "center" && root.centerView === "record" && root.recordMode === "choose")
            return;
        if (root.morphContainerHovered || root.hoveredTrigger === root.activePanel || root.hoveredPanel === root.activePanel)
            return;
        // If pointer already moved onto another bar trigger, let hoverOpenTimer switch cleanly
        if (root.hoveredTrigger.length > 0 && hoverOpenTimer.running)
            return;
        root.close();
    }

    function syncHoveredPanel(panelId, hovered) {
        if (hovered && panelId.length > 0) {
            root.hoveredPanel = panelId;
            hoverCloseTimer.stop();
        } else if (!hovered) {
            root.hoveredPanel = "";
        }
    }

    function clearTriggerIfHidden(panelIds) {
        if (panelIds.includes(root.hoveredTrigger)) {
            root.hoveredTrigger = "";
            hoverOpenTimer.stop();
        }
    }

    function isPairedSwitch(fromPanel, toPanel) {
        if ((fromPanel === "control" && toPanel === "notifications") || (fromPanel === "notifications" && toPanel === "control"))
            return true;
        const centerGroup = ["shelf", "center", "media"];
        if (centerGroup.includes(fromPanel) && centerGroup.includes(toPanel) && fromPanel !== toPanel)
            return true;
        return false;
    }

    function setTriggerHovered(panelId, hovered, screen) {
        if (hovered) {
            root.hoveredTrigger = panelId;
            root.hoveredTriggerScreen = screen;
            hoverCloseTimer.stop();
            if (root.activePanel === panelId) {
                hoverOpenTimer.stop();
                return;
            }
            if (!Config.options.island.hoverExpand)
                return;
            const allowOverMenu = (panelId === "workspaces") && GlobalMenu.barActive && (!GlobalMenu.isOpen || GlobalMenu.hoverOpened);
            if (root.hoverSuppressed && !allowOverMenu)
                return;
            const paired = root.isPairedSwitch(root.activePanel, panelId);
            if (root.activePanel.length > 0 && root.pinned && !paired)
                return;
            hoverOpenTimer.interval = (root.activePanel.length > 0 || allowOverMenu) ? 110 : 300;
            hoverOpenTimer.restart();
        } else {
            if (root.hoveredTrigger === panelId) {
                root.hoveredTrigger = "";
                hoverOpenTimer.stop();
            }
            if (root.activePanel === panelId && !root.pinned && !root.morphContainerHovered && root.hoveredPanel !== panelId && root.hoveredTrigger.length === 0)
                hoverCloseTimer.restart();
        }
    }

    function setPanelHovered(panelId, hovered) {
        if (hovered) {
            root.hoveredPanel = panelId;
            hoverCloseTimer.stop();
        } else {
            if (root.hoveredPanel === panelId)
                root.hoveredPanel = "";
            if (root.activePanel === panelId && !root.pinned && root.hoveredTrigger !== panelId)
                hoverCloseTimer.restart();
        }
    }

    onCenterDraggingOutChanged: {
        const panel = root.activePanel;
        if (!root.centerDraggingOut && (panel === "center" || panel === "shelf") && !root.pinned && root.hoveredPanel !== panel && root.hoveredTrigger !== panel)
            hoverCloseTimer.restart();
    }

    Timer {
        id: hoverOpenTimer
        interval: 300
        repeat: false
        onTriggered: {
            if (root.hoveredTrigger.length === 0)
                return;
            const allowOverMenu = (root.hoveredTrigger === "workspaces") && GlobalMenu.barActive && (!GlobalMenu.isOpen || GlobalMenu.hoverOpened);
            if (root.hoverSuppressed && !allowOverMenu)
                return;
            const keepPinned = root.pinned && root.isPairedSwitch(root.activePanel, root.hoveredTrigger);
            if (root.hoveredTrigger === "center")
                root.openCenter("", root.hoveredTriggerScreen, keepPinned, false);
            else
                root.open(root.hoveredTrigger, root.hoveredTriggerScreen, keepPinned, false);
        }
    }

    Timer {
        id: hoverCloseTimer
        interval: 140
        repeat: false
        onTriggered: root.foldIfHover()
    }

    // Mutual exclusion with GlobalMenu & screen lock
    Connections {
        target: GlobalMenu
        function onIsOpenChanged() {
            if (GlobalMenu.isOpen && root.isOpen)
                root.close();
        }
        function onBarFocusedChanged() {
            if (GlobalMenu.barFocused && root.isOpen)
                root.close();
        }
    }

    Connections {
        target: GlobalStates
        function onScreenLockedChanged() {
            if (GlobalStates.screenLocked)
                root.close();
        }
        function onSidebarRightOpenChanged() {
            if (!IslandController.enabled)
                return;
            if (GlobalStates.sidebarRightOpen) {
                if (root.activePanel !== "control")
                    root.open("control", null, true, false);
            } else if (root.activePanel === "control") {
                root.close();
            }
        }
        function onNotificationCenterOpenChanged() {
            if (!IslandController.enabled)
                return;
            if (GlobalStates.notificationCenterOpen) {
                if (root.activePanel !== "notifications")
                    root.open("notifications", null, true, false);
            } else if (root.activePanel === "notifications") {
                root.close();
            }
        }
        function onDropShelfOpenChanged() {
            if (!GlobalStates.dropShelfOpen)
                return;
            GlobalStates.dropShelfOpen = false;
            root.open("shelf", null, true, false);
        }
    }

    // IslandController commands (Super + M, Super + Shift + R, Escape, IPC)
    Connections {
        target: IslandController
        function onOpenRequested() {
            const screen = Quickshell.screens.find(s => s.name === IslandController.keyboardScreen) ?? null;
            root.openCenter("", screen, true, IslandController.keyboard);
        }
        function onCloseRequested() {
            if (root.activePanel === "center")
                root.close();
        }
        function onFoldRequested() {
            root.foldIfHover();
        }
        function onCollapseExpansion() {
            if (root.isOpen)
                root.close();
        }
        function onRecordRequested() {
            const screen = Quickshell.screens.find(s => s.name === IslandController.keyboardScreen) ?? null;
            if (root.activePanel === "center" && root.centerView === "record" && root.recordMode === "choose") {
                root.close();
                return;
            }
            root.recordMode = "choose";
            root.openCenter("record", screen, true, true);
        }
        function onRecordSaved() {
            if (root.isOpen) {
                IslandController.request("recordSaved", { "text": "Recording saved", "icon": "movie" }, 60);
                return;
            }
            root.recordActed = false;
            root.recordMode = "saved";
            root.openCenter("record", null, true, false);
        }
    }

    CompositorGlobalShortcut {
        name: "topPanelShelfToggle"
        description: "Toggle the DropShelf floating panel"
        onPressed: root.toggle("shelf", null, false)
    }
    CompositorGlobalShortcut {
        name: "topPanelCenterToggle"
        description: "Toggle the top notch center panel"
        onPressed: root.toggle("center", null, false)
    }
    CompositorGlobalShortcut {
        name: "topPanelMediaToggle"
        description: "Toggle the MediaIsland playback panel"
        onPressed: root.toggle("media", null, false)
    }
    CompositorGlobalShortcut {
        name: "topPanelControlToggle"
        description: "Toggle the floating control / settings panel"
        onPressed: root.toggle("control", null, false)
    }
    CompositorGlobalShortcut {
        name: "topPanelNotificationsToggle"
        description: "Toggle the notifications panel"
        onPressed: root.toggle("notifications", null, false)
    }

    IpcHandler {
        target: "topPanel"
        function toggle(panelId: string): void {
            root.toggle(panelId, null, false);
        }
        function close(): void {
            root.close();
        }
    }
}
