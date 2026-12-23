import QtQuick
import QtQuick.Effects
import qs.modules.common

/**
 * Floating Liquid Glass surface (gentpan/liquidglass optical model):
 *  - Without a backdropSource: analytical rounded-box SDF GPU shader with Snell's-law
 *    squircle dome bezel profile, prismatic R/G/B edge dispersion, two-tier directional
 *    specular rim (crisp + 5x glow) with far-side counter-reflection, and Hyprland-safe
 *    interior alpha so compositor blur stays continuous.
 *  - With a backdropSource or backdropEffect: true pixel-bending Snell's-law refraction
 *    + RGB chromatic dispersion of the live backdrop behind the surface.
 */
Item {
    id: root

    property color color: Appearance.colors.colPanelFrost
    property real radius: Appearance.liquidGlass.panelRadius
    property vector4d cornerRadii: Qt.vector4d(radius, radius, radius, radius)
    property vector4d freeEdges: Qt.vector4d(1, 1, 1, 1)

    // Optical preset from Appearance.liquidGlass (panelOptics, rodOptics, pillOptics, ...)
    property var optics: Appearance.liquidGlass.panelOptics
    property real rimWidth: optics?.specularWidth ?? 2.0
    property real lensStrength: 1.0
    property real refraction: optics?.refraction ?? 24
    property real bezel: optics?.bezel ?? 0.35
    property real curvature: optics?.curvature ?? 4.0
    property real ior: optics?.ior ?? 1.5
    property real chroma: optics?.chroma ?? 0.12
    property real blur: optics?.blur ?? 2.0
    property real specular: optics?.specular ?? 0.52
    property real lightAngle: optics?.lightAngle ?? -120.0

    // Optional live backdrop for true pixel-bending refraction (e.g. LockSurface wallpaper)
    property Item backdropSource: null
    property ShaderEffectSource backdropEffect: null
    property bool backdropLive: false
    property real backdropSync: 0

    property bool interactive: true
    property bool shadowEnabled: true
    property real shadowBlur: 28
    property vector2d shadowOffset: Qt.vector2d(0, 10)
    property color rimColor: Appearance.liquidGlass.rimPrimary
    property color chromaColor: Appearance.liquidGlass.rimSecondary
    property color counterColor: Appearance.liquidGlass.rimCounter
    property color depthColor: Appearance.liquidGlass.tintBottom

    readonly property bool glassEnabled: Appearance.liquidGlass.enabled
    readonly property bool hasBackdropRefraction: root.glassEnabled && (root.backdropSource !== null || root.backdropEffect !== null)
    property real lightX: 0.22
    property real lightY: 0.10

    Behavior on lightX {
        NumberAnimation {
            duration: 240
            easing.type: Easing.OutCubic
        }
    }
    Behavior on lightY {
        NumberAnimation {
            duration: 240
            easing.type: Easing.OutCubic
        }
    }

    HoverHandler {
        enabled: root.interactive && root.glassEnabled
        onPointChanged: {
            if (hovered && root.width > 1 && root.height > 1) {
                root.lightX = Math.max(0.0, Math.min(1.0, point.position.x / root.width));
                root.lightY = Math.max(0.0, Math.min(1.0, point.position.y / root.height));
            }
        }
        onHoveredChanged: {
            if (!hovered) {
                root.lightX = 0.22;
                root.lightY = 0.10;
            }
        }
    }

    RectangularShadow {
        anchors.fill: parent
        visible: root.shadowEnabled && root.glassEnabled && !root.hasBackdropRefraction && root.width > 4 && root.height > 4
        radius: Math.min(root.radius, Math.min(root.width, root.height) / 2)
        blur: root.shadowBlur
        offset: root.shadowOffset
        color: Appearance.liquidGlass.shadow
    }

    // True pixel-bending refraction when a backdrop item/source is supplied
    LiquidGlassLens {
        anchors.fill: parent
        visible: root.hasBackdropRefraction
        sourceItem: root.backdropSource
        sourceEffect: root.backdropEffect
        live: root.backdropLive
        syncKey: root.backdropSync
        optics: root.optics
        refraction: root.refraction
        bezel: root.bezel
        curvature: root.curvature
        ior: root.ior
        chroma: root.chroma
        blur: root.blur
        specular: root.specular * root.lensStrength
        specularWidth: root.rimWidth
        lightAngle: root.lightAngle
        radius: root.radius
        cornerRadii: root.cornerRadii
        tintColor: root.color
        rimColor: root.rimColor
        shadowEnabled: root.shadowEnabled
        shadowBlur: root.shadowBlur
        shadowOffset: root.shadowOffset
    }

    // Compositor-blur optical glass surface (Hyprland live blur behind translucent body)
    ShaderEffect {
        id: shader
        anchors.fill: parent
        visible: root.glassEnabled && !root.hasBackdropRefraction && root.width > 0 && root.height > 0

        property vector2d res: Qt.vector2d(width, height)
        property vector4d radii: root.cornerRadii
        property vector4d freeEdges: root.freeEdges
        property color bodyColor: root.color
        property color rimColor: root.rimColor
        property color chromaColor: root.chromaColor
        property color counterColor: root.counterColor
        property color depthColor: root.depthColor
        property vector2d lightPos: Qt.vector2d(root.lightX, root.lightY)
        property real rimWidth: root.rimWidth
        property real lensStrength: root.lensStrength
        property real bezel: root.bezel
        property real curvature: root.curvature
        property real ior: root.ior
        property real chroma: root.chroma
        property real specular: root.specular
        property real lightAngle: root.lightAngle * Math.PI / 180.0

        fragmentShader: Qt.resolvedUrl("shaders/liquid_glass.frag.qsb")
    }

    Rectangle {
        anchors.fill: parent
        visible: !root.glassEnabled
        radius: Math.min(root.radius, Math.min(root.width, root.height) / 2)
        color: root.color
    }
}
