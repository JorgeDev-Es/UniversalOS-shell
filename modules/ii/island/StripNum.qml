import QtQuick
import UniversalOS.Libs
import UniversalOS.Libs.Widgets

// Numbers in the notch's strip: the time's own face and size, tabular, so they do not shift as they change.
StyledText {
    property bool point: false
    font.family: Appearance.font.family.numbers
    font.pixelSize: 16
    font.weight: Font.DemiBold
    font.variableAxes: ({ "wght": 600 })
    font.features: ({ "tnum": 1 })
    color: point ? Tacit.inkMain : Tacit.inkMeta
}
