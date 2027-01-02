pragma Singleton

import qs.services
import UniversalOS.Libs.Services
import Quickshell

/**
 * What the keyboard does inside the desktop's own app (Files), for the palette's Keybinds section
 * (Super+/), which otherwise knows compositor binds only.
 *
 * The table is the Keys.onPressed handler in modules/ii/files/FilesWindow.qml. A key changed there
 * is changed here.
 *
 * Shape: { mods, key, comment }, the same three fields services/HyprlandKeybinds.qml produces,
 * so the two lists merge without a second renderer.
 */
Singleton {
    id: root

    function table(app, pairs) {
        return pairs.map(pair => ({ "mods": [], "key": pair[0], "comment": `${app} · ${pair[1]}` }));
    }

    readonly property var files: root.table("Files", [
        ["Enter", Translation.tr("Open")],
        ["Backspace", Translation.tr("Up one folder")],
        ["Alt+Left", Translation.tr("Back")],
        ["Alt+Right", Translation.tr("Forward")],
        ["Alt+Up", Translation.tr("Up one folder")],
        ["Ctrl+L", Translation.tr("Edit the path")],
        ["Ctrl+F", Translation.tr("Filter this folder")],
        ["Ctrl+Shift+F", Translation.tr("Search the whole tree")],
        ["Ctrl+H", Translation.tr("Show hidden files")],
        ["Ctrl+A", Translation.tr("Select everything")],
        ["Ctrl+B", Translation.tr("Fold the rail")],
        ["Ctrl+1", Translation.tr("List")],
        ["Ctrl+2", Translation.tr("Grid")],
        ["Space", Translation.tr("Show or hide the preview")],
        ["F2", Translation.tr("Rename")],
        ["Delete", Translation.tr("Move to the trash")],
        ["Shift+Delete", Translation.tr("Delete for good")],
        ["Ctrl+C", Translation.tr("Copy")],
        ["Ctrl+X", Translation.tr("Cut")],
        ["Ctrl+V", Translation.tr("Paste")],
        ["Ctrl+Z", Translation.tr("Undo the last file job")],
        ["Ctrl+Shift+C", Translation.tr("Copy the path")],
        ["Ctrl+Shift+N", Translation.tr("New folder")],
        ["Ctrl+Shift+S", Translation.tr("Send to")],
        ["Ctrl+Shift+T", Translation.tr("Open a terminal here")],
        ["Ctrl+W", Translation.tr("Close the window")],
        [Translation.tr("any letter"), Translation.tr("Jump to a name")],
        ["Esc", Translation.tr("Clear the filter, then the selection")]
    ])

    readonly property var binds: root.files
}
