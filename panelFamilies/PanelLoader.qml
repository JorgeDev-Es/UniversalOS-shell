import QtQuick
import Quickshell

import UniversalOS.Libs

LazyLoader {
    property bool extraCondition: true
    active: Config.ready && extraCondition
}
