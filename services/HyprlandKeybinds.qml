pragma Singleton
pragma ComponentBehavior: Bound

import UniversalOS.Libs
import UniversalOS.Libs.Functions
import UniversalOS.Native
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

/**
 * A service that provides access to Hyprland keybinds.
 * Uses NativeSystem.parseKeybinds() to parse Hyprland Lua keybind comments into structured JSON.
 */
Singleton {
    id: root
    // An install has no ~/.config/hypr: the session's own copy under TACIT_HYPR holds the keys there. The person's copy wins.
    property string defaultKeybindConfigPath: FileUtils.trimFileProtocol(`${Directories.config}/hypr/hyprland/keybinds.lua`)
    property string shippedKeybindConfigPath: `${Quickshell.env("TACIT_HYPR") || "/usr/share/tacit/hypr"}/hyprland/keybinds.lua`
    property string userKeybindConfigPath: FileUtils.trimFileProtocol(`${Directories.config}/hypr/custom/keybinds.lua`)
    property var defaultKeybinds: {"children": []}
    property var userKeybinds: {"children": []}
    // The keys above a file's first section header are the parser's top-level `keybinds`; they
    // were left out, which hid SUPER+Tab, SUPER+N and every key in custom/keybinds.lua.
    function topSection(parsed, name) {
        const top = parsed.keybinds ?? [];
        return top.length > 0 ? [{ "name": name, "keybinds": top, "children": [] }] : [];
    }
    property var keybinds: ({
        children: [
            ...root.topSection(defaultKeybinds, "Shell"),
            ...(defaultKeybinds.children ?? []),
            ...root.topSection(userKeybinds, "Your keys"),
            ...(userKeybinds.children ?? []),
        ]
    })

    function reloadKeybinds() {
        const defParsed = NativeSystem.parseKeybinds(root.defaultKeybindConfigPath);
        if (defParsed && defParsed.name !== "error") {
            root.defaultKeybinds = defParsed;
        } else {
            root.defaultKeybinds = NativeSystem.parseKeybinds(root.shippedKeybindConfigPath) ?? { "children": [] };
        }
        root.userKeybinds = NativeSystem.parseKeybinds(root.userKeybindConfigPath) ?? { "children": [] };
    }

    Component.onCompleted: root.reloadKeybinds()

    Connections {
        target: Hyprland

        function onRawEvent(event) {
            if (event.name == "configreloaded") {
                root.reloadKeybinds()
            }
        }
    }
}

