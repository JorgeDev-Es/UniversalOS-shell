import qs
import qs.services
import UniversalOS.Libs
import UniversalOS.Libs.Widgets
import qs.modules.common.widgets
import UniversalOS.Libs.Functions
import QtQuick
import Quickshell
import Quickshell.Wayland

FullscreenPolkitWindow {
    id: root
    contentComponent: Component {
        PolkitContent {}
    }
}
