import QtQuick
import qs.modules.common
import qs.modules.common.functions

/**
 * Soft radial cursor spotlight for Liquid Glass surfaces.
 * Uses a one-shot Canvas radial gradient (safe on Qt6 Vulkan/RHI with transparent alpha).
 */
Canvas {
    id: root

    property real cursorX: 0
    property real cursorY: 0
    property bool active: false
    property real glowSize: 220
    property color glowColor: Tacit.inkMain
    property real peakAlpha: Appearance.liquidGlass.isDark ? 0.16 : 0.24

    width: root.glowSize
    height: root.glowSize
    x: root.cursorX - width / 2
    y: root.cursorY - height / 2
    opacity: root.active ? 1 : 0
    visible: opacity > 0.01 && Appearance.liquidGlass.enabled

    Behavior on opacity {
        NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
    }

    onGlowColorChanged: requestPaint()
    onPeakAlphaChanged: requestPaint()
    onWidthChanged: requestPaint()

    onPaint: {
        const ctx = getContext("2d");
        ctx.reset();
        const r = width / 2;
        const grad = ctx.createRadialGradient(r, r, 0, r, r, r);
        const c = root.glowColor;
        const rr = Math.round(c.r * 255);
        const gg = Math.round(c.g * 255);
        const bb = Math.round(c.b * 255);
        grad.addColorStop(0.0, `rgba(${rr},${gg},${bb},${root.peakAlpha})`);
        grad.addColorStop(0.42, `rgba(${rr},${gg},${bb},${root.peakAlpha * 0.42})`);
        grad.addColorStop(1.0, `rgba(${rr},${gg},${bb},0)`);
        ctx.fillStyle = grad;
        ctx.fillRect(0, 0, width, height);
    }
}
