pragma ComponentBehavior: Bound
import qs
import qs.services
import UniversalOS.Libs.Services
import UniversalOS.Libs
import UniversalOS.Libs.Widgets
import UniversalOS.Libs.Functions
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import UniversalOS.LiquidGlass 1.0
import "SwitcherCaption.js" as SwitcherCaption

/**
 * The workspace overview (Super+Tab): the notch grown wide, docked into the top edge, holding one
 * card per workspace in use plus the next free one. It opens on the notch's own spring, from the
 * closed notch's size. Windows are live previews (OverviewWindow) drawn over the cards so a drag
 * can cross from one card to another.
 */
Item {
    id: root
    required property var screen
    property bool embedded: false
    readonly property HyprlandMonitor monitor: Hyprland.monitorFor(screen)
    // Clamp to avoid lock-screen temp workspace (2147483647 - N) leaking into UI
    readonly property int effectiveActiveWorkspaceId: Math.max(1, Math.min(100, monitor?.activeWorkspace?.id ?? 1))
    property var windows: HyprlandData.windowList
    property var windowByAddress: HyprlandData.windowByAddress
    property var monitorData: HyprlandData.monitors.find(m => m.id === root.monitor?.id)

    // The workspaces in use (a window on it, or shown on a monitor), then the lowest free number.
    readonly property var workspaceIds: {
        const used = new Set([root.effectiveActiveWorkspaceId]);
        for (const m of HyprlandData.monitors) {
            const id = m.activeWorkspace?.id ?? -1;
            if (id >= 1 && id <= 100)
                used.add(id);
        }
        for (const w of root.windows) {
            const id = w.workspace?.id ?? -1;
            if (id >= 1 && id <= 100)
                used.add(id);
        }
        let free = 1;
        while (used.has(free))
            free++;
        if (free <= 100)
            used.add(free);
        return Array.from(used).sort((a, b) => a - b);
    }

    // Special workspaces shown under the main row only when they hold windows.
    readonly property var scratchpadWindows: root.windows.filter(w => w.mapped !== false && w.workspace?.name === "special:special")
    readonly property var hiddenWindows: root.windows.filter(w => w.mapped !== false && w.workspace?.name === "special:universalos-hidden")
    readonly property var specialWorkspaces: {
        const list = [];
        if (root.scratchpadWindows.length > 0) {
            list.push({
                key: "scratchpad",
                wsName: "special:special",
                toggleName: "special",
                label: "Scratchpad",
                icon: "layers",
                windows: root.scratchpadWindows
            });
        }
        if (root.hiddenWindows.length > 0) {
            list.push({
                key: "hidden",
                wsName: "special:universalos-hidden",
                toggleName: "universalos-hidden",
                label: "Hidden",
                icon: "move_to_inbox",
                windows: root.hiddenWindows
            });
        }
        return list;
    }
    readonly property bool hasSpecialWorkspaces: root.specialWorkspaces.length > 0
    readonly property string activeSpecialWorkspaceName: root.monitorData?.specialWorkspace?.name ?? ""

    // Layout, in the notch's terms: the 34 px strip on top, then the cards. The sheet is as wide as
    // the cards need, and the cards shrink to fit the screen.
    readonly property real stripHeight: 34
    readonly property real sidePadding: 28
    readonly property real cardGap: 12
    readonly property real numeralHeight: 18
    readonly property real numeralGap: 4
    readonly property real bottomPadding: 24
    readonly property real specialSectionGap: root.hasSpecialWorkspaces ? 16 : 0
    readonly property real specialHeaderHeight: 18
    readonly property real fillet: Appearance.liquidGlass.enabled ? 0 : 6
    readonly property real openRadius: Appearance.liquidGlass.enabled ? 30 : 24
    readonly property int count: Math.max(root.workspaceIds.length, root.specialWorkspaces.length)
    readonly property real maxCardWidth: 224
    readonly property real minCardWidth: 64
    readonly property real screenWidth: root.screen?.width ?? 1920
    property real workspaceImplicitWidth: Math.max(root.minCardWidth, Math.min(root.maxCardWidth,
        (root.screenWidth - 2 * root.fillet - 2 * root.sidePadding - (root.count - 1) * root.cardGap - 16) / root.count))

    // The monitor's work area (what a maximised window fills), in the card's proportions.
    readonly property var reserved: root.monitorData?.reserved ?? [0, 0, 0, 0]
    readonly property bool rotated: root.monitorData?.transform % 2 === 1
    readonly property real workWidth: (rotated ? monitor.height : monitor.width) - reserved[0] - reserved[2]
    readonly property real workHeight: (rotated ? monitor.width : monitor.height) - reserved[1] - reserved[3]
    // Card pixels per work-area pixel, as OverviewWindow reads `scale` (it sizes a tile from the
    // window's own size).
    property real scale: root.workspaceImplicitWidth * monitor.scale / root.workWidth
    property real workspaceImplicitHeight: root.workHeight * root.scale / monitor.scale

    // Alt+Tab: the same sheet, a choice ring on one window and its title under the cards. Set by Overview.qml.
    property bool switching: false
    property string choiceAddress: ""
    // The caption's room stays once it has been shown, so the sheet does not change height while it shrinks back
    // (switching is already off by then); reopen() and a new switching run set it again.
    property bool captioned: false
    onSwitchingChanged: if (root.switching) root.captioned = true
    readonly property real captionHeight: root.captioned ? 10 + 18 : 0
    property string choiceCaption: ""
    property rect ringRect: Qt.rect(0, 0, 0, 0)
    readonly property var choiceData: root.windowByAddress[root.choiceAddress] ?? null
    onChoiceDataChanged: {
        if (!root.choiceData)
            return;
        const cls = root.choiceData.class ?? "";
        const e = DesktopEntries.byId(cls) ?? DesktopEntries.heuristicLookup(cls);
        root.choiceCaption = SwitcherCaption.caption(root.choiceData.title, cls, e?.name ?? "");
    }

    property int draggingFromWorkspace: -1
    property int draggingTargetWorkspace: -1
    property string draggingFromSpecial: ""
    property string draggingTargetSpecial: ""
    property int windowZ: 1
    property int windowDraggingZ: 99999

    readonly property real cardsWidth: root.count * root.workspaceImplicitWidth + (root.count - 1) * root.cardGap
    readonly property real specialCardsWidth: root.specialWorkspaces.length > 0
        ? (root.specialWorkspaces.length * root.workspaceImplicitWidth + (root.specialWorkspaces.length - 1) * root.cardGap)
        : 0
    readonly property real cardsTop: root.stripHeight + 10 + root.numeralHeight + root.numeralGap
    readonly property real specialSectionHeight: root.hasSpecialWorkspaces
        ? (root.specialSectionGap + root.specialHeaderHeight + root.numeralGap + root.workspaceImplicitHeight)
        : 0
    readonly property real fullWidth: root.cardsWidth + 2 * root.sidePadding
    readonly property real fullHeight: root.cardsTop + root.workspaceImplicitHeight + root.specialSectionHeight + root.captionHeight + root.bottomPadding

    // 0 is the closed notch, 1 the open sheet. The notch's open spring (IslandContent.qml
    // geometryCurve), so the sheet grows out of the notch and settles the way its own sheets do.
    property real openness: 0
    // Closing runs the opening backwards, on the notch's own close (IslandContent: 450 ms,
    // emphasizedDecel, no overshoot), so the sheet goes back into the notch it came out of.
    property bool closing: false
    // set by Overview.qml once the notch is drawn again under the closed sheet
    property bool bodyHidden: false
    signal closed()
    function close() {
        root.closing = true;
        root.openness = 0;
    }
    function reopen() {
        root.captioned = root.switching;
        root.closing = false;
        root.openness = 1;
    }
    Behavior on openness {
        enabled: !root.embedded
        NumberAnimation {
            id: openAnimation
            duration: root.closing ? 450 : Appearance.animationCurves.expressiveDefaultSpatialDuration
            easing.type: Easing.BezierSpline
            easing.bezierCurve: root.closing ? Appearance.animationCurves.emphasizedDecel : Appearance.animationCurves.expressiveDefaultSpatial
            onRunningChanged: if (!running && root.closing && root.openness === 0) root.closed()
        }
    }
    Component.onCompleted: {
        root.captioned = root.switching;
        root.openness = 1;
    }

    readonly property var closedGeometry: IslandController.geometryFor("idle")

    implicitWidth: root.embedded ? root.fullWidth : (root.fullWidth + 2 * root.fillet)
    implicitHeight: root.embedded ? root.fullHeight : (root.fullHeight + IslandController.effectiveTopMargin)

    // Auto-close when opened via hover and the pointer leaves the overview card (standalone mode only).
    property bool pointerSeen: false
    Timer {
        id: overviewHoverCloseTimer
        interval: 160
        repeat: false
        onTriggered: {
            if (!root.embedded && GlobalStates.workspacesHoverOpened && !overviewHover.hovered && !root.closing && root.openness >= 0.95) {
                GlobalStates.workspacesHoverOpened = false;
                GlobalStates.overviewOpen = false;
            }
        }
    }
    HoverHandler {
        id: overviewHover
        enabled: !root.embedded
        onHoveredChanged: {
            if (hovered) {
                root.pointerSeen = true;
                overviewHoverCloseTimer.stop();
            } else if (root.pointerSeen && root.openness >= 0.95 && GlobalStates.workspacesHoverOpened) {
                overviewHoverCloseTimer.restart();
            }
        }
    }

    Item {
        id: sheet
        visible: !root.bodyHidden
        anchors.top: parent.top
        anchors.topMargin: root.embedded ? 0 : IslandController.effectiveTopMargin
        anchors.left: parent.left
        width: root.embedded ? root.fullWidth : (root.closedGeometry.w + (root.fullWidth - root.closedGeometry.w) * root.openness)
        height: root.embedded ? root.fullHeight : (root.closedGeometry.h + (root.fullHeight - root.closedGeometry.h) * root.openness)

        DockedRect {
            anchors.fill: parent
            visible: !root.embedded && !root.bodyHidden
            floating: Appearance.liquidGlass.enabled
            useCompositorPlugin: !root.embedded && Appearance.liquidGlass.enabled && root.visible && !root.bodyHidden && sheet.width > 1 && sheet.height > 1
            compositorId: "shell:overview"
            compositorMonitor: root.screen?.name ?? ""
            compositorX: (root.monitorData?.x ?? 0) + Math.max(Config.options.island.topMargin, 8)
            compositorY: (root.monitorData?.y ?? 0) + IslandController.effectiveTopMargin
            edge: "top"
            cornerRadius: root.closedGeometry.r + (root.openRadius - root.closedGeometry.r) * root.openness
            fillet: root.fillet
            color: IslandController.bodyColor
        }

        // Content is laid out at its final size and fades in as the sheet passes half way. It is cut
        // to the sheet only while the sheet grows, so a dragged tile is never cut afterwards.
        Item {
            id: viewport
            anchors.fill: parent
            clip: !root.embedded && openAnimation.running

            Item {
                id: contents
                anchors.left: parent.left
                width: root.fullWidth
                height: root.fullHeight
                opacity: root.embedded ? 1 : Math.max(0, Math.min(1, (root.openness - 0.4) / 0.4))

                MaterialSymbol {
                    visible: !root.embedded
                    anchors.left: parent.left
                    anchors.leftMargin: 22
                    y: (root.stripHeight - height) / 2
                    text: "grid_view"
                    iconSize: 16
                    color: Appearance.colors.colSubtext
                }

                Row { // Workspaces
                    id: workspaceRow
                    x: root.sidePadding
                    y: root.stripHeight + 10
                    spacing: root.cardGap

                    Repeater {
                        model: ScriptModel {
                            values: root.workspaceIds
                        }
                        delegate: Column {
                            id: column
                            required property int modelData
                            readonly property bool current: column.modelData === root.effectiveActiveWorkspaceId
                            spacing: root.numeralGap

                            StyledText { // Numeral, with a dot on the current workspace
                                height: root.numeralHeight
                                text: column.modelData
                                font.family: Appearance.font.family.numbers
                                font.pixelSize: 15
                                color: column.current ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                                Rectangle {
                                    visible: column.current
                                    anchors.left: parent.right
                                    anchors.leftMargin: 6
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 4
                                    height: 4
                                    radius: 2
                                    color: Appearance.colors.colPrimary
                                }
                            }

                            Item { // Workspace
                                id: workspace
                                property int workspaceValue: column.modelData
                                property bool hoveredWhileDragging: false

                                implicitWidth: root.workspaceImplicitWidth
                                implicitHeight: root.workspaceImplicitHeight

                                readonly property real cardRadius: 4

                                LiquidGlassSurface {
                                    anchors.fill: parent
                                    visible: Appearance.liquidGlass.enabled
                                    mode: "bezel"
                                    darkMode: Appearance.liquidGlass.isDark
                                    surfaceColor: Appearance.liquidGlass.surfaceColor
                                    prismColor: Appearance.liquidGlass.prismColor
                                    prismStrength: Appearance.liquidGlass.prismStrength
                                    minCompositorAlpha: 0.06
                                    glassAlpha: Appearance.liquidGlass.isDark ? 0.14 : 0.18
                                    bevel: 42.0
                                    bezelDepth: 18.0
                                    bezelBend: 11.0
                                    bezelZoom: 1.06
                                    bezelSplit: 0.25
                                    bezelShine: Appearance.liquidGlass.isDark ? 0.78 : 0.68
                                    rim: Appearance.liquidGlass.isDark ? 0.78 : 0.70
                                    inner: Appearance.liquidGlass.isDark ? 0.14 : 0.09
                                    topRefl: Appearance.liquidGlass.isDark ? 0.24 : 0.18
                                    radius: workspace.cardRadius
                                    color: workspace.hoveredWhileDragging ? Appearance.liquidGlass.pillFillHover : Appearance.colors.colPanelFrost
                                    borderWidth: 0
                                    borderAlpha: 0
                                    outlineAlpha: Appearance.liquidGlass.isDark ? 0.16 : 0.08
                                    shadowEnabled: false
                                    interactive: true
                                    hoverWobble: false
                                    dropletEnabled: false
                                }

                                Rectangle {
                                    anchors.fill: parent
                                    visible: !Appearance.liquidGlass.enabled || workspace.hoveredWhileDragging
                                    radius: workspace.cardRadius
                                    color: Appearance.liquidGlass.enabled
                                        ? "transparent"
                                        : (workspace.hoveredWhileDragging ? Appearance.m3colors.m3surfaceContainerHigh : Appearance.m3colors.m3surfaceContainerLow)
                                    border.width: workspace.hoveredWhileDragging ? 2 : 0
                                    border.color: workspace.hoveredWhileDragging ? Appearance.colors.colSecondary : "transparent"
                                }

                                MouseArea {
                                    id: workspaceArea
                                    anchors.fill: parent
                                    acceptedButtons: Qt.LeftButton
                                    onPressed: {
                                        if (root.draggingTargetWorkspace === -1 && root.draggingTargetSpecial.length === 0) {
                                            GlobalStates.overviewOpen = false
                                            TopPanelManager.close()
                                            Hyprland.dispatch(`hl.dsp.focus({ workspace = ${workspace.workspaceValue} })`)
                                        }
                                    }
                                }

                                DropArea {
                                    anchors.fill: parent
                                    onEntered: {
                                        root.draggingTargetSpecial = ""
                                        root.draggingTargetWorkspace = workspace.workspaceValue
                                        if (root.draggingFromSpecial.length === 0 && root.draggingFromWorkspace == root.draggingTargetWorkspace) return;
                                        workspace.hoveredWhileDragging = true
                                    }
                                    onExited: {
                                        workspace.hoveredWhileDragging = false
                                        if (root.draggingTargetWorkspace == workspace.workspaceValue) root.draggingTargetWorkspace = -1
                                    }
                                }
                            }
                        }
                    }
                }

                Item { // Windows, over the cards
                    id: windowSpace
                    z: root.draggingFromSpecial.length > 0 ? 5 : 10
                    x: workspaceRow.x
                    y: workspaceRow.y + root.numeralHeight + root.numeralGap
                    width: root.cardsWidth
                    height: root.workspaceImplicitHeight

                    Repeater { // Window repeater
                        model: ScriptModel {
                            values: {
                                return ToplevelManager.toplevels.values.filter((toplevel) => {
                                    const address = `0x${toplevel.HyprlandToplevel?.address}`
                                    var win = root.windowByAddress[address]
                                    return root.workspaceIds.includes(win?.workspace?.id)
                                })
                            }
                        }
                        delegate: OverviewWindow {
                            id: window
                            required property var modelData
                            property int monitorId: windowData?.monitor
                            property var monitor: HyprlandData.monitors.find(m => m.id == monitorId)
                            property var address: `0x${modelData.HyprlandToplevel.address}`
                            toplevel: modelData
                            sheetSettled: !openAnimation.running && !root.closing
                            monitorData: this.monitor
                            scale: root.scale
                            widgetMonitor: HyprlandData.monitors.find(m => m.id == root.monitor.id)
                            windowData: root.windowByAddress[address]

                            // Offset on the canvas
                            xOffset: (root.workspaceImplicitWidth + root.cardGap) * root.workspaceIds.indexOf(windowData?.workspace.id)
                            yOffset: 0
                            property real xWithinWorkspaceWidget: Math.max((windowData?.at[0] - (monitor?.x ?? 0) - monitorData?.reserved[0]) * root.scale, 0)
                            property real yWithinWorkspaceWidget: Math.max((windowData?.at[1] - (monitor?.y ?? 0) - monitorData?.reserved[1]) * root.scale, 0)

                            readonly property bool chosen: root.switching && window.address === root.choiceAddress
                            Binding {
                                target: root
                                property: "ringRect"
                                value: Qt.rect(window.x, window.y, window.width, window.height)
                                when: window.chosen
                            }

                            readonly property real tileRadius: Math.min(Appearance.rounding.verysmall, Math.min(targetWindowWidth, targetWindowHeight) / 4)
                            topLeftRadius: tileRadius
                            topRightRadius: tileRadius
                            bottomLeftRadius: tileRadius
                            bottomRightRadius: tileRadius

                            Timer {
                                id: updateWindowPosition
                                interval: Config.options.hacks.arbitraryRaceConditionDelay
                                repeat: false
                                running: false
                                onTriggered: {
                                    window.x = Math.round(xWithinWorkspaceWidget + xOffset)
                                    window.y = Math.round(yWithinWorkspaceWidget + yOffset)
                                }
                            }

                            z: Drag.active ? root.windowDraggingZ : (root.windowZ + windowData?.floating + windowData?.fullscreen * 2)
                            Drag.hotSpot.x: width / 2
                            Drag.hotSpot.y: height / 2
                            MouseArea {
                                id: dragArea
                                anchors.fill: parent
                                hoverEnabled: true
                                onEntered: hovered = true // For hover color change
                                onExited: hovered = false // For hover color change
                                acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                                drag.target: parent
                                onPressed: (mouse) => {
                                    root.draggingFromWorkspace = windowData?.workspace.id
                                    window.pressed = true
                                    window.Drag.active = true
                                    window.Drag.source = window
                                    window.Drag.hotSpot.x = mouse.x
                                    window.Drag.hotSpot.y = mouse.y
                                }
                                onReleased: {
                                    const targetWorkspace = root.draggingTargetWorkspace
                                    const targetSpecial = root.draggingTargetSpecial
                                    window.pressed = false
                                    window.Drag.active = false
                                    root.draggingFromWorkspace = -1
                                    if (targetSpecial.length > 0) {
                                        root.draggingTargetSpecial = ""
                                        if (targetSpecial === "special:universalos-hidden")
                                            Quickshell.execDetached(["hyprctl", "universalosgrip", "hide", window.windowData?.address ?? ""])
                                        else
                                            Hyprland.dispatch(`hl.dsp.window.move({ workspace = "${targetSpecial}", follow = false, window = "address:${window.windowData?.address}" })`)
                                    } else if (targetWorkspace !== -1 && targetWorkspace !== windowData?.workspace.id) {
                                        Hyprland.dispatch(`hl.dsp.window.move({ workspace = ${targetWorkspace}, follow = false, window = "address:${window.windowData?.address}" })`)
                                    }
                                    else {
                                        if (!window.windowData.floating) {
                                            updateWindowPosition.restart()
                                            return
                                        }
                                        const percentageX = (window.x - xOffset) / root.workspaceImplicitWidth
                                        const percentageY = (window.y - yOffset) / root.workspaceImplicitHeight
                                        Hyprland.dispatch(`hl.dsp.window.move({ x = "${percentageX * root.screen.width}", y = "${percentageY * root.screen.height}", window = "address:${window.windowData?.address}" })`)
                                    }
                                }
                                onClicked: (event) => {
                                    if (!windowData) return;

                                    if (event.button === Qt.LeftButton) {
                                        GlobalStates.overviewOpen = false
                                        Hyprland.dispatch(`hl.dsp.focus({ window = "address:${windowData.address}" })`)
                                        event.accepted = true
                                    } else if (event.button === Qt.MiddleButton) {
                                        Hyprland.dispatch(`hl.dsp.window.close({ window = "address:${windowData.address}" })`)
                                        event.accepted = true
                                    }
                                }

                                StyledToolTip {
                                    extraVisibleCondition: false
                                    alternativeVisibleCondition: dragArea.containsMouse && !window.Drag.active
                                    text: windowData?.title ?? ""
                                }
                            }
                        }
                    }

                    Rectangle { // The choice ring (Alt+Tab): the kit's focus ring, off the tile by its gap
                        visible: root.switching && root.choiceData !== null
                        x: root.ringRect.x - Tacit.state.focusGap
                        y: root.ringRect.y - Tacit.state.focusGap
                        width: root.ringRect.width + 2 * Tacit.state.focusGap
                        height: root.ringRect.height + 2 * Tacit.state.focusGap
                        radius: Math.min(Tacit.radius.row, Math.min(root.ringRect.width, root.ringRect.height) / 4) + Tacit.state.focusGap
                        color: "transparent"
                        border.width: Tacit.state.focusRing
                        border.color: Tacit.accent
                        z: root.windowDraggingZ + 1
                        Behavior on x { animation: Appearance.animation.elementMoveEnter.numberAnimation.createObject(this) }
                        Behavior on y { animation: Appearance.animation.elementMoveEnter.numberAnimation.createObject(this) }
                        Behavior on width { animation: Appearance.animation.elementMoveEnter.numberAnimation.createObject(this) }
                        Behavior on height { animation: Appearance.animation.elementMoveEnter.numberAnimation.createObject(this) }
                    }
                }

                Row { // Special workspaces (Scratchpad / Hidden) shown only when populated
                    id: specialRow
                    visible: root.hasSpecialWorkspaces
                    x: root.sidePadding
                    y: windowSpace.y + root.workspaceImplicitHeight + root.specialSectionGap
                    spacing: root.cardGap

                    Repeater {
                        model: ScriptModel {
                            values: root.specialWorkspaces
                        }
                        delegate: Column {
                            id: specCol
                            required property var modelData
                            readonly property bool current: root.activeSpecialWorkspaceName === specCol.modelData.wsName
                            spacing: root.numeralGap

                            Row {
                                height: root.specialHeaderHeight
                                spacing: 6

                                MaterialSymbol {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: specCol.modelData.icon
                                    iconSize: 14
                                    color: specCol.current ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                                }

                                StyledText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: specCol.modelData.label
                                    font.family: Appearance.font.family.main
                                    font.pixelSize: 13
                                    font.weight: Font.Medium
                                    color: specCol.current ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                                }

                                StyledText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: specCol.modelData.windows.length
                                    font.family: Appearance.font.family.numbers
                                    font.pixelSize: 12
                                    color: Tacit.inkMeta
                                }

                                Rectangle {
                                    visible: specCol.current
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 4
                                    height: 4
                                    radius: 2
                                    color: Appearance.colors.colPrimary
                                }
                            }

                            Item {
                                id: specCard
                                property string wsName: specCol.modelData.wsName
                                property string toggleName: specCol.modelData.toggleName
                                property bool hoveredWhileDragging: false

                                implicitWidth: root.workspaceImplicitWidth
                                implicitHeight: root.workspaceImplicitHeight

                                readonly property real cardRadius: 4

                                LiquidGlassSurface {
                                    anchors.fill: parent
                                    visible: Appearance.liquidGlass.enabled
                                    mode: "bezel"
                                    darkMode: Appearance.liquidGlass.isDark
                                    surfaceColor: Appearance.liquidGlass.surfaceColor
                                    prismColor: Appearance.liquidGlass.prismColor
                                    prismStrength: Appearance.liquidGlass.prismStrength
                                    minCompositorAlpha: 0.06
                                    glassAlpha: Appearance.liquidGlass.isDark ? 0.14 : 0.18
                                    bevel: 42.0
                                    bezelDepth: 18.0
                                    bezelBend: 11.0
                                    bezelZoom: 1.06
                                    bezelSplit: 0.25
                                    bezelShine: Appearance.liquidGlass.isDark ? 0.78 : 0.68
                                    rim: Appearance.liquidGlass.isDark ? 0.78 : 0.70
                                    inner: Appearance.liquidGlass.isDark ? 0.14 : 0.09
                                    topRefl: Appearance.liquidGlass.isDark ? 0.24 : 0.18
                                    radius: specCard.cardRadius
                                    color: specCard.hoveredWhileDragging ? Appearance.liquidGlass.pillFillHover : Appearance.colors.colPanelFrost
                                    borderWidth: 0
                                    borderAlpha: 0
                                    outlineAlpha: Appearance.liquidGlass.isDark ? 0.16 : 0.08
                                    shadowEnabled: false
                                    interactive: true
                                    hoverWobble: false
                                    dropletEnabled: false
                                }

                                Rectangle {
                                    anchors.fill: parent
                                    visible: !Appearance.liquidGlass.enabled || specCard.hoveredWhileDragging
                                    radius: specCard.cardRadius
                                    color: Appearance.liquidGlass.enabled
                                        ? "transparent"
                                        : (specCard.hoveredWhileDragging ? Appearance.m3colors.m3surfaceContainerHigh : Appearance.m3colors.m3surfaceContainerLow)
                                    border.width: specCard.hoveredWhileDragging ? 2 : 0
                                    border.color: specCard.hoveredWhileDragging ? Appearance.colors.colSecondary : "transparent"
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    acceptedButtons: Qt.LeftButton
                                    onPressed: {
                                        if (root.draggingTargetWorkspace === -1 && root.draggingTargetSpecial.length === 0) {
                                            GlobalStates.overviewOpen = false
                                            TopPanelManager.close()
                                            Hyprland.dispatch(`hl.dsp.workspace.toggle_special("${specCard.toggleName}")`)
                                        }
                                    }
                                }

                                DropArea {
                                    anchors.fill: parent
                                    onEntered: {
                                        root.draggingTargetWorkspace = -1
                                        root.draggingTargetSpecial = specCard.wsName
                                        if (root.draggingFromSpecial === specCard.wsName) return;
                                        specCard.hoveredWhileDragging = true
                                    }
                                    onExited: {
                                        specCard.hoveredWhileDragging = false
                                        if (root.draggingTargetSpecial === specCard.wsName) root.draggingTargetSpecial = ""
                                    }
                                }
                            }
                        }
                    }
                }

                Item { // Windows inside Scratchpad / Hidden cards
                    id: specialWindowSpace
                    visible: root.hasSpecialWorkspaces
                    z: root.draggingFromSpecial.length > 0 ? 10 : 5
                    x: specialRow.x
                    y: specialRow.y + root.specialHeaderHeight + root.numeralGap
                    width: root.specialCardsWidth
                    height: root.workspaceImplicitHeight

                    Repeater {
                        model: ScriptModel {
                            values: {
                                const out = [];
                                const byAddr = {};
                                for (const t of ToplevelManager.toplevels.values) {
                                    const addr = `0x${t.HyprlandToplevel?.address}`;
                                    byAddr[addr] = t;
                                }
                                const pad = 6;
                                const gap = 6;
                                const cardW = root.workspaceImplicitWidth;
                                const cardH = root.workspaceImplicitHeight;
                                for (let si = 0; si < root.specialWorkspaces.length; si++) {
                                    const spec = root.specialWorkspaces[si];
                                    const list = spec.windows.filter(w => byAddr[w.address] !== undefined);
                                    const n = list.length;
                                    if (n === 0)
                                        continue;
                                    const cols = n === 1 ? 1 : (n <= 4 ? 2 : Math.ceil(Math.sqrt(n)));
                                    const rows = Math.ceil(n / cols);
                                    const innerW = Math.max(12, cardW - pad * 2);
                                    const innerH = Math.max(12, cardH - pad * 2);
                                    const cellW = (innerW - (cols - 1) * gap) / cols;
                                    const cellH = (innerH - (rows - 1) * gap) / rows;
                                    const cardX = (cardW + root.cardGap) * si;
                                    for (let wi = 0; wi < n; wi++) {
                                        const win = list[wi];
                                        const col = wi % cols;
                                        const row = Math.floor(wi / cols);
                                        const cx = cardX + pad + col * (cellW + gap);
                                        const cy = pad + row * (cellH + gap);
                                        const rawW = Math.max(1, win.size?.[0] ?? 1280);
                                        const rawH = Math.max(1, win.size?.[1] ?? 720);
                                        const fit = Math.min(cellW / rawW, cellH / rawH);
                                        const tw = Math.max(16, rawW * fit);
                                        const th = Math.max(16, rawH * fit);
                                        out.push({
                                            toplevel: byAddr[win.address],
                                            address: win.address,
                                            tileX: Math.round(cx + (cellW - tw) * 0.5),
                                            tileY: Math.round(cy + (cellH - th) * 0.5),
                                            tileW: Math.round(tw),
                                            tileH: Math.round(th)
                                        });
                                    }
                                }
                                return out;
                            }
                        }
                        delegate: OverviewWindow {
                            id: specWin
                            required property var modelData
                            property string address: specWin.modelData.address
                            property int monitorId: windowData?.monitor ?? -1
                            property var monitor: HyprlandData.monitors.find(m => m.id == monitorId) ?? root.monitorData
                            toplevel: specWin.modelData.toplevel
                            sheetSettled: !openAnimation.running && !root.closing
                            monitorData: specWin.monitor
                            scale: root.scale
                            widgetMonitor: HyprlandData.monitors.find(m => m.id == root.monitor.id)
                            windowData: root.windowByAddress[specWin.address]
                            centerIcons: false
                            iconToWindowRatio: 0.16
                            opacity: 1

                            initX: specWin.modelData.tileX
                            initY: specWin.modelData.tileY
                            targetWindowWidth: specWin.modelData.tileW
                            targetWindowHeight: specWin.modelData.tileH

                            readonly property real tileRadius: Math.min(Appearance.rounding.verysmall, Math.min(specWin.modelData.tileW, specWin.modelData.tileH) / 4)
                            topLeftRadius: tileRadius
                            topRightRadius: tileRadius
                            bottomLeftRadius: tileRadius
                            bottomRightRadius: tileRadius

                            Timer {
                                id: resetSpecWinPos
                                interval: Config.options.hacks.arbitraryRaceConditionDelay
                                repeat: false
                                running: false
                                onTriggered: {
                                    specWin.x = specWin.modelData.tileX
                                    specWin.y = specWin.modelData.tileY
                                }
                            }

                            z: Drag.active ? root.windowDraggingZ : (root.windowZ + (windowData?.floating ?? 0) + (windowData?.fullscreen ?? 0) * 2)
                            Drag.hotSpot.x: width / 2
                            Drag.hotSpot.y: height / 2
                            MouseArea {
                                id: specDragArea
                                anchors.fill: parent
                                hoverEnabled: true
                                onEntered: specWin.hovered = true
                                onExited: specWin.hovered = false
                                acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                                drag.target: parent
                                onPressed: (mouse) => {
                                    root.draggingFromWorkspace = -1
                                    root.draggingFromSpecial = specWin.windowData?.workspace?.name ?? ""
                                    specWin.pressed = true
                                    specWin.Drag.active = true
                                    specWin.Drag.source = specWin
                                    specWin.Drag.hotSpot.x = mouse.x
                                    specWin.Drag.hotSpot.y = mouse.y
                                }
                                onReleased: {
                                    const fromSpecial = root.draggingFromSpecial
                                    const targetWorkspace = root.draggingTargetWorkspace
                                    const targetSpecial = root.draggingTargetSpecial
                                    specWin.pressed = false
                                    specWin.Drag.active = false
                                    root.draggingFromSpecial = ""
                                    root.draggingTargetSpecial = ""
                                    root.draggingTargetWorkspace = -1
                                    if (targetWorkspace !== -1) {
                                        Hyprland.dispatch(`hl.dsp.window.move({ workspace = ${targetWorkspace}, follow = false, window = "address:${specWin.windowData?.address}" })`)
                                    } else if (targetSpecial.length > 0 && targetSpecial !== fromSpecial) {
                                        if (targetSpecial === "special:universalos-hidden")
                                            Quickshell.execDetached(["hyprctl", "universalosgrip", "hide", specWin.windowData?.address ?? ""])
                                        else
                                            Hyprland.dispatch(`hl.dsp.window.move({ workspace = "${targetSpecial}", follow = false, window = "address:${specWin.windowData?.address}" })`)
                                    } else {
                                        resetSpecWinPos.restart()
                                    }
                                }
                                onClicked: (event) => {
                                    if (!specWin.windowData) return;

                                    if (event.button === Qt.LeftButton) {
                                        GlobalStates.overviewOpen = false
                                        TopPanelManager.close()
                                        if (specWin.windowData.workspace?.name === "special:universalos-hidden")
                                            Quickshell.execDetached(["hyprctl", "universalosgrip", "reopen", specWin.windowData.address])
                                        else
                                            Hyprland.dispatch(`hl.dsp.focus({ window = "address:${specWin.windowData.address}" })`)
                                        event.accepted = true
                                    } else if (event.button === Qt.MiddleButton) {
                                        Hyprland.dispatch(`hl.dsp.window.close({ window = "address:${specWin.windowData.address}" })`)
                                        event.accepted = true
                                    }
                                }

                                StyledToolTip {
                                    extraVisibleCondition: false
                                    alternativeVisibleCondition: specDragArea.containsMouse && !specWin.Drag.active
                                    text: specWin.windowData?.title ?? ""
                                }
                            }
                        }
                    }
                }

                Row { // The chosen window in full, under the cards: the tiles carry no titles
                    visible: root.captioned
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: windowSpace.y + root.workspaceImplicitHeight + root.specialSectionHeight + 10
                    spacing: 0
                    StyledText {
                        text: root.choiceCaption
                        font.pixelSize: Tacit.size.row
                        font.variableAxes: ({ "wght": Tacit.weight.medium, "wdth": 100 })
                        color: Tacit.inkMain
                        elide: Text.ElideRight
                        width: Math.min(implicitWidth, root.fullWidth * 0.6)
                    }
                }
            }
        }
    }
}
