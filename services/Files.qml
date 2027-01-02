pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import UniversalOS.Libs
import UniversalOS.Libs.Functions
import qs.services

/**
 * Slim shell-side delegate for Files (`universalos-files`).
 * Keeps the shared places/pins/names state (synced through state.json) for PaletteApps,
 * DesktopIcons, Jobs, Notifications, and Things, while delegating all window/UI operations
 * to the standalone `universalos-files` process.
 */
Singleton {
    id: root

    property string lastFolder: ""
    property var pins: []
    property var names: ({})
    property bool loaded: false

    readonly property string home: FileUtils.trimFileProtocol(Directories.home)
    readonly property string filePath: FileUtils.trimFileProtocol(`${Directories.state}/user/files/state.json`)
    readonly property string trashDir: {
        const x = Quickshell.env("XDG_DATA_HOME") ?? "";
        return (x.length > 0 ? x : root.home + "/.local/share") + "/Trash/files";
    }

    readonly property var places: [
        { "name": "Home", "path": root.home, "glyph": "home" },
        { "name": "Downloads", "path": FileUtils.trimFileProtocol(Directories.downloads), "glyph": "download" },
        { "name": "Documents", "path": FileUtils.trimFileProtocol(Directories.documents), "glyph": "description" },
        { "name": "Pictures", "path": FileUtils.trimFileProtocol(Directories.pictures), "glyph": "image" },
        { "name": "Music", "path": FileUtils.trimFileProtocol(Directories.music), "glyph": "music_note" },
        { "name": "Videos", "path": FileUtils.trimFileProtocol(Directories.videos), "glyph": "movie" },
        { "name": "Desktop", "path": root.home + "/Desktop", "glyph": "desktop_windows" }
    ]

    function placeName(path) {
        const p = root.trim(path);
        if (root.names[p])
            return root.names[p];
        const place = root.places.find(x => x.path === p);
        if (place)
            return place.name;
        return p === "/" ? "/" : p.split("/").pop();
    }

    function trim(path) {
        const p = FileUtils.trimFileProtocol(path ?? "");
        return p.length > 1 ? p.replace(/\/+$/, "") : p;
    }

    function parent(path) {
        const p = root.trim(path);
        const i = p.lastIndexOf("/");
        return i <= 0 ? "/" : p.substring(0, i);
    }

    // ------------------------------------------------------------------ pin / rename state
    function _savePatch(patch) {
        const merged = Object.assign({}, root._rawState, patch);
        root._rawState = merged;
        stateFile.setText(JSON.stringify(merged));
    }
    property var _rawState: ({})

    function pin(path) {
        const p = root.trim(path);
        if (p.length === 0 || root.pins.includes(p))
            return;
        root.pins = root.pins.concat([p]);
        root._savePatch({ "pins": root.pins });
    }
    function unpin(path) {
        const p = root.trim(path);
        root.pins = root.pins.filter(x => x !== p);
        root._savePatch({ "pins": root.pins });
    }
    function move(path, index) {
        const p = root.trim(path);
        if (!root.pins.includes(p))
            return;
        const rest = root.pins.filter(x => x !== p);
        const to = Math.max(0, Math.min(index, rest.length));
        rest.splice(to, 0, p);
        root.pins = rest;
        root._savePatch({ "pins": root.pins });
    }
    function rename(path, name) {
        const p = root.trim(path);
        const n = (name ?? "").trim();
        if (p.length === 0)
            return;
        let m = Object.assign({}, root.names);
        if (n.length > 0)
            m[p] = n;
        else
            delete m[p];
        root.names = m;
        root._savePatch({ "names": root.names });
    }

    // ------------------------------------------------------------------ delegation to universalos-files
    function _run(args) {
        Quickshell.execDetached(["universalos-files"].concat(args));
    }

    function open(folder, select) {
        if ((select ?? "").length > 0)
            root._run(["--reveal", root.trim(select)]);
        else if ((folder ?? "").length > 0)
            root._run([root.trim(folder)]);
        else
            root._run([]);
    }
    function openNew() {
        root._run(["--new"]);
    }
    function openNewAt(folder) {
        if ((folder ?? "").length > 0)
            root._run([root.trim(folder)]);
        else
            root._run(["--new"]);
    }
    function reveal(path) {
        root._run(["--reveal", root.trim(path)]);
    }
    function toggle() {
        root._run(["--toggle"]);
    }
    function openShelf() {
        root._run(["--shelf"]);
    }
    function pick(folder, shell, target, label, dir) {
        root._run(["--call", dir === true ? "pickdir" : "pick", (folder ?? "").length ? root.trim(folder) : root.home, shell, target, label]);
    }
    function save(folder, name, shell, target, label, dir) {
        if (dir === true)
            root._run(["--call", "savefolder", (folder ?? "").length ? root.trim(folder) : "", shell, target, label]);
        else
            root._run(["--call", "save", (folder ?? "").length ? root.trim(folder) : "", name ?? "", shell, target, label]);
    }

    IpcHandler {
        target: "files"
        function open(): void { root.open("", ""); }
        function another(): void { root.openNew(); }
        function toggle(): void { root.toggle(); }
        function reveal(path: string): void { root.reveal(path); }
        function at(folder: string): void { root.open(folder, ""); }
        function drop(): void { root._run(["--call", "drop"]); }
        function dragstart(): void { root._run(["--call", "dragstart"]); }
        function act(name: string): void { root._run(["--call", "act", name]); }
        function search(query: string): void { root._run(["--call", "search", query]); }
        function shelf(): void { root.openShelf(); }
        function pick(folder: string, shell: string, target: string, label: string): void { root.pick(folder, shell, target, label, false); }
        function pickdir(folder: string, shell: string, target: string, label: string): void { root.pick(folder, shell, target, label, true); }
        function save(folder: string, name: string, shell: string, target: string, label: string): void { root.save(folder, name, shell, target, label, false); }
        function savefolder(folder: string, shell: string, target: string, label: string): void { root.save(folder, "", shell, target, label, true); }
        function pin(path: string): void { root.pin(path); }
        function unpin(path: string): void { root.unpin(path); }
        function rename(path: string, name: string): void { root.rename(path, name); }
        function move(path: string, index: int): void { root.move(path, index); }
    }

    CompositorGlobalShortcut {
        name: "filesToggle"
        description: "Files: focus the window, or open one"
        onPressed: root.toggle()
    }
    CompositorGlobalShortcut {
        name: "filesNew"
        description: "Files: open another window"
        onPressed: root.openNew()
    }

    // ------------------------------------------------------------------ persistence
    Component.onCompleted: stateFile.reload()
    FileView {
        id: stateFile
        path: Qt.resolvedUrl(root.filePath)
        watchChanges: true
        printErrors: false
        onFileChanged: stateFile.reload()
        onLoaded: {
            try {
                const p = JSON.parse(stateFile.text());
                if (p && typeof p === "object") {
                    root._rawState = p;
                    root.lastFolder = p.lastFolder ?? "";
                    if (Array.isArray(p.pins))
                        root.pins = p.pins;
                    if (p.names && typeof p.names === "object")
                        root.names = p.names;
                }
            } catch (e) {}
            root.loaded = true;
        }
        onLoadFailed: error => {
            root.loaded = true;
            if (error == FileViewError.FileNotFound)
                stateFile.setText("{}");
        }
    }
}
