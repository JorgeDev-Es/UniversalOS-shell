pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs
import qs.services
import UniversalOS.Libs.Services
import UniversalOS.Libs

/**
 * Global application menu service (macOS / KDE Plasma style).
 *
 * 1. Runs scripts/appmenu/registrar.py to own com.canonical.AppMenu.Registrar on the session D-Bus
 *    and read real com.canonical.dbusmenu / org.gtk.Menus trees whenever the focused app exports them.
 * 2. When a Wayland app does not export a D-Bus menu (e.g. Chrome, native-Wayland Electron/Qt,
 *    terminals, or the empty desktop), provides a functional macOS-style menu bar (App, File, Edit,
 *    View, Window) backed by Hyprland dispatchers and wtype shortcuts.
 */
Singleton {
    id: root

    readonly property bool enabled: (Config.options?.island?.globalMenu ?? true) && (Config.options?.island?.enable ?? true)

    // Currently focused Hyprland window
    readonly property string focusedAddress: HyprlandData.activeWorkspace?.lastwindow ?? ""
    readonly property var focusedWindow: root.focusedAddress.length > 0
        ? (HyprlandData.windowByAddress[root.focusedAddress] ?? null)
        : null
    readonly property int focusedPid: root.focusedWindow?.pid ?? 0
    readonly property string focusedClass: String(root.focusedWindow?.class || root.focusedWindow?.initialClass || "")

    // Lookup matching entry key in customConfig.apps
    readonly property string customAppKey: {
        if (!root.customConfig || !root.customConfig.apps)
            return "";
        const cls = root.focusedClass.trim().toLowerCase();
        if (cls.length === 0)
            return "";
        const apps = root.customConfig.apps;
        for (const key in apps) {
            const k = key.toLowerCase();
            if (cls === k || cls.includes(k))
                return key;
        }
        return "";
    }

    // Lookup matching entry in customConfig.apps (supports object { name, icon, keybindings, menus } or plain menu array)
    readonly property var customAppEntry: {
        if (root.customAppKey.length === 0 || !root.customConfig?.apps)
            return null;
        return root.customConfig.apps[root.customAppKey] ?? null;
    }

    readonly property var customDesktopEntry: {
        if (!root.customConfig || root.focusedWindow !== null)
            return null;
        return root.customConfig.desktop ?? null;
    }

    readonly property string appName: {
        const entryCfg = root.focusedWindow !== null ? root.customAppEntry : root.customDesktopEntry;
        if (entryCfg && !Array.isArray(entryCfg) && typeof entryCfg.name === "string" && entryCfg.name.trim().length > 0)
            return entryCfg.name.trim();
        const cls = root.focusedClass.trim();
        if (cls.length === 0)
            return "Tacit";
        const entry = DesktopEntries.heuristicLookup(cls);
        if (entry?.name && entry.name.length > 0)
            return entry.name;
        const tail = cls.includes(".") ? cls.split(".").pop() : cls;
        if (!tail)
            return "Tacit";
        return tail.charAt(0).toUpperCase() + tail.slice(1);
    }

    readonly property string rawConfiguredIcon: {
        const entryCfg = root.focusedWindow !== null ? root.customAppEntry : root.customDesktopEntry;
        if (entryCfg && !Array.isArray(entryCfg) && typeof entryCfg.icon === "string")
            return entryCfg.icon.trim();
        return "";
    }

    // Material symbol name when configured as "symbol:<name>" (e.g. "symbol:terminal")
    readonly property string appIconSymbol: {
        if (root.rawConfiguredIcon.startsWith("symbol:"))
            return root.rawConfiguredIcon.slice(7).trim();
        return "";
    }

    // Resolved image URL for IconImage (custom path, custom icon theme name, or auto-detected app icon)
    readonly property string appIconSource: {
        if (root.appIconSymbol.length > 0)
            return "";
        const custom = root.rawConfiguredIcon;
        if (custom.length > 0) {
            if (custom.startsWith("file://"))
                return custom;
            if (custom.startsWith("/"))
                return `file://${custom}`;
            return Quickshell.iconPath(custom, "");
        }
        const cls = root.focusedClass.trim();
        if (cls.length === 0)
            return "";
        const entry = DesktopEntries.heuristicLookup(cls);
        if (entry?.icon && entry.icon.length > 0) {
            const p = Quickshell.iconPath(entry.icon, "");
            if (p.length > 0)
                return p;
        }
        const guessed = AppSearch.guessIcon(cls);
        if (guessed && guessed.length > 0)
            return Quickshell.iconPath(guessed, "");
        return "";
    }

    // Real D-Bus menu state
    property bool ready: false
    property string protocol: "none"
    property var realTopItems: []
    readonly property bool usingFallback: root.realTopItems.length === 0

    // Effective top-level menus shown next to the bold App Name
    property var customConfig: null
    readonly property var topItems: {
        if (!root.enabled)
            return [];
        if (root.realTopItems.length > 0)
            return root.realTopItems;
        // User-configured per-app or default menus (~/.config/illogical-impulse/global-menu.json)
        if (root.customConfig) {
            if (root.customAppEntry) {
                const list = Array.isArray(root.customAppEntry) ? root.customAppEntry : root.customAppEntry.menus;
                if (Array.isArray(list) && list.length > 0)
                    return root.normalizeConfigMenus(list);
            }
            if (root.focusedWindow !== null && Array.isArray(root.customConfig.default) && root.customConfig.default.length > 0)
                return root.normalizeConfigMenus(root.customConfig.default);
            if (root.customDesktopEntry) {
                const dlist = Array.isArray(root.customDesktopEntry) ? root.customDesktopEntry : root.customDesktopEntry.menus;
                if (Array.isArray(dlist) && dlist.length > 0)
                    return root.normalizeConfigMenus(dlist);
            }
        }
        return root.focusedWindow !== null ? root.windowFallbackMenus : root.desktopFallbackMenus;
    }
    readonly property var allTopItems: [root.appMenuItem].concat(root.topItems)
    readonly property bool hasMenu: root.enabled && root.topItems.length > 0

    function normalizeConfigMenus(list) {
        if (!Array.isArray(list))
            return [];
        const overrides = root.keybindingOverrides[root.customAppKey] ?? null;
        let nextId = -1000;
        return list.map(menu => ({
            id: nextId--,
            label: String(menu.label ?? "Menu"),
            enabled: true,
            separator: false,
            hasSubmenu: true,
            isBuiltin: true,
            children: (Array.isArray(menu.items) ? menu.items : []).map(it => {
                if (it.separator)
                    return { id: nextId--, label: "", enabled: false, separator: true, hasSubmenu: false };
                const ov = (overrides && typeof it.command === "string" && it.command.length > 0)
                    ? (overrides[it.command] ?? null)
                    : null;
                const base = {
                    id: nextId--,
                    label: String(it.label ?? ""),
                    enabled: it.enabled !== false,
                    separator: false,
                    hasSubmenu: false,
                    shortcut: ov?.shortcut ? String(ov.shortcut) : String(it.shortcut ?? ""),
                    command: typeof it.command === "string" ? it.command : ""
                };
                if (ov && Array.isArray(ov.wtype) && ov.wtype.length > 0) {
                    base.builtin = "wtype";
                    base.args = ov.wtype;
                } else if (Array.isArray(it.wtype) && it.wtype.length > 0) {
                    base.builtin = "wtype";
                    base.args = it.wtype;
                } else if (typeof it.hypr === "string" && it.hypr.length > 0) {
                    base.builtin = "hypr";
                    base.cmd = it.hypr;
                } else if (typeof it.exec === "string" && it.exec.length > 0) {
                    base.builtin = "exec";
                    base.cmd = it.exec;
                } else if (typeof it.fn === "string" && it.fn.length > 0) {
                    base.builtin = "fn";
                    base.fn = it.fn;
                }
                return base;
            })
        }));
    }

    // Clickable bold App Name menu (first item on the left, like macOS)
    readonly property var appMenuItem: ({
        id: -100,
        label: root.appName,
        enabled: true,
        separator: false,
        hasSubmenu: true,
        isBuiltin: true,
        children: root.focusedWindow !== null
            ? [
                { id: -101, label: "Float / Tile", enabled: true, separator: false, hasSubmenu: false, shortcut: "", builtin: "hypr", cmd: 'hl.dsp.window.float({ action = "toggle" })' },
                { id: -102, label: "Maximize", enabled: true, separator: false, hasSubmenu: false, shortcut: "", builtin: "hypr", cmd: 'hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle" })' },
                { id: -103, label: "Fullscreen", enabled: true, separator: false, hasSubmenu: false, shortcut: "", builtin: "hypr", cmd: 'hl.dsp.window.fullscreen({ mode = "fullscreen", action = "toggle" })' },
                { id: -104, label: "", enabled: false, separator: true, hasSubmenu: false },
                { id: -105, label: `Quit ${root.appName}`, enabled: true, separator: false, hasSubmenu: false, shortcut: "Super+Q", builtin: "fn", fn: "closeWindow" },
                { id: -106, label: "", enabled: false, separator: true, hasSubmenu: false },
                { id: -107, label: "Customize Menus…", enabled: true, separator: false, hasSubmenu: false, shortcut: "", builtin: "fn", fn: "editConfig" }
            ]
            : [
                { id: -111, label: "Settings…", enabled: true, separator: false, hasSubmenu: false, shortcut: "", builtin: "fn", fn: "settings" },
                { id: -112, label: "Wallpapers…", enabled: true, separator: false, hasSubmenu: false, shortcut: "", builtin: "hypr", cmd: 'hl.dsp.global("quickshell:wallpaperSelectorToggle")' },
                { id: -113, label: "", enabled: false, separator: true, hasSubmenu: false },
                { id: -115, label: "Customize Menus…", enabled: true, separator: false, hasSubmenu: false, shortcut: "", builtin: "fn", fn: "editConfig" },
                { id: -114, label: "Lock Screen", enabled: true, separator: false, hasSubmenu: false, shortcut: "", builtin: "fn", fn: "lock" }
            ]
    })

    readonly property var windowFallbackMenus: [
        {
            id: -200,
            label: "File",
            enabled: true,
            separator: false,
            hasSubmenu: true,
            isBuiltin: true,
            children: [
                { id: -201, label: "New Window", enabled: true, separator: false, hasSubmenu: false, shortcut: "Ctrl+N", builtin: "wtype", args: ["-M", "ctrl", "-k", "n", "-m", "ctrl"] },
                { id: -202, label: "New Tab", enabled: true, separator: false, hasSubmenu: false, shortcut: "Ctrl+T", builtin: "wtype", args: ["-M", "ctrl", "-k", "t", "-m", "ctrl"] },
                { id: -203, label: "Open…", enabled: true, separator: false, hasSubmenu: false, shortcut: "Ctrl+O", builtin: "wtype", args: ["-M", "ctrl", "-k", "o", "-m", "ctrl"] },
                { id: -204, label: "Save", enabled: true, separator: false, hasSubmenu: false, shortcut: "Ctrl+S", builtin: "wtype", args: ["-M", "ctrl", "-k", "s", "-m", "ctrl"] },
                { id: -205, label: "", enabled: false, separator: true, hasSubmenu: false },
                { id: -206, label: "Close Tab", enabled: true, separator: false, hasSubmenu: false, shortcut: "Ctrl+W", builtin: "wtype", args: ["-M", "ctrl", "-k", "w", "-m", "ctrl"] },
                { id: -207, label: "Close Window", enabled: true, separator: false, hasSubmenu: false, shortcut: "Super+Q", builtin: "fn", fn: "closeWindow" }
            ]
        },
        {
            id: -300,
            label: "Edit",
            enabled: true,
            separator: false,
            hasSubmenu: true,
            isBuiltin: true,
            children: [
                { id: -301, label: "Undo", enabled: true, separator: false, hasSubmenu: false, shortcut: "Ctrl+Z", builtin: "wtype", args: ["-M", "ctrl", "-k", "z", "-m", "ctrl"] },
                { id: -302, label: "Redo", enabled: true, separator: false, hasSubmenu: false, shortcut: "Ctrl+Shift+Z", builtin: "wtype", args: ["-M", "ctrl", "-M", "shift", "-k", "z", "-m", "shift", "-m", "ctrl"] },
                { id: -303, label: "", enabled: false, separator: true, hasSubmenu: false },
                { id: -304, label: "Cut", enabled: true, separator: false, hasSubmenu: false, shortcut: "Ctrl+X", builtin: "wtype", args: ["-M", "ctrl", "-k", "x", "-m", "ctrl"] },
                { id: -305, label: "Copy", enabled: true, separator: false, hasSubmenu: false, shortcut: "Ctrl+C", builtin: "wtype", args: ["-M", "ctrl", "-k", "c", "-m", "ctrl"] },
                { id: -306, label: "Paste", enabled: true, separator: false, hasSubmenu: false, shortcut: "Ctrl+V", builtin: "wtype", args: ["-M", "ctrl", "-k", "v", "-m", "ctrl"] },
                { id: -307, label: "Select All", enabled: true, separator: false, hasSubmenu: false, shortcut: "Ctrl+A", builtin: "wtype", args: ["-M", "ctrl", "-k", "a", "-m", "ctrl"] },
                { id: -308, label: "", enabled: false, separator: true, hasSubmenu: false },
                { id: -309, label: "Find…", enabled: true, separator: false, hasSubmenu: false, shortcut: "Ctrl+F", builtin: "wtype", args: ["-M", "ctrl", "-k", "f", "-m", "ctrl"] }
            ]
        },
        {
            id: -400,
            label: "View",
            enabled: true,
            separator: false,
            hasSubmenu: true,
            isBuiltin: true,
            children: [
                { id: -401, label: "Zoom In", enabled: true, separator: false, hasSubmenu: false, shortcut: "Ctrl++", builtin: "wtype", args: ["-M", "ctrl", "-k", "equal", "-m", "ctrl"] },
                { id: -402, label: "Zoom Out", enabled: true, separator: false, hasSubmenu: false, shortcut: "Ctrl+-", builtin: "wtype", args: ["-M", "ctrl", "-k", "minus", "-m", "ctrl"] },
                { id: -403, label: "Actual Size", enabled: true, separator: false, hasSubmenu: false, shortcut: "Ctrl+0", builtin: "wtype", args: ["-M", "ctrl", "-k", "0", "-m", "ctrl"] },
                { id: -404, label: "", enabled: false, separator: true, hasSubmenu: false },
                { id: -405, label: "Toggle Maximize", enabled: true, separator: false, hasSubmenu: false, shortcut: "Super+D", builtin: "hypr", cmd: 'hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle" })' },
                { id: -406, label: "Toggle Fullscreen", enabled: true, separator: false, hasSubmenu: false, shortcut: "Super+F", builtin: "hypr", cmd: 'hl.dsp.window.fullscreen({ mode = "fullscreen", action = "toggle" })' }
            ]
        },
        {
            id: -500,
            label: "Window",
            enabled: true,
            separator: false,
            hasSubmenu: true,
            isBuiltin: true,
            children: [
                { id: -501, label: "Float / Tile", enabled: true, separator: false, hasSubmenu: false, shortcut: "Super+Alt+Space", builtin: "hypr", cmd: 'hl.dsp.window.float({ action = "toggle" })' },
                { id: -502, label: "Pin to All Workspaces", enabled: true, separator: false, hasSubmenu: false, shortcut: "Super+P", builtin: "hypr", cmd: 'hl.dsp.window.pin()' },
                { id: -503, label: "", enabled: false, separator: true, hasSubmenu: false },
                { id: -504, label: "Move to Previous Workspace", enabled: true, separator: false, hasSubmenu: false, shortcut: "", builtin: "hypr", cmd: 'hl.dsp.window.move({ workspace = "r-1" })' },
                { id: -505, label: "Move to Next Workspace", enabled: true, separator: false, hasSubmenu: false, shortcut: "", builtin: "hypr", cmd: 'hl.dsp.window.move({ workspace = "r+1" })' },
                { id: -506, label: "", enabled: false, separator: true, hasSubmenu: false },
                { id: -507, label: "Close Window", enabled: true, separator: false, hasSubmenu: false, shortcut: "Super+Q", builtin: "fn", fn: "closeWindow" }
            ]
        }
    ]

    function collectKeybindSections(node, out) {
        if (!node)
            return;
        const name = String(node.name ?? "").trim();
        const kbs = Array.isArray(node.keybinds) ? node.keybinds : [];
        if (name.length > 0 && kbs.length > 0)
            out.push({ name: name, keybinds: kbs });
        const children = Array.isArray(node.children) ? node.children : [];
        for (const child of children)
            root.collectKeybindSections(child, out);
    }

    function formatKeybindShortcut(kb) {
        const mods = Array.isArray(kb?.mods) ? kb.mods : [];
        const modNames = mods.map(m => {
            const u = String(m).toUpperCase();
            if (u === "SUPER" || u === "META" || u === "MOD4") return "Super";
            if (u === "CTRL" || u === "CONTROL") return "Ctrl";
            if (u === "ALT" || u === "MOD1") return "Alt";
            if (u === "SHIFT") return "Shift";
            return String(m);
        });
        const keyRaw = String(kb?.key ?? "");
        const keyDisp = keyRaw.replace(/^XF86/, "").replace(/_/g, " ");
        return modNames.concat(keyDisp.length > 0 ? [keyDisp] : []).join("+");
    }

    readonly property var desktopFallbackMenus: {
        const rawRoot = HyprlandKeybinds.keybinds;
        const sections = [];
        root.collectKeybindSections(rawRoot, sections);
        const skip = new Set(["Window", "Virtual machines"]);
        let nextId = -6000;
        const built = [];
        for (const sec of sections) {
            if (skip.has(sec.name))
                continue;
            const seen = new Set();
            const items = [];
            for (const kb of sec.keybinds) {
                const rawComment = String(kb?.comment ?? "").trim();
                const dispatcher = String(kb?.dispatcher ?? "").trim();
                const keyStr = String(kb?.key ?? "").trim();
                if (!rawComment || !dispatcher || keyStr.startsWith("mouse:") || keyStr.startsWith("SUPER_"))
                    continue;
                // Skip redundant hardware XF86 duplicates when a cleaner label already exists
                const prefix = sec.name + ":";
                const label = rawComment.startsWith(prefix) ? rawComment.slice(prefix.length).trim() : rawComment;
                const dedupKey = label.toLowerCase();
                if (seen.has(dedupKey))
                    continue;
                seen.add(dedupKey);
                const params = String(kb?.params ?? "").trim();
                const cmd = params.length > 0 ? `${dispatcher}(${params})` : `${dispatcher}()`;
                items.push({
                    id: nextId--,
                    label: label,
                    enabled: true,
                    separator: false,
                    hasSubmenu: false,
                    shortcut: root.formatKeybindShortcut(kb),
                    builtin: "hypr",
                    cmd: cmd
                });
            }
            if (items.length > 0) {
                built.push({
                    id: nextId--,
                    label: sec.name,
                    enabled: true,
                    separator: false,
                    hasSubmenu: true,
                    isBuiltin: true,
                    children: items
                });
            }
        }
        if (built.length > 0)
            return built;
        return [
            {
                id: -600,
                label: "File",
                enabled: true,
                separator: false,
                hasSubmenu: true,
                isBuiltin: true,
                children: [
                    { id: -601, label: "Settings…", enabled: true, separator: false, hasSubmenu: false, shortcut: "", builtin: "fn", fn: "settings" },
                    { id: -602, label: "Wallpapers…", enabled: true, separator: false, hasSubmenu: false, shortcut: "", builtin: "hypr", cmd: 'hl.dsp.global("quickshell:wallpaperSelectorToggle")' }
                ]
            },
            {
                id: -700,
                label: "View",
                enabled: true,
                separator: false,
                hasSubmenu: true,
                isBuiltin: true,
                children: [
                    { id: -701, label: "Previous Workspace", enabled: true, separator: false, hasSubmenu: false, shortcut: "", builtin: "hypr", cmd: 'hl.dsp.focus({ workspace = "r-1" })' },
                    { id: -702, label: "Next Workspace", enabled: true, separator: false, hasSubmenu: false, shortcut: "", builtin: "hypr", cmd: 'hl.dsp.focus({ workspace = "r+1" })' }
                ]
            }
        ];
    }

    // Active dropdown & keyboard bar-focus state (VS Code Alt-style)
    property int openMenuId: -1
    readonly property bool isOpen: root.openMenuId !== -1
    property bool barFocused: false
    property int highlightedTopIndex: -1
    property real openMenuX: 0
    property real openMenuWidth: 58
    property ShellScreen openScreen: null
    property var openMenuItems: []
    property var submenuCache: ({})
    property var topButtonPositions: ({})

    // Allow hover-to-open ONLY when moving the pointer to the top bar cannot accidentally
    // switch focus to another window (empty desktop, maximized/fullscreen window, or single window in workspace).
    readonly property bool canHoverOpen: {
        if (!root.enabled)
            return false;
        const win = root.focusedWindow;
        if (!win)
            return true;
        if (Number(win.fullscreen ?? 0) > 0)
            return true;
        const wsId = win.workspace?.id ?? HyprlandData.activeWorkspace?.id ?? -1;
        if (wsId < 0)
            return false;
        const visibleCount = HyprlandData.windowList.filter(w =>
            w && w.workspace?.id === wsId && w.mapped !== false && !w.hidden
        ).length;
        return visibleCount <= 1;
    }

    // True while the pointer is over the global menu strip in the notch header,
    // preventing the Dynamic Island hover-expand from firing over menu items.
    property bool barHovered: false
    // Short grace flag so the shrunk top bar does not bounce while moving between items
    property bool barEngaged: false
    readonly property bool barActive: root.isOpen || root.barFocused || root.barHovered || root.barEngaged
    // Measured width of the action bar row so IslandContent can shrink the top bar horizontally to it.
    property real actionBarWidth: 0

    Timer {
        id: barCollapseTimer
        interval: 160
        repeat: false
        onTriggered: {
            if (!root.barHovered && !root.isOpen && !root.barFocused)
                root.barEngaged = false;
        }
    }
    property bool dropdownHovered: false
    property bool hoverOpened: false
    property var pendingHoverItem: null
    property real pendingHoverX: 0
    property real pendingHoverWidth: 58
    property ShellScreen pendingHoverScreen: null

    Timer {
        id: hoverOpenTimer
        interval: 120
        repeat: false
        onTriggered: {
            if (!root.barHovered || !root.pendingHoverItem || !root.canHoverOpen)
                return;
            const item = root.pendingHoverItem;
            root.openScreen = root.pendingHoverScreen;
            root.openMenuX = root.pendingHoverX;
            root.openMenuWidth = root.pendingHoverWidth;
            root.barFocused = true;
            root.hoverOpened = true;
            root.highlightedTopIndex = root.indexForMenuId(item.id);
            root.openMenuItems = root.submenuCache[String(item.id)] ?? item.children ?? [];
            root.openMenuId = item.id;
            if (!item.isBuiltin && root.protocol === "dbusmenu")
                root.send({ cmd: "aboutToShow", id: item.id });
            else if (item.isBuiltin)
                root.loadKeybindingsForCurrentApp();
        }
    }

    Timer {
        id: hoverCloseTimer
        interval: 280
        repeat: false
        onTriggered: {
            if (root.hoverOpened && !root.barHovered && !root.dropdownHovered)
                root.close();
        }
    }

    onBarHoveredChanged: {
        if (root.barHovered) {
            hoverCloseTimer.stop();
            barCollapseTimer.stop();
            if (!TopPanelManager.isOpen)
                root.barEngaged = true;
        } else {
            hoverOpenTimer.stop();
            if (root.hoverOpened && !root.dropdownHovered)
                hoverCloseTimer.restart();
            if (!root.isOpen && !root.barFocused)
                barCollapseTimer.restart();
        }
    }

    onDropdownHoveredChanged: {
        if (root.dropdownHovered) {
            hoverCloseTimer.stop();
        } else if (root.hoverOpened && !root.barHovered) {
            hoverCloseTimer.restart();
        }
    }

    // Lazy per-app keybindings cache (read ONLY when opening a submenu; falls back to defaults on error)
    property var keybindingOverrides: ({})
    property string loadingKeybindingsFor: ""

    Process {
        id: keybindingsProc
        stdout: StdioCollector {
            onStreamFinished: {
                const appKey = root.loadingKeybindingsFor;
                if (!appKey)
                    return;
                let parsed = {};
                const raw = text.trim();
                if (raw.length > 0) {
                    try {
                        parsed = JSON.parse(raw);
                    } catch (e) {
                        parsed = {};
                    }
                }
                const next = Object.assign({}, root.keybindingOverrides);
                next[appKey] = parsed;
                root.keybindingOverrides = next;
                // Refresh currently open submenu if it belongs to this app
                if (root.isOpen && root.customAppKey === appKey) {
                    const current = root.allTopItems.find(it => it && it.id === root.openMenuId);
                    if (current)
                        root.openMenuItems = root.submenuCache[String(current.id)] ?? current.children ?? [];
                }
            }
        }
    }

    function loadKeybindingsForCurrentApp() {
        const appKey = root.customAppKey;
        const entry = root.customAppEntry;
        if (!appKey || !entry || Array.isArray(entry) || !entry.keybindings)
            return;
        const filePath = String(entry.keybindings.file ?? "").trim();
        if (filePath.length === 0)
            return;
        const fmt = String(entry.keybindings.format ?? "vscode").trim().toLowerCase();
        root.loadingKeybindingsFor = appKey;
        keybindingsProc.running = false;
        keybindingsProc.command = [
            "python3", "-c",
            [
                "import json, os, re, sys",
                "path = os.path.expanduser(sys.argv[1])",
                "fmt = sys.argv[2]",
                "if not os.path.isfile(path): print('{}'); raise SystemExit(0)",
                "try:",
                "    raw = open(path, 'r', encoding='utf-8').read()",
                "    raw = re.sub(r'//[^\\n]*', '', raw)",
                "    raw = re.sub(r'/\\*.*?\\*/', '', raw, flags=re.S)",
                "    raw = re.sub(r',(\\s*[}\\]])', r'\\1', raw)",
                "    data = json.loads(raw)",
                "except Exception:",
                "    print('{}'); raise SystemExit(0)",
                "mod_disp = {'ctrl': 'Ctrl', 'control': 'Ctrl', 'shift': 'Shift', 'alt': 'Alt', 'meta': 'Super', 'super': 'Super', 'cmd': 'Super'}",
                "mod_wtype = {'ctrl': 'ctrl', 'control': 'ctrl', 'shift': 'shift', 'alt': 'alt', 'meta': 'logo', 'super': 'logo', 'cmd': 'logo'}",
                "key_wtype = {'`': 'grave', '=': 'equal', '-': 'minus', '+': 'plus', '\\\\': 'backslash', ',': 'comma', '.': 'period', '/': 'slash', ';': 'semicolon', \"'\": 'apostrophe', '[': 'bracketleft', ']': 'bracketright', 'enter': 'Return', 'escape': 'Escape', 'esc': 'Escape', 'tab': 'Tab', 'space': 'space', 'backspace': 'BackSpace', 'delete': 'Delete', 'left': 'Left', 'right': 'Right', 'up': 'Up', 'down': 'Down', 'home': 'Home', 'end': 'End', 'pageup': 'Prior', 'pagedown': 'Next'}",
                "def convert(combo):",
                "    if not isinstance(combo, str) or not combo.strip(): return None",
                "    parts = [p.strip() for p in combo.strip().split()[0].split('+') if p.strip()]",
                "    if not parts: return None",
                "    mods, key = [], parts[-1]",
                "    for p in parts[:-1]:",
                "        pl = p.lower()",
                "        if pl in mod_wtype: mods.append(pl)",
                "    disp = '+'.join([mod_disp[m] for m in mods] + [key.upper() if len(key) == 1 else key.capitalize()])",
                "    args = []",
                "    for m in mods: args += ['-M', mod_wtype[m]]",
                "    kl = key.lower()",
                "    args += ['-k', key_wtype.get(kl, kl if len(kl) == 1 else key)]",
                "    for m in reversed(mods): args += ['-m', mod_wtype[m]]",
                "    return {'shortcut': disp, 'wtype': args}",
                "out = {}",
                "if fmt == 'vscode' and isinstance(data, list):",
                "    for row in data:",
                "        if not isinstance(row, dict): continue",
                "        cmd = str(row.get('command', '')).strip()",
                "        key = str(row.get('key', '')).strip()",
                "        if not cmd or cmd.startswith('-') or not key: continue",
                "        c = convert(key)",
                "        if c: out[cmd] = c",
                "elif fmt == 'map' and isinstance(data, dict):",
                "    for cmd, key in data.items():",
                "        c = convert(str(key))",
                "        if c: out[str(cmd)] = c",
                "print(json.dumps(out))"
            ].join("\n"),
            filePath,
            fmt
        ];
        keybindingsProc.running = true;
    }

    // Optional user config loader (~/.config/illogical-impulse/global-menu.json)
    Process {
        id: configReadProc
        command: ["python3", "-c", `import os,sys; p=sys.argv[1]; print(open(p,encoding='utf-8').read()) if os.path.isfile(p) else print('')`, Directories.globalMenuConfigPath]
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = text.trim();
                if (raw.length === 0) {
                    root.customConfig = null;
                    return;
                }
                try {
                    root.customConfig = JSON.parse(raw);
                } catch (e) {
                    console.warn("[GlobalMenu] Invalid JSON in global-menu.json:", e);
                }
            }
        }
    }

    Component.onCompleted: {
        configReadProc.running = true;
    }

    function reloadConfig() {
        configReadProc.running = false;
        configReadProc.running = true;
    }

    function editConfig() {
        const template = JSON.stringify({
            apps: {
                "google-chrome": {
                    name: "Chrome",
                    icon: "google-chrome",
                    menus: [
                        {
                            label: "File",
                            items: [
                                { label: "New Tab", shortcut: "Ctrl+T", wtype: ["-M", "ctrl", "-k", "t", "-m", "ctrl"] },
                                { label: "New Window", shortcut: "Ctrl+N", wtype: ["-M", "ctrl", "-k", "n", "-m", "ctrl"] },
                                { label: "Reopen Closed Tab", shortcut: "Ctrl+Shift+T", wtype: ["-M", "ctrl", "-M", "shift", "-k", "t", "-m", "shift", "-m", "ctrl"] },
                                { separator: true },
                                { label: "Close Tab", shortcut: "Ctrl+W", wtype: ["-M", "ctrl", "-k", "w", "-m", "ctrl"] }
                            ]
                        },
                        {
                            label: "View",
                            items: [
                                { label: "Reload", shortcut: "Ctrl+R", wtype: ["-M", "ctrl", "-k", "r", "-m", "ctrl"] },
                                { label: "DevTools", shortcut: "Ctrl+Shift+I", wtype: ["-M", "ctrl", "-M", "shift", "-k", "i", "-m", "shift", "-m", "ctrl"] },
                                { separator: true },
                                { label: "Fullscreen", shortcut: "Super+F", hypr: 'hl.dsp.window.fullscreen({ mode = "fullscreen", action = "toggle" })' }
                            ]
                        }
                    ]
                }
            }
        }, null, 2);
        Quickshell.execDetached([
            "bash", "-c",
            `mkdir -p "$(dirname "$1")"; [ -f "$1" ] || printf '%s\n' "$2" > "$1"; xdg-open "$1"`,
            "_", Directories.globalMenuConfigPath, template
        ]);
    }

    function registerTopButtonX(index, xPos, screen, width) {
        const next = Object.assign({}, root.topButtonPositions);
        next[String(index)] = { x: xPos, screen: screen, w: (width > 0 ? width : 58) };
        root.topButtonPositions = next;
    }

    function indexForMenuId(id) {
        return root.allTopItems.findIndex(it => it && it.id === id);
    }

    function focusBar() {
        if (!root.enabled)
            return;
        if (GlobalStates.overviewOpen) {
            GlobalStates.workspacesHoverOpened = false;
            GlobalStates.overviewOpen = false;
        }
        TopPanelManager.close();
        root.barFocused = true;
        // Like VS Code Alt: focus the first menu item (File) when present, otherwise App
        root.highlightedTopIndex = root.allTopItems.length > 1 ? 1 : 0;
        const pos = root.topButtonPositions[String(root.highlightedTopIndex)];
        if (pos?.screen)
            root.openScreen = pos.screen;
        else if (!root.openScreen)
            root.openScreen = Quickshell.screens[0] ?? null;
    }

    function toggleBarFocus() {
        if (!root.enabled)
            return;
        if (root.isOpen || root.barFocused)
            root.close();
        else
            root.focusBar();
    }

    function moveTopHighlight(delta) {
        const len = root.allTopItems.length;
        if (len === 0)
            return;
        const cur = root.highlightedTopIndex >= 0 ? root.highlightedTopIndex : 0;
        const nextIdx = (cur + delta + len) % len;
        root.highlightedTopIndex = nextIdx;
        if (root.isOpen)
            root.openTopByIndex(nextIdx);
    }

    function openTopByIndex(index) {
        if (index < 0 || index >= root.allTopItems.length)
            return;
        const item = root.allTopItems[index];
        const pos = root.topButtonPositions[String(index)];
        const xPos = pos?.x ?? (index * 56 + 12);
        const wPos = pos?.w ?? 58;
        const screen = pos?.screen ?? root.openScreen ?? Quickshell.screens[0] ?? null;
        root.highlightedTopIndex = index;
        root.barFocused = true;
        root.openScreen = screen;
        root.openMenuX = xPos;
        root.openMenuWidth = wPos;
        root.openMenuItems = root.submenuCache[String(item.id)] ?? item.children ?? [];
        root.openMenuId = item.id;
        if (!item.isBuiltin && root.protocol === "dbusmenu")
            root.send({ cmd: "aboutToShow", id: item.id });
        else if (item.isBuiltin)
            root.loadKeybindingsForCurrentApp();
    }

    function openTopByLetter(letter) {
        const ch = String(letter || "").toLowerCase();
        if (ch.length === 0)
            return false;
        const idx = root.allTopItems.findIndex(it => (it?.label ?? "").toLowerCase().startsWith(ch));
        if (idx === -1)
            return false;
        root.openTopByIndex(idx);
        return true;
    }

    CompositorGlobalShortcut {
        name: "globalMenuToggle"
        description: "Focus or close the top notch global menu bar (like Alt in VS Code)"
        onPressed: root.toggleBarFocus()
    }

    IpcHandler {
        target: "globalMenu"
        function toggle(): void {
            root.toggleBarFocus();
        }
        function open(index: int): void {
            root.openTopByIndex(index);
        }
        function close(): void {
            root.close();
        }
        function reload(): void {
            root.reloadConfig();
        }
        function editConfig(): void {
            root.editConfig();
        }
    }

    // Delayed wtype execution so keyboard focus returns to the app window after dropdown closes
    property var pendingWtypeArgs: []
    Timer {
        id: wtypeTimer
        interval: 70
        repeat: false
        onTriggered: {
            if (root.pendingWtypeArgs.length > 0) {
                Quickshell.execDetached(["wtype"].concat(root.pendingWtypeArgs));
                root.pendingWtypeArgs = [];
            }
        }
    }

    // Daemon process
    Process {
        id: registrarProc
        running: root.enabled
        stdinEnabled: true
        command: ["python3", Directories.appmenuRegistrarPath]

        stdout: SplitParser {
            onRead: line => root.handleEvent(line)
        }

        onExited: (code, status) => {
            root.ready = false;
            if (root.enabled)
                restartTimer.restart();
        }
    }

    Timer {
        id: restartTimer
        interval: 2000
        repeat: false
        onTriggered: {
            if (root.enabled && !registrarProc.running)
                registrarProc.running = true;
        }
    }

    onFocusedPidChanged: {
        root.close();
        root.sendFocus();
    }

    onFocusedAddressChanged: {
        if (root.isOpen)
            root.close();
        root.sendFocus();
    }

    onEnabledChanged: {
        if (!root.enabled) {
            root.close();
            root.realTopItems = [];
            root.protocol = "none";
        }
    }

    function send(obj) {
        if (!registrarProc.running)
            return;
        registrarProc.write(JSON.stringify(obj) + "\n");
    }

    function sendFocus() {
        if (!root.ready)
            return;
        root.send({
            cmd: "focus",
            pid: root.focusedPid,
            address: root.focusedAddress,
            appClass: root.focusedClass
        });
    }

    function handleEvent(line) {
        const trimmed = line.trim();
        if (trimmed.length === 0)
            return;
        let msg;
        try {
            msg = JSON.parse(trimmed);
        } catch (e) {
            return;
        }

        if (msg.ev === "ready") {
            root.ready = true;
            root.sendFocus();
        } else if (msg.ev === "menu") {
            if (msg.pid !== root.focusedPid && root.focusedPid !== 0)
                return;
            root.protocol = msg.protocol ?? "none";
            root.realTopItems = msg.items ?? [];
            root.submenuCache = ({});
            if (root.isOpen && root.openMenuId >= 0) {
                const current = root.realTopItems.find(it => it.id === root.openMenuId);
                if (!current) {
                    root.close();
                } else if (current.children && current.children.length > 0) {
                    root.openMenuItems = current.children;
                }
            }
        } else if (msg.ev === "submenu") {
            const id = msg.id;
            const items = msg.items ?? [];
            const nextCache = Object.assign({}, root.submenuCache);
            nextCache[String(id)] = items;
            root.submenuCache = nextCache;
            if (root.openMenuId === id)
                root.openMenuItems = items;
        }
    }

    function openTopMenu(item, xPos, screen, width) {
        if (!item)
            return;
        hoverOpenTimer.stop();
        hoverCloseTimer.stop();
        if (root.openMenuId === item.id) {
            // Clicking a menu that was just opened by hover pins it open instead of closing it immediately.
            if (root.hoverOpened) {
                root.hoverOpened = false;
                return;
            }
            root.close();
            return;
        }
        root.hoverOpened = false;
        root.openScreen = screen;
        root.openMenuX = xPos;
        root.openMenuWidth = width > 0 ? width : 58;
        root.barFocused = true;
        root.highlightedTopIndex = root.indexForMenuId(item.id);
        root.openMenuItems = root.submenuCache[String(item.id)] ?? item.children ?? [];
        root.openMenuId = item.id;
        if (!item.isBuiltin && root.protocol === "dbusmenu")
            root.send({ cmd: "aboutToShow", id: item.id });
        else if (item.isBuiltin)
            root.loadKeybindingsForCurrentApp();
    }

    function hoverTopMenu(item, xPos, screen, width) {
        if (!item || !root.enabled)
            return;
        hoverCloseTimer.stop();
        if (root.isOpen) {
            hoverOpenTimer.stop();
            root.switchTopMenu(item, xPos, screen, width);
            return;
        }
        if (!root.canHoverOpen) {
            hoverOpenTimer.stop();
            root.pendingHoverItem = null;
            return;
        }
        root.pendingHoverItem = item;
        root.pendingHoverX = xPos;
        root.pendingHoverWidth = width > 0 ? width : 58;
        root.pendingHoverScreen = screen;
        hoverOpenTimer.restart();
    }

    function cancelHoverOpen() {
        hoverOpenTimer.stop();
        root.pendingHoverItem = null;
    }

    function switchTopMenu(item, xPos, screen, width) {
        if (!root.isOpen || !item || root.openMenuId === item.id)
            return;
        hoverOpenTimer.stop();
        hoverCloseTimer.stop();
        root.openScreen = screen;
        root.openMenuX = xPos;
        root.openMenuWidth = width > 0 ? width : 58;
        root.barFocused = true;
        root.highlightedTopIndex = root.indexForMenuId(item.id);
        root.openMenuItems = root.submenuCache[String(item.id)] ?? item.children ?? [];
        root.openMenuId = item.id;
        if (!item.isBuiltin && root.protocol === "dbusmenu")
            root.send({ cmd: "aboutToShow", id: item.id });
    }

    function requestSubmenu(itemId) {
        if (itemId >= 0 && root.protocol === "dbusmenu")
            root.send({ cmd: "aboutToShow", id: itemId });
    }

    function submenuItemsFor(item) {
        if (!item)
            return [];
        const cached = root.submenuCache[String(item.id)];
        if (cached && cached.length > 0)
            return cached;
        return item.children ?? [];
    }

    function activate(item) {
        if (!item || item.separator || !item.enabled)
            return;
        root.close();

        if (item.builtin === "hypr") {
            Hyprland.dispatch(item.cmd);
            return;
        }
        if (item.builtin === "exec") {
            Quickshell.execDetached(["bash", "-c", item.cmd]);
            return;
        }
        if (item.builtin === "wtype") {
            root.pendingWtypeArgs = item.args ?? [];
            wtypeTimer.restart();
            return;
        }
        if (item.builtin === "fn") {
            if (item.fn === "closeWindow" && root.focusedAddress.length > 0) {
                Hyprland.dispatch(`hl.dsp.window.close({ window = "address:${root.focusedAddress}" })`);
            } else if (item.fn === "settings") {
                SettingsApp.open();
            } else if (item.fn === "editConfig") {
                root.editConfig();
            } else if (item.fn === "lock") {
                GlobalStates.screenLocked = true;
            }
            return;
        }

        if (root.protocol === "dbusmenu") {
            root.send({ cmd: "activate", id: item.id });
        } else if (root.protocol === "gtk") {
            root.send({ cmd: "activate", action: item.action ?? "", target: item.target ?? null });
        }
    }

    function close() {
        hoverOpenTimer.stop();
        hoverCloseTimer.stop();
        barCollapseTimer.stop();
        root.pendingHoverItem = null;
        root.hoverOpened = false;
        root.dropdownHovered = false;
        root.openMenuId = -1;
        root.barFocused = false;
        root.highlightedTopIndex = -1;
        root.openMenuItems = [];
        if (root.barHovered && !TopPanelManager.isOpen)
            root.barEngaged = true;
        else
            root.barEngaged = false;
    }
}
