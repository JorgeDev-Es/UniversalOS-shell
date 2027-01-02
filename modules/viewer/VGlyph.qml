import QtQuick
import UniversalOS.Libs
import UniversalOS.Libs.Widgets

MaterialSymbol {
    property int ink: 1
    iconSize: 20
    color: ink === 0 ? Appearance.colors.colInkMain
        : ink === 1 ? Appearance.colors.colInkSecondary : Appearance.colors.colInkMeta
}
