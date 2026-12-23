import QtQuick
import qs.modules.common

QuickToggleModel {
    name: Translation.tr("Glass Tone")
    statusText: {
        const tone = Config.options.appearance.liquidGlassTone;
        if (tone === "light")
            return Translation.tr("Light");
        if (tone === "dark")
            return Translation.tr("Dark");
        return Appearance.liquidGlass.isDark ? Translation.tr("Auto (Dark)") : Translation.tr("Auto (Light)");
    }

    toggled: !Appearance.liquidGlass.isDark
    icon: Appearance.liquidGlass.isDark ? "dark_mode" : "light_mode"
    available: Appearance.liquidGlass.enabled

    mainAction: () => {
        Config.options.appearance.liquidGlassTone = Appearance.liquidGlass.isDark ? "light" : "dark";
    }

    altAction: () => {
        Config.options.appearance.liquidGlassTone = "auto";
    }

    tooltipText: Translation.tr("Liquid Glass Tone (right-click for Auto)")
}
