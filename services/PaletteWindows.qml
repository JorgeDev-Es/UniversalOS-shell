pragma Singleton
pragma ComponentBehavior: Bound

import qs
import qs.services
import UniversalOS.Libs.Services
import UniversalOS.Libs
import UniversalOS.Libs.Models
import qs.modules.common.models
import UniversalOS.Libs.Functions
import QtQuick
import Quickshell

/**
 * The "Windows" section of the command palette.
 *
 * The client list already exists: HyprlandData polls `hyprctl clients -j` and
 * HyprlandBackend normalises it into WM.windowList, which is what the dock, the
 * overview and NiriOverview read. Nothing new is polled or dispatched here - focus
 * and move go through WM.focusWindow() / WM.moveWindowToWorkspace(), the same
 * helpers modules/ii/overview/OverviewWidget.qml uses.
 *
 * Rows are plain-substring matched on title, class and workspace name, like
 * PaletteSystemActions: this is a short, live list, not a corpus.
 */
Singleton {
    id: root

    readonly property string sectionTitle: Translation.tr("Windows")
    // Shared with SearchWidget's Shift+Enter handler, so the two never disagree on
    // the label the way a re-translated literal could.
    readonly property string focusLabel: Translation.tr("Focus window")
    readonly property string moveHereLabel: Translation.tr("Move here")

    /**
     * WM.windowList entries are {id, address, title, appId, workspaceId, focused}
     * (services/HyprlandBackend.qml normalizeWindow, services/NiriBackend.qml).
     * Workspace names come from WM.workspaceById, which on Hyprland only holds ids
     * 1..100 - anything else (special workspaces) falls back to the raw id.
     *
     * The window you are sitting in sorts last: Enter on it focuses what is already focused,
     * so it must not be the row an untyped palette opens on.
     */
    readonly property var windows: {
        // Only while the palette is on screen. AppSearch.guessIcon below is the most
        // expensive call in the shell and this list otherwise rebuilt on every Hyprland
        // event - a browser switching tabs, a terminal changing directory - all session.
        if (!GlobalStates.overviewOpen && !GlobalStates.searchOpen)
            return [];
        const raw = WM.windowList ?? [];
        const byId = WM.workspaceById ?? ({});
        return raw.filter(win => ((win?.title ?? "").length > 0) || ((win?.appId ?? "").length > 0)).map(win => {
            const workspaceId = win.workspaceId ?? -1;
            const workspace = byId[workspaceId];
            const title = (win.title ?? "").length > 0 ? win.title : win.appId;
            return {
                address: win.address ?? win.id ?? "",
                title: title,
                appId: win.appId ?? "",
                workspaceId: workspaceId,
                workspaceName: `${workspace?.name ?? workspaceId}`,
                focused: win.focused === true,
                // AppSearch.guessIcon is the most expensive call in this shell: on a miss it
                // does five icon-theme lookups and two full fuzzy passes over every desktop
                // entry. Resolving it here means it runs when the window list changes, not
                // once per window on every keystroke.
                iconName: AppSearch.guessIcon(win.appId ?? "")
            };
        }).sort((a, b) => (a.focused - b.focused) || (a.workspaceId - b.workspaceId) || a.appId.localeCompare(b.appId) || a.title.localeCompare(b.title));
    }

    readonly property int count: root.windows.length

    function focusWindow(address) {
        if (!address || address.length === 0)
            return;
        WM.focusWindow(address);
    }

    /**
     * Shift+Enter: pull the window onto the workspace being looked at instead of
     * jumping away to it. follow=false in the backend means the move alone would
     * leave focus where it was, so focus it afterwards - it is on screen now.
     */
    function moveWindowHere(address) {
        if (!address || address.length === 0)
            return;
        const workspace = WM.activeWorkspace;
        if (!workspace || workspace.id === undefined || workspace.id === null)
            return;
        WM.moveWindowToWorkspace(address, workspace.id);
        WM.focusWindow(address);
    }

    function matches(win, needle) {
        if (needle.length === 0)
            return true;
        return win.title.toLowerCase().includes(needle) || win.appId.toLowerCase().includes(needle) || win.workspaceName.toLowerCase().includes(needle);
    }

    /**
     * Same shape as PaletteSystemActions.fuzzyQuery: returns ready-made
     * LauncherSearchResults. An empty query returns every open window, which is what
     * the untyped palette leads with.
     */
    function fuzzyQuery(search: string): var {
        const needle = (search ?? "").trim().toLowerCase();
        // Slice BEFORE building: every discarded row otherwise allocated three
        // parentless QObjects that nothing ever destroys.
        const limit = Config.options.commandPalette?.resultLimit ?? 40;
        return root.windows.filter(win => root.matches(win, needle)).slice(0, limit).map(win => {
            const address = win.address;
            return resultComp.createObject(null, {
                name: win.title,
                comment: Translation.tr("workspace %1").arg(win.workspaceName),
                type: root.sectionTitle,
                verb: Translation.tr("Focus"),
                iconName: win.iconName,
                iconType: LauncherSearchResult.IconType.System,
                genericName: win.appId,
                keywords: [win.appId, win.workspaceName],
                execute: () => {
                    root.focusWindow(address);
                },
                // Focus is the row's own verb; listing it again here showed it twice on the row
                actions: [resultComp.createObject(null, {
                        name: root.moveHereLabel,
                        iconName: "move_item",
                        iconType: LauncherSearchResult.IconType.Material,
                        execute: () => {
                            root.moveWindowHere(address);
                        }
                    })]
            });
        });
    }

    Component {
        id: resultComp
        LauncherSearchResult {}
    }
}
