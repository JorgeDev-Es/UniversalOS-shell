pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import UniversalOS.LiquidGlass 1.0

/**
 * Overlay dropdown for the top notch's macOS-style Global Menu.
 * Starts immediately below the 34px notch header so the pointer can still glide across
 * top-level menu items (File -> Edit -> View) while the dropdown is open.
 */
Loader {
    id: loader

    active: (GlobalMenu.isOpen || GlobalMenu.barFocused) && !GlobalStates.screenLocked

    sourceComponent: PanelWindow {
        id: menuWindow

        screen: GlobalMenu.openScreen ?? Quickshell.screens[0]
        readonly property var monitorData: HyprlandData.monitors.find(m => m.name === menuWindow.screen?.name)
        readonly property real topOffset: 38 + IslandController.effectiveTopMargin

        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        exclusiveZone: 0
        WlrLayershell.namespace: "quickshell:appMenu"
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand

        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }
        margins {
            top: menuWindow.topOffset
        }
        mask: Region {
            regions: [
                Region { item: menuCard },
                Region { item: submenuCard }
            ]
        }

        Component.onCompleted: GlobalFocusGrab.addDismissable(menuWindow)
        Component.onDestruction: {
            GlobalFocusGrab.removeDismissable(menuWindow);
            GlobalMenu.dropdownHovered = false;
        }
        property bool mainCardHovered: false
        property bool subCardHovered: false
        onMainCardHoveredChanged: GlobalMenu.dropdownHovered = menuWindow.mainCardHovered || menuWindow.subCardHovered
        onSubCardHoveredChanged: GlobalMenu.dropdownHovered = menuWindow.mainCardHovered || menuWindow.subCardHovered
        Connections {
            target: GlobalFocusGrab
            function onDismissed() {
                GlobalMenu.close();
            }
        }

        // Active nested submenu state
        property var activeSubmenuItem: null
        property real submenuAnchorY: 0
        property var pendingSubmenuItem: null
        property real pendingSubmenuY: 0

        // Keyboard highlight indices
        property int mainHighlightedIndex: -1
        property int subHighlightedIndex: -1

        Connections {
            target: GlobalMenu
            function onOpenMenuIdChanged() {
                menuWindow.activeSubmenuItem = null;
                menuWindow.mainHighlightedIndex = -1;
                menuWindow.subHighlightedIndex = -1;
                submenuOpenTimer.stop();
                submenuCloseTimer.stop();
            }
        }

        function selectableIndex(items, startIdx, delta) {
            if (!items || items.length === 0)
                return -1;
            const len = items.length;
            let idx = startIdx;
            if (idx < 0 || idx >= len)
                idx = delta >= 0 ? -1 : len;
            for (let step = 0; step < len; step++) {
                idx = (idx + delta + len) % len;
                const it = items[idx];
                if (it && !it.separator && it.enabled !== false)
                    return idx;
            }
            return -1;
        }

        function findByLetter(items, letter) {
            if (!items || !letter)
                return -1;
            const ch = letter.toLowerCase();
            for (let i = 0; i < items.length; i++) {
                const it = items[i];
                if (it && !it.separator && it.enabled !== false && String(it.label ?? "").toLowerCase().startsWith(ch))
                    return i;
            }
            return -1;
        }

        function handleKeyPress(event) {
            const k = event.key;
            const inSub = menuWindow.activeSubmenuItem !== null;
            const activeItems = inSub ? submenuCard.subItems : GlobalMenu.openMenuItems;

            if (k === Qt.Key_Escape) {
                if (inSub) {
                    menuWindow.activeSubmenuItem = null;
                    menuWindow.subHighlightedIndex = -1;
                } else {
                    GlobalMenu.close();
                }
                event.accepted = true;
                return;
            }

            // Bar-focus mode (Alt-style): dropdown not open yet
            if (!GlobalMenu.isOpen) {
                if (k === Qt.Key_Left) {
                    GlobalMenu.moveTopHighlight(-1);
                    event.accepted = true;
                } else if (k === Qt.Key_Right) {
                    GlobalMenu.moveTopHighlight(1);
                    event.accepted = true;
                } else if (k === Qt.Key_Down || k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) {
                    const idx = GlobalMenu.highlightedTopIndex >= 0 ? GlobalMenu.highlightedTopIndex : 0;
                    GlobalMenu.openTopByIndex(idx);
                    event.accepted = true;
                } else if (event.text && event.text.length === 1 && /^[a-z0-9]$/i.test(event.text)) {
                    if (GlobalMenu.openTopByLetter(event.text))
                        event.accepted = true;
                }
                return;
            }

            // Dropdown open mode
            if (k === Qt.Key_Down) {
                if (inSub)
                    menuWindow.subHighlightedIndex = menuWindow.selectableIndex(activeItems, menuWindow.subHighlightedIndex, 1);
                else
                    menuWindow.mainHighlightedIndex = menuWindow.selectableIndex(activeItems, menuWindow.mainHighlightedIndex, 1);
                event.accepted = true;
            } else if (k === Qt.Key_Up) {
                if (inSub)
                    menuWindow.subHighlightedIndex = menuWindow.selectableIndex(activeItems, menuWindow.subHighlightedIndex, -1);
                else
                    menuWindow.mainHighlightedIndex = menuWindow.selectableIndex(activeItems, menuWindow.mainHighlightedIndex, -1);
                event.accepted = true;
            } else if (k === Qt.Key_Right) {
                if (!inSub && menuWindow.mainHighlightedIndex >= 0) {
                    const it = activeItems[menuWindow.mainHighlightedIndex];
                    if (it && it.hasSubmenu) {
                        GlobalMenu.requestSubmenu(it.id);
                        menuWindow.activeSubmenuItem = it;
                        menuWindow.submenuAnchorY = Math.max(6, menuCard.y + 8 + menuWindow.mainHighlightedIndex * 32);
                        menuWindow.subHighlightedIndex = 0;
                        event.accepted = true;
                        return;
                    }
                }
                GlobalMenu.moveTopHighlight(1);
                event.accepted = true;
            } else if (k === Qt.Key_Left) {
                if (inSub) {
                    menuWindow.activeSubmenuItem = null;
                    menuWindow.subHighlightedIndex = -1;
                } else {
                    GlobalMenu.moveTopHighlight(-1);
                }
                event.accepted = true;
            } else if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) {
                const curIdx = inSub ? menuWindow.subHighlightedIndex : menuWindow.mainHighlightedIndex;
                if (curIdx >= 0 && curIdx < activeItems.length) {
                    const it = activeItems[curIdx];
                    if (it && it.hasSubmenu && !inSub) {
                        GlobalMenu.requestSubmenu(it.id);
                        menuWindow.activeSubmenuItem = it;
                        menuWindow.submenuAnchorY = Math.max(6, menuCard.y + 8 + curIdx * 32);
                        menuWindow.subHighlightedIndex = 0;
                    } else {
                        GlobalMenu.activate(it);
                    }
                }
                event.accepted = true;
            } else if (event.text && event.text.length === 1 && /^[a-z0-9]$/i.test(event.text)) {
                const matchIdx = menuWindow.findByLetter(activeItems, event.text);
                if (matchIdx !== -1) {
                    if (inSub)
                        menuWindow.subHighlightedIndex = matchIdx;
                    else
                        menuWindow.mainHighlightedIndex = matchIdx;
                    event.accepted = true;
                }
            }
        }

        function scheduleSubmenu(item, rowY) {
            submenuCloseTimer.stop();
            if (!item || !item.hasSubmenu || !item.enabled) {
                submenuOpenTimer.stop();
                submenuCloseTimer.restart();
                return;
            }
            if (menuWindow.activeSubmenuItem && menuWindow.activeSubmenuItem.id === item.id) {
                submenuOpenTimer.stop();
                return;
            }
            menuWindow.pendingSubmenuItem = item;
            menuWindow.pendingSubmenuY = rowY;
            GlobalMenu.requestSubmenu(item.id);
            submenuOpenTimer.restart();
        }

        Timer {
            id: submenuOpenTimer
            interval: 160
            onTriggered: {
                menuWindow.activeSubmenuItem = menuWindow.pendingSubmenuItem;
                menuWindow.submenuAnchorY = menuWindow.pendingSubmenuY;
            }
        }

        Timer {
            id: submenuCloseTimer
            interval: 220
            onTriggered: menuWindow.activeSubmenuItem = null
        }

        // Keyboard focus trap (works both in bar-focus mode before dropdown opens and while open)
        Item {
            id: keySink
            anchors.fill: parent
            focus: true
            Keys.onPressed: event => menuWindow.handleKeyPress(event)
            Component.onCompleted: keySink.forceActiveFocus()
        }

        // Reusable menu list row delegate
        component MenuListContent: Item {
            id: listContent
            property var items: []
            property bool allowSubmenu: true
            property int highlightedIndex: -1
            property real maxListHeight: Math.max(120, menuWindow.height - 28)

            implicitWidth: Math.max(210, Math.min(340, col.implicitWidth))
            implicitHeight: Math.min(col.implicitHeight, listContent.maxListHeight)

            Flickable {
                anchors.fill: parent
                contentWidth: width
                contentHeight: col.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                Column {
                    id: col
                    width: parent.width
                    spacing: 2

                    Repeater {
                        model: listContent.items

                        delegate: Item {
                            id: rowItem
                            required property var modelData
                            required property int index
                            readonly property bool isSep: Boolean(modelData?.separator)
                            readonly property bool isEnabled: modelData?.enabled !== false
                            readonly property bool hasSub: Boolean(modelData?.hasSubmenu)
                            readonly property bool isKeyHighlighted: listContent.highlightedIndex === rowItem.index
                            readonly property bool subOpen: listContent.allowSubmenu
                                && menuWindow.activeSubmenuItem !== null
                                && menuWindow.activeSubmenuItem.id === modelData?.id

                            width: col.width
                            height: isSep ? 9 : 30

                            // Separator hairline
                            Rectangle {
                                visible: rowItem.isSep
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                anchors.verticalCenter: parent.verticalCenter
                                height: 1
                                color: ColorUtils.transparentize(Tacit.inkFaint, 0.72)
                            }

                            // Interactive row
                            Rectangle {
                                visible: !rowItem.isSep
                                anchors.fill: parent
                                radius: 10
                                color: (rowMouse.containsMouse || rowItem.subOpen || rowItem.isKeyHighlighted) && rowItem.isEnabled
                                    ? Appearance.colors.colLayer1Hover
                                    : "transparent"

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 10
                                    spacing: 8

                                    // Optional checkmark / radio indicator
                                    Item {
                                        width: 14
                                        height: 14
                                        visible: (rowItem.modelData?.toggleType ?? "") !== ""
                                        MaterialSymbol {
                                            anchors.centerIn: parent
                                            visible: (rowItem.modelData?.toggleState ?? 0) === 1
                                            text: rowItem.modelData?.toggleType === "radio" ? "radio_button_checked" : "check"
                                            iconSize: 14
                                            color: rowItem.isEnabled ? Tacit.inkMain : Tacit.inkFaint
                                        }
                                    }

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: rowItem.modelData?.label ?? ""
                                        font.family: Appearance.font.family.main
                                        font.pixelSize: 13
                                        elide: Text.ElideRight
                                        maximumLineCount: 1
                                        color: rowItem.isEnabled ? Tacit.inkMain : Tacit.inkFaint
                                    }

                                    StyledText {
                                        visible: (rowItem.modelData?.shortcut ?? "").length > 0 && !rowItem.hasSub
                                        text: rowItem.modelData?.shortcut ?? ""
                                        font.family: Appearance.font.family.numbers
                                        font.pixelSize: 12
                                        color: rowItem.isEnabled ? Tacit.inkMeta : Tacit.inkFaint
                                    }

                                    MaterialSymbol {
                                        visible: rowItem.hasSub
                                        text: "chevron_right"
                                        iconSize: 16
                                        color: rowItem.isEnabled ? Tacit.inkMeta : Tacit.inkFaint
                                    }
                                }

                                MouseArea {
                                    id: rowMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    enabled: rowItem.isEnabled
                                    cursorShape: rowItem.isEnabled ? Qt.PointingHandCursor : Qt.ArrowCursor

                                    onEntered: {
                                        if (listContent.allowSubmenu) {
                                            const pos = rowItem.mapToItem(menuWindow.contentItem, 0, 0);
                                            menuWindow.scheduleSubmenu(rowItem.modelData, pos.y);
                                        }
                                    }

                                    onClicked: {
                                        if (rowItem.hasSub && listContent.allowSubmenu) {
                                            submenuOpenTimer.stop();
                                            const pos = rowItem.mapToItem(menuWindow.contentItem, 0, 0);
                                            GlobalMenu.requestSubmenu(rowItem.modelData.id);
                                            menuWindow.activeSubmenuItem = rowItem.modelData;
                                            menuWindow.submenuAnchorY = pos.y;
                                        } else {
                                            GlobalMenu.activate(rowItem.modelData);
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Empty / loading placeholder
                    StyledText {
                        visible: listContent.items.length === 0
                        width: col.width
                        height: 28
                        verticalAlignment: Text.AlignVCenter
                        horizontalAlignment: Text.AlignHCenter
                        text: "Loading…"
                        font.pixelSize: 13
                        color: Tacit.inkMeta
                    }
                }
            }
        }

        // Primary dropdown card
        Rectangle {
            id: menuCard
            visible: GlobalMenu.isOpen
            width: Math.max(220, mainList.implicitWidth + 16)
            height: mainList.implicitHeight + 16
            x: Math.min(Math.max(GlobalMenu.openMenuX, 8), Math.max(8, menuWindow.width - width - 8))
            y: 8
            radius: Appearance.liquidGlass.enabled ? 24 : Appearance.rounding.large
            color: Appearance.liquidGlass.enabled ? "transparent" : Appearance.colors.colPanelFrost

            LiquidGlassSurface {
                anchors.fill: parent
                visible: Appearance.liquidGlass.enabled
                mode: Appearance.liquidGlass.mode
                darkMode: Appearance.liquidGlass.isDark
                surfaceColor: Appearance.liquidGlass.surfaceColor
                prismColor: Appearance.liquidGlass.prismColor
                prismStrength: Appearance.liquidGlass.prismStrength
                minCompositorAlpha: 0.05
                optics: Appearance.liquidGlass.panelOptics
                borderAlpha: Appearance.liquidGlass.panelOptics.borderAlpha
                borderWidth: Appearance.liquidGlass.panelOptics.borderWidth
                radius: menuCard.radius
                color: Appearance.colors.colPanelFrost
                useCompositorPlugin: Appearance.liquidGlass.enabled && menuWindow.visible && menuCard.opacity > 0.01
                compositorId: "shell:appMenu:" + (menuWindow.screen?.name ?? "default")
                compositorLayer: "top"
                compositorMonitor: menuWindow.screen?.name ?? ""
                compositorX: (menuWindow.monitorData?.x ?? 0) + menuCard.x
                compositorY: (menuWindow.monitorData?.y ?? 0) + menuWindow.topOffset + menuCard.y
                opacity: menuCard.opacity
                shadowEnabled: true
                interactive: false
                hoverWobble: false
                dropletEnabled: false
            }

            opacity: GlobalMenu.isOpen ? 1.0 : 0.0

            Behavior on opacity {
                Anim { type: Anim.FastEffects }
            }

            // Swallow clicks on the card background so they don't dismiss
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
            }

            HoverHandler {
                id: menuCardHover
                onHoveredChanged: menuWindow.mainCardHovered = hovered
            }

            // Responsive cursor glow clipped to the dropdown card
            ClippingRectangle {
                anchors.fill: parent
                radius: menuCard.radius
                color: "transparent"
                visible: Appearance.liquidGlass.enabled
                CursorGlow {
                    glowSize: 190
                    cursorX: menuCardHover.point.position.x
                    cursorY: menuCardHover.point.position.y
                    active: menuCardHover.hovered
                    peakAlpha: Appearance.liquidGlass.isDark ? 0.14 : 0.22
                }
            }

            MenuListContent {
                id: mainList
                anchors.fill: parent
                anchors.margins: 8
                items: GlobalMenu.openMenuItems
                allowSubmenu: true
                highlightedIndex: menuWindow.mainHighlightedIndex
            }
        }

        // Cascading submenu card
        Rectangle {
            id: submenuCard
            readonly property var subItems: {
                // Re-evaluate when submenuCache updates
                const _cache = GlobalMenu.submenuCache;
                return GlobalMenu.submenuItemsFor(menuWindow.activeSubmenuItem);
            }
            visible: menuWindow.activeSubmenuItem !== null
            width: Math.max(210, subList.implicitWidth + 16)
            height: subList.implicitHeight + 16
            x: {
                const rightX = menuCard.x + menuCard.width + 6;
                if (rightX + width <= menuWindow.width - 8)
                    return rightX;
                return Math.max(8, menuCard.x - width - 6);
            }
            y: Math.min(Math.max(menuWindow.submenuAnchorY - 8, 6), Math.max(6, menuWindow.height - height - 8))
            radius: Appearance.liquidGlass.enabled ? 24 : Appearance.rounding.large
            color: Appearance.liquidGlass.enabled ? "transparent" : Appearance.colors.colPanelFrost

            LiquidGlassSurface {
                anchors.fill: parent
                visible: Appearance.liquidGlass.enabled && submenuCard.visible
                mode: Appearance.liquidGlass.mode
                darkMode: Appearance.liquidGlass.isDark
                surfaceColor: Appearance.liquidGlass.surfaceColor
                prismColor: Appearance.liquidGlass.prismColor
                prismStrength: Appearance.liquidGlass.prismStrength
                minCompositorAlpha: 0.05
                optics: Appearance.liquidGlass.panelOptics
                borderAlpha: Appearance.liquidGlass.panelOptics.borderAlpha
                borderWidth: Appearance.liquidGlass.panelOptics.borderWidth
                radius: submenuCard.radius
                color: Appearance.colors.colPanelFrost
                useCompositorPlugin: Appearance.liquidGlass.enabled && menuWindow.visible && submenuCard.visible
                compositorId: "shell:appSubMenu:" + (menuWindow.screen?.name ?? "default")
                compositorLayer: "top"
                compositorMonitor: menuWindow.screen?.name ?? ""
                compositorX: (menuWindow.monitorData?.x ?? 0) + submenuCard.x
                compositorY: (menuWindow.monitorData?.y ?? 0) + menuWindow.topOffset + submenuCard.y
                opacity: 1
                shadowEnabled: true
                interactive: false
                hoverWobble: false
                dropletEnabled: false
            }

            HoverHandler {
                onHoveredChanged: {
                    menuWindow.subCardHovered = hovered;
                    if (hovered)
                        submenuCloseTimer.stop();
                    else
                        submenuCloseTimer.restart();
                }
            }

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
            }

            MenuListContent {
                id: subList
                anchors.fill: parent
                anchors.margins: 8
                items: submenuCard.subItems
                allowSubmenu: false
                highlightedIndex: menuWindow.subHighlightedIndex
            }
        }
    }
}
