pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs
import qs.services
import qs.modules.common

/**
 * Unified morphing top bar per screen + left Global Menu dropdown.
 * The single Liquid Glass top bar (IslandContent) smoothly morphs in place into
 * any TopPanelManager panel ("center" for Super+M, "control" for Super+N, and
 * future floating panels) at its target alignment, then morphs smoothly back.
 */
Scope {
    id: island

    Variants {
        model: {
            const screens = Quickshell.screens;
            const list = Config.options.island.screenList;
            if (!list || list.length === 0)
                return screens;
            return screens.filter(screen => list.includes(screen.name));
        }

        LazyLoader {
            id: islandLoader
            active: !GlobalStates.screenLocked
            required property ShellScreen modelData

            component: PanelWindow {
                id: islandRoot
                screen: islandLoader.modelData

                WlrLayershell.namespace: "quickshell:island"
                WlrLayershell.keyboardFocus: (islandContent.open && TopPanelManager.pinned)
                    ? WlrKeyboardFocus.OnDemand
                    : WlrKeyboardFocus.None

                readonly property var thisMonitorData: HyprlandData.monitors.find(m => m.name === islandRoot.screen?.name)
                readonly property var fullscreenWindow: HyprlandData.trueFullscreenWindow(thisMonitorData?.activeWorkspace?.id)
                readonly property bool overFullscreen: fullscreenWindow !== null && Config.options.island.showInFullscreenWhilePlaying
                    && IslandController.mediaPresent && MprisController.isPlaying
                    && !playsIn(fullscreenWindow, MprisController.activePlayer)
                WlrLayershell.layer: overFullscreen ? WlrLayer.Overlay : WlrLayer.Top

                function playsIn(win, player) {
                    if (!win || !player)
                        return false;
                    const app = String(win.class || win.initialClass || "").toLowerCase();
                    const entry = String(player.desktopEntry || "").toLowerCase();
                    const name = String(player.identity || "").toLowerCase();
                    if (app && (entry === app || entry.endsWith("." + app) || (name && name.includes(app))))
                        return true;
                    return win.pid > 0 && new RegExp(`\\D${win.pid}$`).test(String(player.dbusName || ""));
                }

                color: "transparent"
                exclusionMode: ExclusionMode.Normal
                exclusiveZone: Config.options.island.reservedHeight + IslandController.effectiveTopMargin

                anchors {
                    top: true
                    left: true
                    right: true
                }
                // Tall enough to host any morphed panel (Control Center, Shelf, future panels);
                // mask keeps everything outside the active morph box 100% click-through.
                implicitHeight: Math.max(540, (islandRoot.screen?.height ?? 1080) - 16)
                mask: Region {
                    item: islandContent
                }

                // Persistent at rest; also dismissable while a panel is pinned (click/hotkey)
                // so clicking anywhere outside immediately morphs back into the top bar.
                readonly property bool shouldGrabDismiss: islandContent.open && TopPanelManager.pinned
                onShouldGrabDismissChanged: {
                    if (shouldGrabDismiss)
                        GlobalFocusGrab.addDismissable(islandRoot);
                    else
                        GlobalFocusGrab.removeDismissable(islandRoot);
                }

                Component.onCompleted: {
                    GlobalFocusGrab.addPersistent(islandRoot);
                }
                Component.onDestruction: {
                    GlobalFocusGrab.removeDismissable(islandRoot);
                    GlobalFocusGrab.removePersistent(islandRoot);
                }

                Connections {
                    target: GlobalFocusGrab
                    function onDismissed() {
                        if (islandContent.open && TopPanelManager.pinned)
                            TopPanelManager.close();
                    }
                }

                IslandContent {
                    id: islandContent
                    screenData: islandRoot.screen
                    windowVisible: islandRoot.visible
                    monitorData: islandRoot.thisMonitorData
                    anchors.top: parent.top
                    anchors.topMargin: IslandController.effectiveTopMargin
                }
            }
        }
    }

    AppMenuDropdown {}
}
