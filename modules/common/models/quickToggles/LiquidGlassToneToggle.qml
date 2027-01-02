import QtQuick
import qs.services
import UniversalOS.Libs.Services
import UniversalOS.Libs

QuickToggleModel {
    name: Translation.tr("Liquid Glass")
    statusText: {
        const mode = (Appearance.liquidGlass.mode || "clear");
        const modeLabel = mode.charAt(0).toUpperCase() + mode.slice(1);
        const tone = Config.options.appearance.liquidGlassTone;
        const toneLabel = tone === "dark"
            ? Translation.tr("Dark")
            : (tone === "auto"
                ? (Appearance.liquidGlass.isDark ? Translation.tr("Auto Dark") : Translation.tr("Auto Light"))
                : Translation.tr("Light"));
        return `${toneLabel} · ${modeLabel}`;
    }

    toggled: !Appearance.liquidGlass.isDark
    icon: Appearance.liquidGlass.isDark ? "dark_mode" : "light_mode"
    available: Appearance.liquidGlass.enabled

    // Left click: switch between Editorial Light and Editorial Dark
    mainAction: () => {
        Config.options.appearance.liquidGlassTone = Appearance.liquidGlass.isDark ? "light" : "dark";
    }

    // Right click: cycle optical shader mode (Clear -> Bezel -> Frosted -> Tinted)
    altAction: () => {
        const modes = ["clear", "bezel", "frosted", "tinted"];
        const cur = Config.options.appearance.liquidGlassMode || "clear";
        const next = modes[(modes.indexOf(cur) + 1) % modes.length];
        Config.options.appearance.liquidGlassMode = next;
    }

    tooltipText: Translation.tr("Left-click: Light/Dark Glass · Right-click: Clear / Bezel / Frosted / Tinted")
}
