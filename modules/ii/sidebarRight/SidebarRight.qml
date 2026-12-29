import qs
import qs.services
import qs.modules.common
import QtQuick
import Quickshell
import Quickshell.Io

/**
 * Control Center shortcuts & IPC (Super + N).
 * The visual surface is rendered directly inside the unified morphing top bar
 * (IslandContent.qml -> panel "control"), so the top bar transforms smoothly into
 * the top-right Control Center with live Liquid Glass refraction.
 */
Scope {
    id: root

    IpcHandler {
        target: "sidebarRight"

        function toggle(): void {
            TopPanelManager.toggle("control", null, false);
        }

        function close(): void {
            if (TopPanelManager.activePanel === "control")
                TopPanelManager.close();
            else
                GlobalStates.sidebarRightOpen = false;
        }

        function open(): void {
            TopPanelManager.open("control", null, true, false);
        }

        function openSound(): void {
            GlobalStates.sidebarRightSection = "showAudioOutputDialog";
            TopPanelManager.open("control", null, true, false);
        }
    }

    CompositorGlobalShortcut {
        name: "sidebarRightToggle"
        description: "Toggles right sidebar on press"
        onPressed: TopPanelManager.toggle("control", null, false)
    }
    CompositorGlobalShortcut {
        name: "sidebarRightOpen"
        description: "Opens right sidebar on press"
        onPressed: TopPanelManager.open("control", null, true, false)
    }
    CompositorGlobalShortcut {
        name: "sidebarRightClose"
        description: "Closes right sidebar on press"
        onPressed: {
            if (TopPanelManager.activePanel === "control")
                TopPanelManager.close();
            else
                GlobalStates.sidebarRightOpen = false;
        }
    }
}
