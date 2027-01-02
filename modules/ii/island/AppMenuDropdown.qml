pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import qs
import qs.services
import UniversalOS.Libs.Services
import UniversalOS.Libs
import UniversalOS.Libs.Widgets
import UniversalOS.Libs.Functions
import UniversalOS.LiquidGlass 1.0

/**
 * Overlay dropdown for the top notch's macOS-style Global Menu.
 * Starts immediately below the 34px notch header so the pointer can still glide across
 * top-level menu items (File -> Edit -> View) while the dropdown is open.
 */
Loader {
    id: loader

    readonly property bool wantOpen: (GlobalMenu.isOpen || GlobalMenu.barFocused) && !GlobalStates.screenLocked
    property bool keepAlive: false

    Component.onCompleted: {
        if (loader.wantOpen)
            loader.keepAlive = true;
    }

    onWantOpenChanged: {
        if (loader.wantOpen) {
            closeSafetyTimer.stop();
            loader.keepAlive = true;
        } else if (GlobalStates.screenLocked || !loader.item || !loader.item.shouldAnimateClose()) {
            closeSafetyTimer.stop();
            loader.keepAlive = false;
        } else {
            closeSafetyTimer.restart();
            loader.item.beginClose();
        }
    }

    function finishClosing() {
        closeSafetyTimer.stop();
        loader.keepAlive = false;
    }

    Timer {
        id: closeSafetyTimer
        interval: 320
        onTriggered: loader.keepAlive = false
    }

    active: loader.wantOpen || loader.keepAlive

    sourceComponent: PanelWindow {
        id: menuWindow

        screen: GlobalMenu.openScreen ?? Quickshell.screens[0]
        readonly property var monitorData: HyprlandData.monitors.find(m => m.name === menuWindow.screen?.name)
        readonly property real viewWidth: menuWindow.width > 100 ? menuWindow.width : (menuWindow.screen?.width ?? 1920)
        readonly property real viewHeight: menuWindow.height > 100 ? menuWindow.height : (menuWindow.screen?.height ?? 1080)
        readonly property real topOffset: 38 + IslandController.effectiveTopMargin
        readonly property bool wantFocus: loader.wantOpen

        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        exclusiveZone: 0
        WlrLayershell.namespace: "quickshell:appMenu"
        WlrLayershell.layer: WlrLayer.Top
        // Release keyboard focus immediately on close so delayed wtype shortcuts reach the app window.
        WlrLayershell.keyboardFocus: menuWindow.wantFocus ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }
        margins {
            top: menuWindow.topOffset
        }

        // Dedicated hitboxes so input passes through immediately while the droplet retracts on close.
        Item {
            id: menuCardHit
            visible: GlobalMenu.isOpen && !GlobalStates.screenLocked
            x: menuCard.liveTargetX
            y: menuCard.targetY
            width: visible ? menuCard.liveTargetW : 0
            height: visible ? menuCard.liveTargetH : 0
        }
        Item {
            id: submenuCardHit
            visible: GlobalMenu.isOpen && !GlobalStates.screenLocked && menuWindow.activeSubmenuItem !== null
            x: submenuCard.liveTargetX
            y: submenuCard.liveTargetY
            width: visible ? submenuCard.liveTargetW : 0
            height: visible ? submenuCard.liveTargetH : 0
        }
        mask: Region {
            regions: [
                Region { item: menuCardHit },
                Region { item: submenuCardHit }
            ]
        }

        property bool grabActive: false
        function syncGrab() {
            if (menuWindow.wantFocus && !menuWindow.grabActive) {
                if (menuWindow.width <= 100 || menuWindow.height <= 100 || !menuWindow.focusable) {
                    grabArmTimer.restart();
                    return;
                }
                GlobalFocusGrab.addDismissable(menuWindow);
                menuWindow.grabActive = true;
            } else if (!menuWindow.wantFocus && menuWindow.grabActive) {
                grabArmTimer.stop();
                GlobalFocusGrab.removeDismissable(menuWindow);
                menuWindow.grabActive = false;
            }
        }
        Timer {
            id: grabArmTimer
            interval: 60
            onTriggered: menuWindow.syncGrab()
        }
        onWantFocusChanged: {
            if (menuWindow.wantFocus)
                grabArmTimer.restart();
            else
                menuWindow.syncGrab();
        }
        Component.onCompleted: {
            if (menuWindow.wantFocus)
                grabArmTimer.restart();
        }
        Component.onDestruction: {
            grabArmTimer.stop();
            if (menuWindow.grabActive) {
                GlobalFocusGrab.removeDismissable(menuWindow);
                menuWindow.grabActive = false;
            }
            GlobalMenu.dropdownHovered = false;
        }
        property bool mainCardHovered: false
        property bool subCardHovered: false
        onMainCardHoveredChanged: GlobalMenu.dropdownHovered = GlobalMenu.isOpen && (menuWindow.mainCardHovered || menuWindow.subCardHovered)
        onSubCardHoveredChanged: GlobalMenu.dropdownHovered = GlobalMenu.isOpen && (menuWindow.mainCardHovered || menuWindow.subCardHovered)
        Connections {
            target: GlobalFocusGrab
            function onDismissed() {
                GlobalMenu.close();
            }
        }

        function shouldAnimateClose() {
            return menuCard.activeVisual;
        }

        function beginClose() {
            submenuOpenTimer.stop();
            submenuCloseTimer.stop();
            GlobalMenu.dropdownHovered = false;
            if (submenuCard.activeVisual && !submenuCard.retracting)
                submenuCard.startRetract();
            if (menuCard.activeVisual && !menuCard.retracting)
                menuCard.startRetract();
            else if (!menuCard.activeVisual && !submenuCard.activeVisual)
                loader.finishClosing();
        }

        // Analytical damped harmonic oscillator matching UniversalOS.LiquidGlass SpringPhysics.js
        function clamp(v, lo, hi) {
            return Math.max(lo, Math.min(hi, v));
        }

        function stepSpring(s, target, omega, zeta, dt) {
            if (dt <= 0)
                return false;
            if (dt > 0.05)
                dt = 0.05;
            const w = Math.max(omega, 1e-4);
            const z = Math.max(zeta, 0.0);
            const d = s.x - target;
            if (z > 1.0005) {
                const sq = Math.sqrt(z * z - 1.0);
                const r1 = -w * (z - sq);
                const r2 = -w * (z + sq);
                const c2 = (s.v - r1 * d) / (r2 - r1);
                const c1 = d - c2;
                const er1 = Math.exp(r1 * dt);
                const er2 = Math.exp(r2 * dt);
                s.x = target + c1 * er1 + c2 * er2;
                s.v = c1 * r1 * er1 + c2 * r2 * er2;
            } else if (z > 0.9995) {
                const b = s.v + w * d;
                const e = Math.exp(-w * dt);
                s.x = target + (d + b * dt) * e;
                s.v = (s.v - w * b * dt) * e;
            } else {
                const wd = w * Math.sqrt(1.0 - z * z);
                const b2 = (s.v + z * w * d) / wd;
                const e2 = Math.exp(-z * w * dt);
                const c = Math.cos(wd * dt);
                const sn = Math.sin(wd * dt);
                const x = (d * c + b2 * sn) * e2;
                s.x = target + x;
                s.v = e2 * wd * (b2 * c - d * sn) - z * w * x;
            }
            const scale = Math.max(1.0, Math.abs(target));
            const settled = Math.abs(s.x - target) < 0.002 * scale && Math.abs(s.v) < 0.015 * scale;
            if (settled) {
                s.x = target;
                s.v = 0;
            }
            return !settled;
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
                if (GlobalMenu.isOpen && !GlobalStates.screenLocked) {
                    if (menuCard.wasOpen)
                        menuCard.triggerSwitchPulse();
                    else
                        menuCard.startOpen();
                } else if (menuCard.activeVisual && !menuCard.retracting) {
                    menuCard.startRetract();
                }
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
            const activeItems = inSub ? submenuCard.shownSubItems : GlobalMenu.openMenuItems;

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
                        menuWindow.submenuAnchorY = Math.max(6, menuCard.liveTargetY + 8 + menuWindow.mainHighlightedIndex * 32);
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
                        menuWindow.submenuAnchorY = Math.max(6, menuCard.liveTargetY + 8 + curIdx * 32);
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
            property real maxListHeight: Math.max(120, menuWindow.viewHeight - 28)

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

        // Primary dropdown card with Liquid Glass metaball droplet budding from the action bar
        Item {
            id: menuCard

            readonly property bool menuOpen: GlobalMenu.isOpen && !GlobalStates.screenLocked
            property bool wasOpen: false
            property bool retracting: false
            readonly property bool activeVisual: menuCard.menuOpen || menuCard.retracting

            property var frozenItems: []
            property real frozenW: 226
            property real frozenH: 120
            property real frozenX: 8
            property real frozenAnchorX: 48

            readonly property var shownItems: menuCard.menuOpen ? GlobalMenu.openMenuItems : menuCard.frozenItems
            readonly property real liveTargetW: Math.max(220, mainList.implicitWidth + 16)
            readonly property real liveTargetH: mainList.implicitHeight + 16
            readonly property real liveTargetX: Math.min(Math.max(GlobalMenu.openMenuX, 8), Math.max(8, menuWindow.viewWidth - menuCard.liveTargetW - 8))
            readonly property real liveAnchorX: GlobalMenu.openMenuX + Math.max(24, GlobalMenu.openMenuWidth) * 0.5
            readonly property real targetY: 8

            readonly property real targetW: menuCard.menuOpen ? menuCard.liveTargetW : menuCard.frozenW
            readonly property real targetH: menuCard.menuOpen ? menuCard.liveTargetH : menuCard.frozenH
            readonly property real targetX: menuCard.menuOpen ? menuCard.liveTargetX : menuCard.frozenX
            readonly property real targetAnchorX: menuCard.menuOpen ? menuCard.liveAnchorX : menuCard.frozenAnchorX

            // Keep designUnit stable across morph frames so optical bevel never jumps mid-drop.
            readonly property real cardUnit: Math.max(0.65, Math.min(1.35, Math.min(Math.max(menuCard.targetW, 120), Math.max(menuCard.targetH, 120)) / 120.0))

            // Compact droplet seed dimensions right underneath the active action bar button
            readonly property real beadW: 54
            readonly property real beadH: 34
            readonly property real beadY: -2

            // Spring states (analytical damped harmonic oscillators)
            property var sOpenY: ({ x: 0, v: 0 })
            property var sOpenH: ({ x: 0, v: 0 })
            property var sOpenW: ({ x: 0, v: 0 })
            property var sAlpha: ({ x: 0, v: 0 })
            property var sContent: ({ x: 0, v: 0 })
            property var sNeckPulse: ({ x: 0, v: 0 })
            property var sPosX: ({ x: 8, v: 0 })
            property var sSizeW: ({ x: 226, v: 0 })
            property var sSizeH: ({ x: 120, v: 0 })

            property real animW: 54
            property real animH: 34
            property real animX: 8
            property real animY: -2
            property real animAlpha: 0
            property real contentReveal: 0
            property vector4d dropVec: Qt.vector4d(0, 0, 0, 0)

            function snapshotCurrent() {
                if (menuCard.menuOpen && GlobalMenu.openMenuItems.length > 0)
                    menuCard.frozenItems = GlobalMenu.openMenuItems.slice();
                menuCard.frozenW = menuCard.liveTargetW;
                menuCard.frozenH = menuCard.liveTargetH;
                menuCard.frozenX = menuCard.liveTargetX;
                menuCard.frozenAnchorX = menuCard.liveAnchorX;
            }

            function syncGeometry() {
                const pY = menuCard.sOpenY.x;
                const pH = menuCard.sOpenH.x;
                const pW = menuCard.sOpenW.x;
                const alpha = menuWindow.clamp(menuCard.sAlpha.x, 0, 1);

                const curW = Math.max(40, menuCard.beadW + (menuCard.sSizeW.x - menuCard.beadW) * Math.max(0, pW));
                const curH = Math.max(28, menuCard.beadH + (menuCard.sSizeH.x - menuCard.beadH) * Math.max(0, pH));
                const rawBeadX = menuCard.targetAnchorX - menuCard.beadW * 0.5;
                const curX = menuWindow.clamp(
                    rawBeadX + (menuCard.sPosX.x - rawBeadX) * menuWindow.clamp(pW, 0, 1.15),
                    4,
                    Math.max(4, menuWindow.viewWidth - curW - 4)
                );
                const curY = menuCard.beadY + (menuCard.targetY - menuCard.beadY) * pY;

                menuCard.animW = curW;
                menuCard.animH = curH;
                menuCard.animX = curX;
                menuCard.animY = curY;
                menuCard.animAlpha = alpha;
                menuCard.contentReveal = menuCard.retracting
                    ? menuWindow.clamp(menuCard.sContent.x, 0, 1) * menuWindow.clamp((pH - 0.52) / 0.36, 0, 1)
                    : menuWindow.clamp(menuCard.sContent.x, 0, 1);

                // Metaball meniscus neck bridging the action bar (y <= 0) and the emerging droplet body
                const u = Math.max(menuGlass.unit, 0.28);
                let dropR = 0;
                let dropK = 0;
                let feederY = -3;

                if (menuCard.retracting) {
                    const re = menuWindow.clamp(1.0 - menuWindow.clamp(pY, 0, 1) / 0.88, 0, 1);
                    if (re > 0.02 && alpha > 0.04) {
                        dropR = 14.5 * Math.sin(re * Math.PI * 0.72) * menuWindow.clamp(alpha * 1.4, 0, 1);
                        dropK = 24.0 * re;
                        feederY = -3.0 - 2.5 * (1.0 - re);
                    }
                } else {
                    const openU = menuWindow.clamp(pY, 0, 1.25);
                    if (openU < 0.82) {
                        const t = menuWindow.clamp(openU / 0.82, 0, 1);
                        const taper = menuWindow.clamp(1.0 - t * t * t, 0, 1);
                        dropR = 16.0 * (1.0 - 0.56 * t) * taper * menuWindow.clamp(alpha * 1.5, 0, 1);
                        dropK = 26.0 * (1.0 - 0.46 * t) * taper;
                        feederY = -2.5 - 4.5 * t;
                    }
                    const pulse = menuWindow.clamp(menuCard.sNeckPulse.x, 0, 1);
                    if (pulse > 0.02) {
                        const pR = 13.0 * pulse;
                        const pK = 23.0 * pulse;
                        if (pR > dropR) {
                            dropR = pR;
                            dropK = Math.max(dropK, pK);
                            feederY = -3.0;
                        }
                    }
                }

                if (dropR > 0.25 && dropK > 0.25) {
                    const minAnchor = curX + 24;
                    const maxAnchor = curX + Math.max(24, curW - 24);
                    const anchorX = menuWindow.clamp(menuCard.targetAnchorX, minAnchor, maxAnchor);
                    const relX = anchorX - (curX + curW * 0.5);
                    const relY = feederY - (curY + curH * 0.5);
                    menuCard.dropVec = Qt.vector4d(relX / u, relY / u, dropR / u, dropK / u);
                } else {
                    menuCard.dropVec = Qt.vector4d(0, 0, 0, 0);
                }
            }

            function startOpen() {
                if (menuCard.wasOpen && !menuCard.retracting)
                    return;
                const resuming = menuCard.retracting;
                menuCard.retracting = false;
                menuCard.wasOpen = true;
                menuCard.snapshotCurrent();
                menuCard.sPosX = { x: menuCard.liveTargetX, v: 0 };
                menuCard.sSizeW = { x: menuCard.liveTargetW, v: 0 };
                menuCard.sSizeH = { x: menuCard.liveTargetH, v: 0 };
                if (!resuming) {
                    menuCard.sOpenY = { x: 0, v: 0 };
                    menuCard.sOpenH = { x: 0, v: 0 };
                    menuCard.sOpenW = { x: 0, v: 0 };
                    menuCard.sAlpha = { x: 0.08, v: 0 };
                    menuCard.sContent = { x: 0, v: 0 };
                    menuCard.sNeckPulse = { x: 0, v: 0 };
                }
                menuCard.syncGeometry();
                menuAnim.running = true;
            }

            function triggerSwitchPulse() {
                menuCard.retracting = false;
                menuCard.wasOpen = true;
                menuCard.snapshotCurrent();
                menuCard.sNeckPulse = { x: 0.92, v: 0 };
                menuCard.sContent = { x: 0.35, v: 0 };
                menuAnim.running = true;
            }

            function startRetract() {
                if (!menuCard.activeVisual) {
                    loader.finishClosing();
                    return;
                }
                menuCard.retracting = true;
                menuCard.wasOpen = false;
                menuCard.sNeckPulse = { x: 0, v: 0 };
                menuAnim.running = true;
            }

            onLiveTargetXChanged: if (menuCard.menuOpen) { menuCard.frozenX = menuCard.liveTargetX; menuAnim.running = true; }
            onLiveTargetWChanged: if (menuCard.menuOpen) { menuCard.frozenW = menuCard.liveTargetW; menuAnim.running = true; }
            onLiveTargetHChanged: if (menuCard.menuOpen) { menuCard.frozenH = menuCard.liveTargetH; menuAnim.running = true; }
            onLiveAnchorXChanged: if (menuCard.menuOpen) { menuCard.frozenAnchorX = menuCard.liveAnchorX; }
            onMenuOpenChanged: {
                if (menuCard.menuOpen) {
                    if (!menuCard.wasOpen)
                        menuCard.startOpen();
                } else if (menuCard.activeVisual && !menuCard.retracting) {
                    menuCard.startRetract();
                }
            }

            Component.onCompleted: {
                if (menuCard.menuOpen)
                    menuCard.startOpen();
            }

            FrameAnimation {
                id: menuAnim
                running: false
                onTriggered: {
                    const dt = frameTime;
                    let moving = false;

                    if (menuCard.retracting) {
                        if (menuWindow.stepSpring(menuCard.sOpenY, 0.0, 25.0, 0.94, dt)) moving = true;
                        if (menuWindow.stepSpring(menuCard.sOpenH, 0.0, 26.0, 0.96, dt)) moving = true;
                        if (menuWindow.stepSpring(menuCard.sOpenW, 0.0, 28.0, 0.96, dt)) moving = true;
                        if (menuWindow.stepSpring(menuCard.sAlpha, 0.0, 26.0, 1.0, dt)) moving = true;
                        if (menuWindow.stepSpring(menuCard.sContent, 0.0, 56.0, 1.0, dt)) moving = true;
                        if (menuWindow.stepSpring(menuCard.sNeckPulse, 0.0, 28.0, 1.0, dt)) moving = true;
                    } else {
                        // Drop Y and height lead slightly ahead of width so the drop elongates then blooms.
                        if (menuWindow.stepSpring(menuCard.sOpenY, 1.0, 19.0, 0.64, dt)) moving = true;
                        if (menuWindow.stepSpring(menuCard.sOpenH, 1.0, 16.5, 0.67, dt)) moving = true;
                        if (menuWindow.stepSpring(menuCard.sOpenW, 1.0, 14.2, 0.65, dt)) moving = true;
                        if (menuWindow.stepSpring(menuCard.sAlpha, 1.0, 28.0, 1.0, dt)) moving = true;
                        if (menuWindow.stepSpring(menuCard.sContent, 1.0, 20.0, 0.92, dt)) moving = true;
                        if (menuWindow.stepSpring(menuCard.sNeckPulse, 0.0, 11.5, 0.85, dt)) moving = true;
                        if (menuWindow.stepSpring(menuCard.sPosX, menuCard.liveTargetX, 22.0, 0.76, dt)) moving = true;
                        if (menuWindow.stepSpring(menuCard.sSizeW, menuCard.liveTargetW, 22.0, 0.76, dt)) moving = true;
                        if (menuWindow.stepSpring(menuCard.sSizeH, menuCard.liveTargetH, 22.0, 0.76, dt)) moving = true;
                    }

                    menuCard.syncGeometry();

                    if (menuCard.retracting && (!moving || (menuCard.sAlpha.x < 0.025 && menuCard.sOpenY.x < 0.08))) {
                        menuCard.retracting = false;
                        menuCard.animAlpha = 0;
                        menuCard.dropVec = Qt.vector4d(0, 0, 0, 0);
                        menuAnim.running = false;
                        if (!loader.wantOpen)
                            loader.finishClosing();
                        return;
                    }

                    if (!moving)
                        menuAnim.running = false;
                }
            }

            visible: menuCard.activeVisual
            width: menuCard.animW
            height: menuCard.animH
            x: menuCard.animX
            y: menuCard.animY
            opacity: menuCard.animAlpha
            readonly property real radius: Appearance.liquidGlass.enabled
                ? Math.min(24, Math.min(menuCard.width, menuCard.height) * 0.5)
                : Math.min(Appearance.rounding.large, Math.min(menuCard.width, menuCard.height) * 0.5)

            // Non-glass fallback background
            Rectangle {
                anchors.fill: parent
                visible: !Appearance.liquidGlass.enabled
                radius: menuCard.radius
                color: Appearance.colors.colPanelFrost
            }

            LiquidGlassSurface {
                id: menuGlass
                anchors.fill: parent
                visible: Appearance.liquidGlass.enabled
                mode: Appearance.liquidGlass.mode
                darkMode: Appearance.liquidGlass.isDark
                surfaceColor: Appearance.liquidGlass.surfaceColor
                prismColor: Appearance.liquidGlass.prismColor
                prismStrength: Appearance.liquidGlass.prismStrength
                minCompositorAlpha: 0.06
                optics: Appearance.liquidGlass.panelOptics
                borderAlpha: Appearance.liquidGlass.panelOptics.borderAlpha
                borderWidth: Appearance.liquidGlass.panelOptics.borderWidth
                designUnit: menuCard.cardUnit
                padTop: 44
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
                extraDrop: menuCard.dropVec
            }

            // Swallow clicks on the card background so they don't dismiss
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
                enabled: menuCard.menuOpen
            }

            HoverHandler {
                id: menuCardHover
                enabled: menuCard.menuOpen
                onHoveredChanged: menuWindow.mainCardHovered = hovered
            }

            // Responsive cursor glow & menu list clipped cleanly inside the morphing droplet shape
            ClippingRectangle {
                anchors.fill: parent
                clip: true
                radius: menuCard.radius
                color: "transparent"

                CursorGlow {
                    visible: Appearance.liquidGlass.enabled
                    glowSize: 190
                    cursorX: menuCardHover.point.position.x
                    cursorY: menuCardHover.point.position.y
                    active: menuCardHover.hovered && menuCard.menuOpen
                    peakAlpha: Appearance.liquidGlass.isDark ? 0.14 : 0.22
                }

                MenuListContent {
                    id: mainList
                    x: 8
                    y: 8 + (1.0 - menuCard.contentReveal) * -10
                    width: mainList.implicitWidth
                    height: mainList.implicitHeight
                    opacity: menuCard.contentReveal
                    enabled: menuCard.menuOpen
                    items: menuCard.shownItems
                    allowSubmenu: true
                    highlightedIndex: menuWindow.mainHighlightedIndex
                }
            }
        }

        // Cascading submenu card with horizontal Liquid Glass droplet budding from the parent row
        Item {
            id: submenuCard

            readonly property var liveSubItems: {
                // Re-evaluate when submenuCache updates
                const _cache = GlobalMenu.submenuCache;
                return GlobalMenu.submenuItemsFor(menuWindow.activeSubmenuItem);
            }
            readonly property bool subOpen: menuWindow.activeSubmenuItem !== null && menuCard.menuOpen
            property bool wasOpen: false
            property bool retracting: false
            readonly property bool activeVisual: submenuCard.subOpen || submenuCard.retracting

            property var frozenSubItems: []
            property real frozenSubW: 226
            property real frozenSubH: 100
            property real frozenSubAnchorY: 8
            property bool frozenOpensRight: true

            readonly property var shownSubItems: submenuCard.subOpen ? submenuCard.liveSubItems : submenuCard.frozenSubItems
            readonly property real liveTargetW: Math.max(210, subList.implicitWidth + 16)
            readonly property real liveTargetH: subList.implicitHeight + 16
            readonly property bool liveOpensRight: (menuCard.liveTargetX + menuCard.liveTargetW + 6 + submenuCard.liveTargetW) <= menuWindow.viewWidth - 8
            readonly property real liveTargetX: submenuCard.liveOpensRight
                ? (menuCard.liveTargetX + menuCard.liveTargetW + 6)
                : Math.max(8, menuCard.liveTargetX - submenuCard.liveTargetW - 6)
            readonly property real liveTargetY: Math.min(Math.max(menuWindow.submenuAnchorY - 8, 6), Math.max(6, menuWindow.viewHeight - submenuCard.liveTargetH - 8))

            readonly property bool opensRight: submenuCard.subOpen ? submenuCard.liveOpensRight : submenuCard.frozenOpensRight
            readonly property real targetW: submenuCard.subOpen ? submenuCard.liveTargetW : submenuCard.frozenSubW
            readonly property real targetH: submenuCard.subOpen ? submenuCard.liveTargetH : submenuCard.frozenSubH
            readonly property real targetAnchorY: (submenuCard.subOpen ? menuWindow.submenuAnchorY : submenuCard.frozenSubAnchorY) + 15

            readonly property real cardUnit: Math.max(0.65, Math.min(1.35, Math.min(Math.max(submenuCard.targetW, 120), Math.max(submenuCard.targetH, 120)) / 120.0))

            readonly property real beadW: 36
            readonly property real beadH: 44

            property var sOpenX: ({ x: 0, v: 0 })
            property var sOpenW: ({ x: 0, v: 0 })
            property var sOpenH: ({ x: 0, v: 0 })
            property var sAlpha: ({ x: 0, v: 0 })
            property var sContent: ({ x: 0, v: 0 })
            property var sNeckPulse: ({ x: 0, v: 0 })
            property var sPosY: ({ x: 8, v: 0 })
            property var sSizeW: ({ x: 226, v: 0 })
            property var sSizeH: ({ x: 100, v: 0 })

            property real animW: 36
            property real animH: 44
            property real animX: 0
            property real animY: 0
            property real animAlpha: 0
            property real contentReveal: 0
            property vector4d dropVec: Qt.vector4d(0, 0, 0, 0)

            function snapshotCurrent() {
                if (submenuCard.subOpen && submenuCard.liveSubItems.length > 0)
                    submenuCard.frozenSubItems = submenuCard.liveSubItems.slice();
                submenuCard.frozenSubW = submenuCard.liveTargetW;
                submenuCard.frozenSubH = submenuCard.liveTargetH;
                submenuCard.frozenSubAnchorY = menuWindow.submenuAnchorY;
                submenuCard.frozenOpensRight = submenuCard.liveOpensRight;
            }

            function syncGeometry() {
                const pX = submenuCard.sOpenX.x;
                const pW = submenuCard.sOpenW.x;
                const pH = submenuCard.sOpenH.x;
                const alpha = menuWindow.clamp(submenuCard.sAlpha.x, 0, 1);

                const curW = Math.max(32, submenuCard.beadW + (submenuCard.sSizeW.x - submenuCard.beadW) * Math.max(0, pW));
                const curH = Math.max(32, submenuCard.beadH + (submenuCard.sSizeH.x - submenuCard.beadH) * Math.max(0, pH));
                const parentEdgeX = submenuCard.opensRight ? (menuCard.x + menuCard.width) : menuCard.x;
                const beadX = submenuCard.opensRight ? (parentEdgeX - 2) : (parentEdgeX - submenuCard.beadW + 2);
                const endX = submenuCard.opensRight
                    ? (menuCard.x + menuCard.width + 6)
                    : Math.max(8, menuCard.x - curW - 6);
                const curX = beadX + (endX - beadX) * pX;
                const rawBeadY = submenuCard.targetAnchorY - submenuCard.beadH * 0.5;
                const curY = menuWindow.clamp(
                    rawBeadY + (submenuCard.sPosY.x - rawBeadY) * menuWindow.clamp(pH, 0, 1.15),
                    6,
                    Math.max(6, menuWindow.viewHeight - curH - 8)
                );

                submenuCard.animW = curW;
                submenuCard.animH = curH;
                submenuCard.animX = curX;
                submenuCard.animY = curY;
                submenuCard.animAlpha = alpha;
                submenuCard.contentReveal = submenuCard.retracting
                    ? menuWindow.clamp(submenuCard.sContent.x, 0, 1) * menuWindow.clamp((pW - 0.52) / 0.36, 0, 1)
                    : menuWindow.clamp(submenuCard.sContent.x, 0, 1);

                // Horizontal metaball meniscus neck bridging parent menuCard and submenuCard
                const u = Math.max(submenuGlass.unit, 0.28);
                let dropR = 0;
                let dropK = 0;
                const dir = submenuCard.opensRight ? 1 : -1;
                let feederX = parentEdgeX - dir * 3.0;

                if (submenuCard.retracting) {
                    const re = menuWindow.clamp(1.0 - menuWindow.clamp(pX, 0, 1) / 0.88, 0, 1);
                    if (re > 0.02 && alpha > 0.04) {
                        dropR = 13.0 * Math.sin(re * Math.PI * 0.72) * menuWindow.clamp(alpha * 1.4, 0, 1);
                        dropK = 21.0 * re;
                        feederX = parentEdgeX - dir * (3.0 + 2.0 * (1.0 - re));
                    }
                } else {
                    const openU = menuWindow.clamp(pX, 0, 1.25);
                    if (openU < 0.80) {
                        const t = menuWindow.clamp(openU / 0.80, 0, 1);
                        const taper = menuWindow.clamp(1.0 - t * t * t, 0, 1);
                        dropR = 14.0 * (1.0 - 0.56 * t) * taper * menuWindow.clamp(alpha * 1.5, 0, 1);
                        dropK = 22.0 * (1.0 - 0.48 * t) * taper;
                        feederX = parentEdgeX - dir * (2.0 + 4.0 * t);
                    }
                    const pulse = menuWindow.clamp(submenuCard.sNeckPulse.x, 0, 1);
                    if (pulse > 0.02) {
                        const pR = 11.5 * pulse;
                        const pK = 20.0 * pulse;
                        if (pR > dropR) {
                            dropR = pR;
                            dropK = Math.max(dropK, pK);
                            feederX = parentEdgeX - dir * 3.0;
                        }
                    }
                }

                if (dropR > 0.25 && dropK > 0.25) {
                    const minAnchorY = curY + 22;
                    const maxAnchorY = curY + Math.max(22, curH - 22);
                    const anchorY = menuWindow.clamp(submenuCard.targetAnchorY, minAnchorY, maxAnchorY);
                    const relX = feederX - (curX + curW * 0.5);
                    const relY = anchorY - (curY + curH * 0.5);
                    submenuCard.dropVec = Qt.vector4d(relX / u, relY / u, dropR / u, dropK / u);
                } else {
                    submenuCard.dropVec = Qt.vector4d(0, 0, 0, 0);
                }
            }

            function startOpen() {
                const resuming = submenuCard.retracting;
                submenuCard.retracting = false;
                submenuCard.wasOpen = true;
                submenuCard.snapshotCurrent();
                submenuCard.sPosY = { x: submenuCard.liveTargetY, v: 0 };
                submenuCard.sSizeW = { x: submenuCard.liveTargetW, v: 0 };
                submenuCard.sSizeH = { x: submenuCard.liveTargetH, v: 0 };
                if (!resuming) {
                    submenuCard.sOpenX = { x: 0, v: 0 };
                    submenuCard.sOpenW = { x: 0, v: 0 };
                    submenuCard.sOpenH = { x: 0, v: 0 };
                    submenuCard.sAlpha = { x: 0.08, v: 0 };
                    submenuCard.sContent = { x: 0, v: 0 };
                    submenuCard.sNeckPulse = { x: 0, v: 0 };
                }
                submenuCard.syncGeometry();
                submenuAnim.running = true;
            }

            function triggerSwitchPulse() {
                submenuCard.retracting = false;
                submenuCard.wasOpen = true;
                submenuCard.snapshotCurrent();
                submenuCard.sNeckPulse = { x: 0.88, v: 0 };
                submenuCard.sContent = { x: 0.35, v: 0 };
                submenuAnim.running = true;
            }

            function startRetract() {
                if (!submenuCard.activeVisual)
                    return;
                submenuCard.retracting = true;
                submenuCard.wasOpen = false;
                submenuCard.sNeckPulse = { x: 0, v: 0 };
                submenuAnim.running = true;
            }

            property int lastSubId: -999999
            onSubOpenChanged: {
                if (submenuCard.subOpen) {
                    const nextId = menuWindow.activeSubmenuItem?.id ?? -999999;
                    if (submenuCard.wasOpen && nextId !== submenuCard.lastSubId)
                        submenuCard.triggerSwitchPulse();
                    else
                        submenuCard.startOpen();
                    submenuCard.lastSubId = nextId;
                } else if (submenuCard.activeVisual && !submenuCard.retracting) {
                    submenuCard.startRetract();
                }
            }
            Connections {
                target: menuWindow
                function onActiveSubmenuItemChanged() {
                    if (submenuCard.subOpen) {
                        const nextId = menuWindow.activeSubmenuItem?.id ?? -999999;
                        if (submenuCard.wasOpen && nextId !== submenuCard.lastSubId) {
                            submenuCard.triggerSwitchPulse();
                            submenuCard.lastSubId = nextId;
                        }
                    }
                }
                function onSubmenuAnchorYChanged() {
                    if (submenuCard.subOpen) {
                        submenuCard.frozenSubAnchorY = menuWindow.submenuAnchorY;
                        submenuAnim.running = true;
                    }
                }
            }
            onLiveTargetWChanged: if (submenuCard.subOpen) { submenuCard.frozenSubW = submenuCard.liveTargetW; submenuAnim.running = true; }
            onLiveTargetHChanged: if (submenuCard.subOpen) { submenuCard.frozenSubH = submenuCard.liveTargetH; submenuAnim.running = true; }
            onLiveTargetYChanged: if (submenuCard.subOpen) { submenuAnim.running = true; }

            Component.onCompleted: {
                if (submenuCard.subOpen) {
                    submenuCard.lastSubId = menuWindow.activeSubmenuItem?.id ?? -999999;
                    submenuCard.startOpen();
                }
            }

            FrameAnimation {
                id: submenuAnim
                running: false
                onTriggered: {
                    const dt = frameTime;
                    let moving = false;

                    if (submenuCard.retracting) {
                        if (menuWindow.stepSpring(submenuCard.sOpenX, 0.0, 26.0, 0.94, dt)) moving = true;
                        if (menuWindow.stepSpring(submenuCard.sOpenW, 0.0, 27.0, 0.96, dt)) moving = true;
                        if (menuWindow.stepSpring(submenuCard.sOpenH, 0.0, 28.0, 0.96, dt)) moving = true;
                        if (menuWindow.stepSpring(submenuCard.sAlpha, 0.0, 28.0, 1.0, dt)) moving = true;
                        if (menuWindow.stepSpring(submenuCard.sContent, 0.0, 56.0, 1.0, dt)) moving = true;
                        if (menuWindow.stepSpring(submenuCard.sNeckPulse, 0.0, 28.0, 1.0, dt)) moving = true;
                    } else {
                        // Extend horizontally first with a meniscus neck, then bloom vertically.
                        if (menuWindow.stepSpring(submenuCard.sOpenX, 1.0, 20.0, 0.64, dt)) moving = true;
                        if (menuWindow.stepSpring(submenuCard.sOpenW, 1.0, 17.5, 0.67, dt)) moving = true;
                        if (menuWindow.stepSpring(submenuCard.sOpenH, 1.0, 14.5, 0.65, dt)) moving = true;
                        if (menuWindow.stepSpring(submenuCard.sAlpha, 1.0, 28.0, 1.0, dt)) moving = true;
                        if (menuWindow.stepSpring(submenuCard.sContent, 1.0, 21.0, 0.92, dt)) moving = true;
                        if (menuWindow.stepSpring(submenuCard.sNeckPulse, 0.0, 12.0, 0.85, dt)) moving = true;
                        if (menuWindow.stepSpring(submenuCard.sPosY, submenuCard.liveTargetY, 22.0, 0.76, dt)) moving = true;
                        if (menuWindow.stepSpring(submenuCard.sSizeW, submenuCard.liveTargetW, 22.0, 0.76, dt)) moving = true;
                        if (menuWindow.stepSpring(submenuCard.sSizeH, submenuCard.liveTargetH, 22.0, 0.76, dt)) moving = true;
                    }

                    submenuCard.syncGeometry();

                    if (submenuCard.retracting && (!moving || (submenuCard.sAlpha.x < 0.025 && submenuCard.sOpenX.x < 0.08))) {
                        submenuCard.retracting = false;
                        submenuCard.animAlpha = 0;
                        submenuCard.dropVec = Qt.vector4d(0, 0, 0, 0);
                        submenuAnim.running = false;
                        return;
                    }

                    if (!moving)
                        submenuAnim.running = false;
                }
            }

            visible: submenuCard.activeVisual
            width: submenuCard.animW
            height: submenuCard.animH
            x: submenuCard.animX
            y: submenuCard.animY
            opacity: submenuCard.animAlpha
            readonly property real radius: Appearance.liquidGlass.enabled
                ? Math.min(24, Math.min(submenuCard.width, submenuCard.height) * 0.5)
                : Math.min(Appearance.rounding.large, Math.min(submenuCard.width, submenuCard.height) * 0.5)

            Rectangle {
                anchors.fill: parent
                visible: !Appearance.liquidGlass.enabled
                radius: submenuCard.radius
                color: Appearance.colors.colPanelFrost
            }

            LiquidGlassSurface {
                id: submenuGlass
                anchors.fill: parent
                visible: Appearance.liquidGlass.enabled
                mode: Appearance.liquidGlass.mode
                darkMode: Appearance.liquidGlass.isDark
                surfaceColor: Appearance.liquidGlass.surfaceColor
                prismColor: Appearance.liquidGlass.prismColor
                prismStrength: Appearance.liquidGlass.prismStrength
                minCompositorAlpha: 0.06
                optics: Appearance.liquidGlass.panelOptics
                borderAlpha: Appearance.liquidGlass.panelOptics.borderAlpha
                borderWidth: Appearance.liquidGlass.panelOptics.borderWidth
                designUnit: submenuCard.cardUnit
                padX: 64
                padTop: 44
                padBottom: 44
                radius: submenuCard.radius
                color: Appearance.colors.colPanelFrost
                useCompositorPlugin: Appearance.liquidGlass.enabled && menuWindow.visible && submenuCard.visible && submenuCard.opacity > 0.01
                compositorId: "shell:appSubMenu:" + (menuWindow.screen?.name ?? "default")
                compositorLayer: "top"
                compositorMonitor: menuWindow.screen?.name ?? ""
                compositorX: (menuWindow.monitorData?.x ?? 0) + submenuCard.x
                compositorY: (menuWindow.monitorData?.y ?? 0) + menuWindow.topOffset + submenuCard.y
                opacity: submenuCard.opacity
                shadowEnabled: true
                interactive: false
                hoverWobble: false
                dropletEnabled: false
                extraDrop: submenuCard.dropVec
            }

            HoverHandler {
                enabled: submenuCard.subOpen
                onHoveredChanged: {
                    menuWindow.subCardHovered = hovered;
                    if (!submenuCard.subOpen)
                        return;
                    if (hovered)
                        submenuCloseTimer.stop();
                    else
                        submenuCloseTimer.restart();
                }
            }

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
                enabled: submenuCard.subOpen
            }

            ClippingRectangle {
                anchors.fill: parent
                clip: true
                radius: submenuCard.radius
                color: "transparent"

                MenuListContent {
                    id: subList
                    x: 8 + (1.0 - submenuCard.contentReveal) * (submenuCard.opensRight ? -10 : 10)
                    y: 8
                    width: subList.implicitWidth
                    height: subList.implicitHeight
                    opacity: submenuCard.contentReveal
                    enabled: submenuCard.subOpen
                    items: submenuCard.shownSubItems
                    allowSubmenu: false
                    highlightedIndex: menuWindow.subHighlightedIndex
                }
            }
        }
    }
}
