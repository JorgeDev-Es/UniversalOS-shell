import qs.modules.common
import qs.modules.common.widgets
import QtQuick

RippleButton {
    id: button
    property string buttonText: ""
    property string tooltipText: ""
    property bool forceCircle: false

    implicitHeight: 30
    implicitWidth: forceCircle ? implicitHeight : (contentItem.implicitWidth + 10 * 2)
    Behavior on implicitWidth {
        SmoothedAnimation {
            velocity: Appearance.animation.elementMove.velocity
        }
    }

    background.anchors.fill: button
    buttonRadius: Appearance.rounding.full
    colBackground: Appearance.liquidGlass.enabled ? Appearance.liquidGlass.pillFill : Appearance.colors.colLayer2
    colBackgroundHover: Appearance.liquidGlass.enabled ? Appearance.liquidGlass.pillFillHover : Appearance.colors.colLayer2Hover
    colRipple: Appearance.liquidGlass.enabled ? Appearance.liquidGlass.pillFillHover : Appearance.colors.colLayer2Active

    contentItem: StyledText {
        text: buttonText
        horizontalAlignment: Text.AlignHCenter
        font.pixelSize: Appearance.font.pixelSize.larger
        color: Appearance.liquidGlass.enabled ? Tacit.inkMain : Appearance.colors.colOnLayer1
    }

    StyledToolTip {
        text: tooltipText
        extraVisibleCondition: tooltipText.length > 0
    }
}