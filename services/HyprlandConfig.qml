pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import UniversalOS.Libs.Services
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import UniversalOS.Libs
import UniversalOS.Libs.Functions
import UniversalOS.Native

Singleton {
    id: root
    signal reloaded()

    readonly property string shellOverridesPath: FileUtils.trimFileProtocol(`${Directories.config}/hypr/hyprland/shellOverrides/main.lua`)
    property int reqSeq: 0
    property var pendingKeys: ({})

    function submit(setMap, resetKeys) {
        root.reqSeq++;
        const id = `hyprcfg-${root.reqSeq}`;
        let keys = [];
        for (let k in setMap) keys.push(k);
        for (let i = 0; i < resetKeys.length; i++) keys.push(resetKeys[i]);
        root.pendingKeys[id] = keys;
        NativeSystem.editHyprlandConfig(id, root.shellOverridesPath, setMap, resetKeys);
    }

    Connections {
        target: NativeSystem
        function onHyprlandConfigWritten(requestId, ok) {
            const keys = root.pendingKeys[requestId] ?? [];
            delete root.pendingKeys[requestId];
            if (!ok) {
                Quickshell.execDetached(["notify-send", Translation.tr("Hyprland settings"),
                    keys.length > 0 ? Translation.tr("Could not write %1").arg(keys.join(", "))
                                    : Translation.tr("Could not write the Hyprland override"), "-a", "Shell"]);
            } else {
                reloadTimer.restart();
            }
        }
    }

    // Writing the Lua file changes nothing by itself: Hyprland reads it once, at load. The delay
    // lets a dragged spinbox settle into one reload instead of one per step.
    Timer {
        id: reloadTimer
        interval: 300
        onTriggered: Quickshell.execDetached(["hyprctl", "reload"])
    }

    function set(key: string, value: var) {
        let m = {};
        m[key] = String(value);
        root.submit(m, []);
    }

    function setMany(entries: var) {
        let m = {};
        for (let key in entries) {
            m[key] = String(entries[key]);
        }
        root.submit(m, []);
    }

    function reset(key: string) {
        root.submit({}, [key]);
    }

    function resetMany(keys: list<string>) {
        root.submit({}, keys);
    }

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name == "configreloaded") {
                root.reloaded()
            }
        }
    }
}