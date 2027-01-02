import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import UniversalOS.Libs.Services
import UniversalOS.Libs
import qs.modules.ii.overlay

StyledOverlayWidget {
    id: root
    title: Translation.tr("Notes")
    showCenterButton: true

    contentItem: NotesContent {
        radius: root.contentRadius
        isClickthrough: root.clickthrough
    }
}
