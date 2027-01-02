pragma Singleton
pragma ComponentBehavior: Bound

import qs.services
import UniversalOS.Libs.Services
import UniversalOS.Libs
import UniversalOS.Libs.Models
import qs.modules.common.models
import UniversalOS.Libs.Functions
import QtQuick
import Quickshell
import Quickshell.Io

/**
 * The palette's way into Files' places: reads Files.places/pins and opens via Files.open.
 *
 * Same shape as PaletteSystemActions and PaletteWindows: ready-made LauncherSearchResults.
 */
Singleton {
    id: root

    readonly property string placesTitle: Translation.tr("Places")

    readonly property string home: FileUtils.trimFileProtocol(Directories.home)

    function short(path) {
        return path.startsWith(root.home) ? "~" + path.slice(root.home.length) : path;
    }

    // Files' own rail: the standard places, then the folders pinned to it (a pinned place once),
    // each under the name you gave it (Files.placeName).
    readonly property var places: Files.places.map(p => Object.assign({}, p, { "name": Files.placeName(p.path) })).concat(Files.pins.filter(path => !Files.places.some(x => x.path === path)).map(path => ({
        "name": Files.placeName(path),
        "path": path,
        "glyph": "folder"
    })))

    function placeQuery(search: string, limit: int): var {
        const needle = (search ?? "").trim().toLowerCase();
        return root.places.filter(place => needle.length === 0
            || place.name.toLowerCase().includes(needle)
            || place.path.toLowerCase().includes(needle)).slice(0, limit).map(place => resultComp.createObject(null, {
                name: place.name,
                comment: root.short(place.path),
                type: root.placesTitle,
                verb: Translation.tr("Open"),
                iconName: place.glyph,
                iconType: LauncherSearchResult.IconType.Material,
                keywords: [place.path],
                execute: () => Files.open(place.path, "")
            }));
    }

    Component {
        id: resultComp
        LauncherSearchResult {}
    }
}
