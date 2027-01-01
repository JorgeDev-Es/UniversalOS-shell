import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import UniversalOS.LiquidGlass 1.0
import QtQuick
import QtQuick.Controls
import QtQuick.Effects

Switch {
    id: root
    property real scale: 0.75
    implicitHeight: 30 * root.scale
    implicitWidth: 52 * root.scale

    property color activeColor: Appearance?.colors.colPrimaryContainer ?? "#cbc4cb"
    property color inactiveColor: Appearance?.m3colors.m3surfaceBright ?? "#3a3939"
    // Optional, defaulting to what every switch drew before. A caller that needs on and off told
    // apart at a glance sets these; with the defaults the knob is the same colour either way.
    property color thumbColor: Appearance?.colors.colPrimary ?? "#dfc0b2"
    property color thumbColorOff: root.thumbColor
    property color trackBorderOff: Qt.rgba(1, 1, 1, 0.06)

    // A switch that cannot be flipped was pixel-identical to a live one and still showed the
    // hand cursor, so "disabled" was not an expressible state anywhere in the shell. Same 0.4
    // as RippleButton uses for the same thing.
    opacity: root.enabled ? 1 : 0.4

    readonly property bool glassMode: Appearance?.liquidGlass.enabled ?? false

    // Harmonic spring state (gentpan/liquidglass createSpring: fixed 1/120s sub-steps):
    // travelPos in [0, 1] with velocity for horizontal stretch; pressProg in [0, 1] for
    // press-to-glass morph & squish (solid at rest, refractive glass lens while pressed).
    property real travelPos: root.checked ? 1.0 : 0.0
    property real travelVel: 0.0
    property real pressProg: 0.0
    property real pressVel: 0.0
    readonly property real travelTarget: root.checked ? 1.0 : 0.0
    readonly property real pressTarget: (root.pressed || root.down) ? 1.0 : 0.0

    onTravelTargetChanged: if (glassMode) springAnim.running = true
    onPressTargetChanged: if (glassMode) springAnim.running = true

    FrameAnimation {
        id: springAnim
        running: false
        onTriggered: {
            const kTravel = Appearance.liquidGlass.spring.travelStiffness;
            const dTravel = Appearance.liquidGlass.spring.travelDamping;
            const kPress = Appearance.liquidGlass.spring.pressStiffness;
            const dPress = Appearance.liquidGlass.spring.pressDamping;

            let rem = Math.min(0.1, Math.max(frameTime, 1 / 240));
            let x = root.travelPos;
            let vx = root.travelVel;
            let p = root.pressProg;
            let vp = root.pressVel;
            const tx = root.travelTarget;
            const tp = root.pressTarget;

            while (rem > 1e-6) {
                const dt = Math.min(1 / 120, rem);
                vx += (-kTravel * (x - tx) - dTravel * vx) * dt;
                x += vx * dt;
                vp += (-kPress * (p - tp) - dPress * vp) * dt;
                p += vp * dt;
                rem -= dt;
            }

            const settledX = Math.abs(vx) < 0.005 && Math.abs(x - tx) < 0.002;
            const settledP = Math.abs(vp) < 0.005 && Math.abs(p - tp) < 0.002;
            if (settledX) {
                x = tx;
                vx = 0;
            }
            if (settledP) {
                p = tp;
                vp = 0;
            }
            root.travelPos = x;
            root.travelVel = vx;
            root.pressProg = Math.max(0, Math.min(1.2, p));
            root.pressVel = vp;
            if (settledX && settledP)
                springAnim.running = false;
        }
    }

    PointingHandInteraction {
        cursorShape: root.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
    }

    background: Item {
        id: trackHost
        width: parent.width
        height: parent.height

        // Padded surface captured by the refractive glass lens when pressed so the lens
        // can grow beyond the track edges without clipping refraction samples.
        Rectangle {
            id: trackBg
            anchors.fill: parent
            radius: Appearance?.rounding.full ?? 9999
            color: root.glassMode
                ? ColorUtils.mix(root.activeColor, Appearance.liquidGlass.sliderTrack, Math.max(0, Math.min(1, root.travelPos)))
                : (root.checked ? root.activeColor : root.inactiveColor)

            Rectangle {
                anchors.fill: parent
                radius: parent.radius
                color: "transparent"
                border.width: 1
                border.color: root.glassMode
                    ? (root.checked ? Appearance.liquidGlass.pillBorderActive : Appearance.liquidGlass.pillBorder)
                    : (root.checked ? Qt.rgba(1, 1, 1, 0.06) : root.trackBorderOff)
            }

            Behavior on color {
                enabled: !root.glassMode
                animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
            }
        }
    }

    indicator: Item {
        id: thumbHost
        readonly property real baseSize: 26 * root.scale
        readonly property real pad: 2 * root.scale
        readonly property real p: root.glassMode ? Math.max(0, Math.min(1, root.pressProg)) : ((root.pressed || root.down) ? 1 : 0)
        readonly property real stretch: root.glassMode
            ? Math.min(10 * root.scale, Math.abs(root.travelVel) * 1.6 * root.scale)
            : ((root.pressed || root.down) ? 4 * root.scale : 0)

        // gentpan/liquidglass: solid capsule at rest, grows & squishes into a refractive lens on press
        width: root.glassMode
            ? (baseSize + baseSize * 0.48 * p + stretch)
            : (baseSize + stretch)
        height: root.glassMode
            ? Math.max(baseSize * 0.85, baseSize + baseSize * 0.34 * p - stretch * 0.2)
            : baseSize

        readonly property real leftCenter: pad + baseSize / 2
        readonly property real rightCenter: root.width - pad - baseSize / 2
        readonly property real centerX: root.glassMode
            ? (leftCenter + (rightCenter - leftCenter) * root.travelPos)
            : (root.checked ? (root.width - width / 2 - pad) : (pad + width / 2))

        x: centerX - width / 2
        y: (root.height - height) / 2

        Behavior on x {
            enabled: !root.glassMode
            NumberAnimation {
                duration: 240
                easing.type: Easing.OutCubic
            }
        }
        Behavior on width {
            enabled: !root.glassMode
            NumberAnimation {
                duration: 140
                easing.type: Easing.OutCubic
            }
        }

        // Refractive Liquid Glass lens active while pressed/morphing (bends live track underneath)
        LiquidGlassLens {
            anchors.fill: parent
            visible: root.glassMode && thumbHost.p > 0.01
            opacity: thumbHost.p
            darkMode: Appearance.liquidGlass.isDark
            surfaceColor: Appearance.liquidGlass.surfaceColor
            sourceItem: trackHost
            live: true
            optics: Appearance.liquidGlass.switchOptics
            refract: Appearance.liquidGlass.switchOptics.refract * root.scale
            shadowSoft: (Appearance.liquidGlass.switchOptics.shadowSoft ?? 8.0) * root.scale
            shadowOffset: (Appearance.liquidGlass.switchOptics.shadowOffset ?? 3.0) * root.scale
            radius: height / 2
            tintColor: ColorUtils.transparentize(root.checked ? root.thumbColor : root.thumbColorOff, 0.82)
            rimColor: Appearance.liquidGlass.rimPrimary
            shadowEnabled: true
            useExplicitOffset: true
            sourceOffsetX: thumbHost.x
            sourceOffsetY: thumbHost.y
        }

        // Solid thumb at rest, fading out smoothly as the refractive glass lens takes over
        Rectangle {
            anchors.fill: parent
            radius: height / 2
            opacity: root.glassMode ? (1.0 - thumbHost.p * 0.92) : 1.0
            color: root.glassMode ? "#ffffff" : (root.checked ? root.thumbColor : root.thumbColorOff)
            border.width: root.glassMode ? 1 : 0
            border.color: root.glassMode ? Appearance.liquidGlass.rimPrimary : "transparent"

            layer.enabled: true
            layer.effect: MultiEffect {
                shadowEnabled: true
                shadowColor: Appearance.liquidGlass.shadow
                shadowVerticalOffset: 2
                shadowHorizontalOffset: 0
                shadowBlur: 0.35
            }
        }
    }
}
