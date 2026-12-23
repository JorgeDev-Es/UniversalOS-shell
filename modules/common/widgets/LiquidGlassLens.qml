import QtQuick
import QtQuick.Effects
import qs.modules.common

/**
 * True pixel-refracting Liquid Glass lens (gentpan/liquidglass optical model).
 * Samples a live QML `sourceItem` (or a shared `ShaderEffectSource` via `sourceEffect`)
 * through an analytical Snell's-law squircle dome with per-channel RGB chromatic
 * dispersion, optional frost blur, palette tint, and two-tier directional specular rim.
 */
Item {
    id: root

    // Either provide `sourceItem` (creates an internal ShaderEffectSource) or pass a
    // shared `sourceEffect` + `sourceCoordinateItem` so multiple lenses share one FBO.
    property Item sourceItem: null
    property ShaderEffectSource sourceEffect: null
    property Item sourceCoordinateItem: sourceItem ?? (sourceEffect ? sourceEffect.sourceItem : null)
    property bool live: true

    // Optical preset from Appearance.liquidGlass (panelOptics, rodOptics, pillOptics, switchOptics, sliderOptics)
    property var optics: Appearance.liquidGlass.panelOptics
    property real refraction: optics?.refraction ?? 18
    property real bezel: optics?.bezel ?? 0.6
    property real curvature: optics?.curvature ?? 4.0
    property real ior: optics?.ior ?? 1.5
    property real chroma: optics?.chroma ?? 0.12
    property real blur: optics?.blur ?? 0.0
    property real specular: optics?.specular ?? 0.52
    property real specularWidth: optics?.specularWidth ?? 2.0
    property real lightAngle: optics?.lightAngle ?? -120.0
    property bool invert: false

    property real radius: Math.min(width, height) / 2
    property vector4d cornerRadii: Qt.vector4d(radius, radius, radius, radius)
    property color tintColor: "transparent"
    property color rimColor: Appearance.liquidGlass.rimPrimary
    property bool shadowEnabled: true
    property real shadowBlur: 18
    property vector2d shadowOffset: Qt.vector2d(0, 4)

    // Optional explicit offset in `sourceCoordinateItem` coordinates (avoids mapToItem when already known)
    property bool useExplicitOffset: false
    property real sourceOffsetX: 0
    property real sourceOffsetY: 0

    readonly property bool active: Appearance.liquidGlass.enabled
        && (root.sourceEffect !== null || root.sourceItem !== null)
        && root.width > 1 && root.height > 1

    // Trigger counter incremented on geometry changes so mapped coordinates stay aligned
    property real syncKey: 0
    property int _coordRev: 0
    function syncPosition() {
        _coordRev++;
    }
    onXChanged: _coordRev++
    onYChanged: _coordRev++
    onWidthChanged: _coordRev++
    onHeightChanged: _coordRev++
    onVisibleChanged: if (visible) _coordRev++

    ShaderEffectSource {
        id: internalSource
        visible: false
        sourceItem: root.sourceEffect === null && root.active ? root.sourceItem : null
        live: root.live
        smooth: true
        hideSource: false
    }

    readonly property ShaderEffectSource effectiveSource: root.sourceEffect ?? internalSource

    readonly property vector2d resolvedSourceSize: {
        const s = root.sourceCoordinateItem;
        if (!s)
            return Qt.vector2d(Math.max(root.width, 1), Math.max(root.height, 1));
        return Qt.vector2d(Math.max(s.width, 1), Math.max(s.height, 1));
    }

    readonly property vector4d resolvedSourceUvRect: {
        void root._coordRev;
        void root.syncKey;
        const s = root.sourceCoordinateItem;
        if (!s || s.width <= 0 || s.height <= 0)
            return Qt.vector4d(0, 0, 1, 1);
        let ox = root.sourceOffsetX;
        let oy = root.sourceOffsetY;
        if (!root.useExplicitOffset) {
            const pt = root.mapToItem(s, 0, 0);
            ox = pt.x;
            oy = pt.y;
        }
        return Qt.vector4d(ox / s.width, oy / s.height, root.width / s.width, root.height / s.height);
    }

    RectangularShadow {
        anchors.fill: parent
        visible: root.shadowEnabled && root.active && root.width > 4 && root.height > 4
        radius: Math.min(root.radius, Math.min(root.width, root.height) / 2)
        blur: root.shadowBlur
        offset: root.shadowOffset
        color: Appearance.liquidGlass.shadow
    }

    ShaderEffect {
        id: lensShader
        anchors.fill: parent
        visible: root.active
        smooth: true

        property variant sourceTex: root.effectiveSource
        property vector2d res: Qt.vector2d(width, height)
        property vector2d sourceSize: root.resolvedSourceSize
        property vector4d sourceUvRect: root.resolvedSourceUvRect
        property vector4d radii: root.cornerRadii
        property color tintColor: root.tintColor
        property color rimColor: root.rimColor
        property real refraction: root.refraction
        property real bezel: root.bezel
        property real curvature: root.curvature
        property real ior: root.ior
        property real chroma: root.chroma
        property real blur: root.blur
        property real specular: root.specular
        property real specularWidth: root.specularWidth
        property real lightAngle: root.lightAngle * Math.PI / 180.0
        property real invert: root.invert ? 1.0 : 0.0

        fragmentShader: Qt.resolvedUrl("shaders/liquid_glass_lens.frag.qsb")
    }
}
