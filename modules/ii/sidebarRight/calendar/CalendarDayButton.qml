import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts

RippleButton {
    id: button
    property string day
    property int isToday
    property bool bold

    Layout.fillWidth: false
    Layout.fillHeight: false
    implicitWidth: 38; 
    implicitHeight: 38;

    toggled: (isToday == 1)
    colBackgroundToggled: (Appearance.liquidGlass.enabled && !Appearance.liquidGlass.isDark) ? "#3b82f6" : Appearance.colors.colPrimary
    buttonRadius: Appearance.rounding.small
    // A day cell does nothing when clicked, so it does not offer to be: no hand cursor, no
    // hover fill, no ripple. Only the "today" highlight is left.
    rippleEnabled: false
    pointingHandCursor: false
    hoverEnabled: false
    
    contentItem: StyledText {
        anchors.fill: parent
        text: day
        horizontalAlignment: Text.AlignHCenter
        font.weight: bold ? Font.DemiBold : Font.Normal
        color: (isToday == 1)
            ? ((Appearance.liquidGlass.enabled && !Appearance.liquidGlass.isDark) ? "#ffffff" : Appearance.m3colors.m3onPrimary)
            : (isToday == 0)
                ? (Appearance.liquidGlass.enabled ? Tacit.inkMain : Appearance.colors.colOnLayer1)
                : (Appearance.liquidGlass.enabled ? Tacit.inkFaint : Appearance.colors.colOutlineVariant)

        Behavior on color {
            animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
        }
    }
}

