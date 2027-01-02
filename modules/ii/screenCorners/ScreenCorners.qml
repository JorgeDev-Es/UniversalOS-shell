import qs
import UniversalOS.Libs
import UniversalOS.Libs.Widgets
import qs.services
import UniversalOS.Libs.Services
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland

Scope {
    id: screenCorners
    readonly property Toplevel activeWindow: ToplevelManager.activeToplevel

    property var actionForCorner: ({
        // Top-left opens the workspaces panel (Super+Tab); top-right opens notifications (Super+N).
        [RoundCorner.CornerEnum.TopLeft]: screen => {
            if (Config.options.island.enable ?? false) {
                TopPanelManager.toggle("workspaces", screen, false);
            } else {
                GlobalStates.workspacesHoverOpened = false;
                GlobalStates.overviewOpen = !GlobalStates.overviewOpen;
            }
        },
        [RoundCorner.CornerEnum.BottomLeft]: () => {
            const action = Config.options.sidebar.cornerOpen.bottomLeftAction;
            if (action === "specialHidden" || action === "specialScratchpad") {
                GlobalStates.overviewOpen = false;
                TopPanelManager.close();
            }
            GlobalStates.toggleState(action);
        },
        [RoundCorner.CornerEnum.TopRight]: screen => {
            if (IslandController.enabled) {
                TopPanelManager.toggle("notifications", screen, false);
            } else {
                GlobalStates.notificationCenterOpen = !GlobalStates.notificationCenterOpen;
            }
        },
        [RoundCorner.CornerEnum.BottomRight]: () => {
            const action = Config.options.sidebar.cornerOpen.bottomRightAction;
            if (action === "specialHidden" || action === "specialScratchpad") {
                GlobalStates.overviewOpen = false;
                TopPanelManager.close();
            }
            GlobalStates.toggleState(action);
        }
    })

    component CornerPanelWindow: PanelWindow {
        id: cornerPanelWindow
        property var brightnessMonitor: Brightness.getMonitorForScreen(screen)
        property bool fullscreen
        readonly property bool decorationVisible: (Config.options.appearance.fakeScreenRounding === 1 || (Config.options.appearance.fakeScreenRounding === 2 && !fullscreen))
        // An unmapped layer surface receives no pointer input, so the window stays mapped for the
        // corner gesture even with the rounding decoration off - only the decoration follows it.
        visible: cornerPanelWindow.decorationVisible || sidebarCornerOpenInteractionLoader.active
        property var corner

        exclusionMode: ExclusionMode.Ignore
        mask: Region {
            item: sidebarCornerOpenInteractionLoader.active ? sidebarCornerOpenInteractionLoader : null
        }
        WlrLayershell.namespace: "quickshell:screenCorners"
        WlrLayershell.layer: WlrLayer.Overlay
        color: "transparent"

        anchors {
            top: cornerWidget.isTopLeft || cornerWidget.isTopRight
            left: cornerWidget.isBottomLeft || cornerWidget.isTopLeft
            bottom: cornerWidget.isBottomLeft || cornerWidget.isBottomRight
            right: cornerWidget.isTopRight || cornerWidget.isBottomRight
        }
        margins {
            right: (Config.options.interactions.deadPixelWorkaround.enable && cornerPanelWindow.anchors.right) * -1
            bottom: (Config.options.interactions.deadPixelWorkaround.enable && cornerPanelWindow.anchors.bottom) * -1
        }

        implicitWidth: Math.max(cornerWidget.implicitWidth, sidebarCornerOpenInteractionLoader.implicitWidth)
        implicitHeight: Math.max(cornerWidget.implicitHeight, sidebarCornerOpenInteractionLoader.implicitHeight)

        RoundCorner {
            id: cornerWidget
            anchors.fill: parent
            visible: cornerPanelWindow.decorationVisible
            corner: cornerPanelWindow.corner
            rightVisualMargin: (Config.options.interactions.deadPixelWorkaround.enable && cornerPanelWindow.anchors.right) * 1
            bottomVisualMargin: (Config.options.interactions.deadPixelWorkaround.enable && cornerPanelWindow.anchors.bottom) * 1

            implicitSize: Appearance.rounding.screenRounding
        }

        // A sibling of the corner, not a child: an invisible parent takes no pointer input.
        Loader {
            id: sidebarCornerOpenInteractionLoader
            active: {
                if (!Config.options.sidebar.cornerOpen.enable) return false;
                if (cornerPanelWindow.fullscreen) return false;
                return true;
            }
            anchors {
                top: (cornerWidget.isTopLeft || cornerWidget.isTopRight) ? parent.top : undefined
                bottom: (cornerWidget.isBottomLeft || cornerWidget.isBottomRight) ? parent.bottom : undefined
                left: (cornerWidget.isLeft) ? parent.left : undefined
                right: (cornerWidget.isTopRight || cornerWidget.isBottomRight) ? parent.right : undefined
            }

            sourceComponent: FocusedScrollMouseArea {
                id: mouseArea
                implicitWidth: Config.options.sidebar.cornerOpen.cornerRegionWidth
                implicitHeight: Config.options.sidebar.cornerOpen.cornerRegionHeight
                hoverEnabled: true
                onPositionChanged: {
                    if (cornerWidget.isBottom) return;
                    if (!Config.options.sidebar.cornerOpen.clicklessCornerEnd || !Config.options.sidebar.cornerOpen.clickless) return;
                    const verticalOffset = Config.options.sidebar.cornerOpen.clicklessCornerVerticalOffset;
                    const correctX = (cornerWidget.isRight && mouseArea.mouseX >= mouseArea.width - 2) || (cornerWidget.isLeft && mouseArea.mouseX <= 2);
                    const correctY = (cornerWidget.isTop && mouseArea.mouseY > verticalOffset || cornerWidget.isBottom && mouseArea.mouseY < mouseArea.height - verticalOffset);
                    if (correctX && correctY)
                        screenCorners.actionForCorner[cornerPanelWindow.corner](cornerPanelWindow.screen);
                }
                onEntered: {
                    if (cornerWidget.isBottom) return;
                    if (Config.options.sidebar.cornerOpen.clickless)
                        screenCorners.actionForCorner[cornerPanelWindow.corner](cornerPanelWindow.screen);
                }
                onPressed: {
                    screenCorners.actionForCorner[cornerPanelWindow.corner](cornerPanelWindow.screen);
                }
                onScrollDown: {
                    if (!Config.options.sidebar.cornerOpen.valueScroll)
                        return;
                    if (cornerWidget.isLeft)
                        Brightness.decreaseBrightness()
                    else
                        Audio.decrementVolume()
                }
                onScrollUp: {
                    if (!Config.options.sidebar.cornerOpen.valueScroll)
                        return;
                    if (cornerWidget.isLeft)
                        Brightness.increaseBrightness()
                    else
                        Audio.incrementVolume()
                }
                onMovedAway: {
                    if (!Config.options.sidebar.cornerOpen.valueScroll)
                        return;
                    if (cornerWidget.isLeft)
                        GlobalStates.osdBrightnessOpen = false;
                    else
                        GlobalStates.osdVolumeOpen = false;
                }

                Loader {
                    active: Config.options.sidebar.cornerOpen.visualize
                    anchors.fill: parent
                    sourceComponent: Rectangle {
                        color: Appearance.colors.colPrimary
                    }
                }
            }
        }
    }

    Variants {
        model: Quickshell.screens

        Scope {
            id: monitorScope
            required property var modelData
            property HyprlandMonitor monitor: Hyprland.monitorFor(modelData)

            // Hide when fullscreen
            property list<HyprlandWorkspace> workspacesForMonitor: Hyprland.workspaces.values.filter(workspace => workspace.monitor && workspace.monitor.name == monitor.name)
            property var activeWorkspaceWithFullscreen: workspacesForMonitor.filter(workspace => ((workspace.toplevels.values.filter(window => window.wayland?.fullscreen)[0] != undefined) && workspace.active))[0]
            property bool fullscreen: activeWorkspaceWithFullscreen != undefined
            // A special workspace open on top of the fullscreen window should bring corners back,
            // same reasoning as the bar's layer fix: fullscreen only buries them when nothing else is above it.
            property var thisMonitorData: HyprlandData.monitors.find(m => m.name === monitor.name)
            property bool specialOpen: (thisMonitorData?.specialWorkspace?.name ?? "") !== ""

            CornerPanelWindow {
                screen: modelData
                corner: RoundCorner.CornerEnum.TopLeft
                fullscreen: monitorScope.fullscreen && !monitorScope.specialOpen
            }
            CornerPanelWindow {
                screen: modelData
                corner: RoundCorner.CornerEnum.TopRight
                fullscreen: monitorScope.fullscreen && !monitorScope.specialOpen
            }
            CornerPanelWindow {
                screen: modelData
                corner: RoundCorner.CornerEnum.BottomLeft
                fullscreen: monitorScope.fullscreen && !monitorScope.specialOpen
            }
            CornerPanelWindow {
                screen: modelData
                corner: RoundCorner.CornerEnum.BottomRight
                fullscreen: monitorScope.fullscreen && !monitorScope.specialOpen
            }
        }
    }
}