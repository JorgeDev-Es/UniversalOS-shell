import QtQuick
import Quickshell
import UniversalOS.Libs
import qs.modules.ii.overlay

StyledOverlayWidget {
    id: root
    minimumWidth: 275
    minimumHeight: 60
    contentItem: FpsLimiterContent {
        radius: root.contentRadius
    }
}
