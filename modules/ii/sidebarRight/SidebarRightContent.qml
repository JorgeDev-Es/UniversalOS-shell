pragma ComponentBehavior: Bound

import qs
import qs.services
import UniversalOS.Libs.Services
import UniversalOS.Libs
import UniversalOS.Libs.Widgets
import UniversalOS.Libs.Functions
import qs.modules.common.functions
import qs.modules.common.models.quickToggles
import UniversalOS.Libs.Tacit
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Bluetooth
import UniversalOS.Kit
import UniversalOS.LiquidGlass 1.0
import qs.modules.ii.sidebarRight.bluetoothDevices
import qs.modules.ii.sidebarRight.vpn
import qs.modules.ii.sidebarRight.nightLight
import qs.modules.ii.sidebarRight.volumeMixer
import qs.modules.ii.sidebarRight.wifiNetworks

/**
 * Redesigned Control Center (Quick Settings), embedded inside the top bar's morphing
 * Liquid Glass surface next to Notifications (same 410px width for seamless switching).
 *
 * Layout:
 *   1. Utility header: time + date on the left, Glass Tone / Settings / Session buttons right.
 *   2. Primary 2×2 connectivity cards: circular icon badge directly toggles power on click,
 *      card body / chevron expands the inline submenu (right-click still toggles power).
 *   3. Secondary row: 6 tactile circular glass toggles + animated More chevron button.
 *   4. Expandable More drawer: labeled 2-column compact tile grid + Edit/Done pill button.
 *   5. Inline submenu card: expands smoothly in flow above the sliders (never overlaps).
 *   6. Unified Sliders card: Brightness and Sound rows with clickable icons, capsule Liquid
 *      Glass tracks with refractive lens thumbs, and a direct Sound mixer button.
 *
 * Preserves arrangement persistence (`Directories.state/user/sidebar-arrangement.json`),
 * drag-and-drop reordering in edit mode, arrow-key reordering, and single-step Undo (Ctrl+Z).
 */
Item {
    id: root

    property int sidebarWidth: Appearance.sizes.notificationPopupWidth
    property int sidebarPadding: Kit.tokens.space.l
    readonly property real topPadding: root.embedded ? Kit.tokens.space.m : root.sidebarPadding
    readonly property int sectionGap: Kit.tokens.space.m
    readonly property int primaryGap: Appearance.spacing.smallish
    readonly property int primaryHeight: 68
    readonly property int secondaryGap: Kit.tokens.space.s
    readonly property int drawerTileHeight: 48

    property bool showAudioOutputDialog: false
    property bool showAudioInputDialog: false
    property bool showBluetoothDialog: false
    property bool showNightLightDialog: false
    property bool showWifiDialog: false
    property bool showVpn: false

    readonly property var sectionFlags: [
        "showWifiDialog",
        "showVpn",
        "showBluetoothDialog",
        "showAudioOutputDialog",
        "showAudioInputDialog",
        "showNightLightDialog"
    ]
    readonly property bool submenuActive: root.sectionFlags.some(f => root[f])

    function only(flag) {
        for (const f of root.sectionFlags)
            if (f !== flag && root[f])
                root[f] = false;
    }
    function closeSubmenus() {
        for (const f of root.sectionFlags)
            root[f] = false;
    }

    onShowWifiDialogChanged: if (showWifiDialog) only("showWifiDialog")
    onShowVpnChanged: if (showVpn) only("showVpn")
    onShowBluetoothDialogChanged: if (showBluetoothDialog) only("showBluetoothDialog")
    onShowAudioOutputDialogChanged: if (showAudioOutputDialog) only("showAudioOutputDialog")
    onShowAudioInputDialogChanged: if (showAudioInputDialog) only("showAudioInputDialog")
    onShowNightLightDialogChanged: if (showNightLightDialog) only("showNightLightDialog")

    Connections {
        target: GlobalStates
        function onSidebarRightOpenChanged() {
            if (!GlobalStates.sidebarRightOpen) {
                root.closeSubmenus();
                root.drawerOpen = false;
                root.editMode = false;
                _undoBox.hide();
            }
        }
    }

    // ------------------------------------------------------------------ theme roles
    readonly property bool glassEnabled: Appearance.liquidGlass.enabled
    readonly property bool glassDark: Appearance.liquidGlass.isDark
    readonly property color accentColor: root.glassEnabled ? Appearance.liquidGlass.sliderFill : Tacit.accent

    readonly property color cardFill: root.glassEnabled
        ? Appearance.liquidGlass.pillFill
        : ColorUtils.mix(Tacit.inkMain, Tacit.ground, 0.05)
    readonly property color cardFillHover: root.glassEnabled
        ? Appearance.liquidGlass.pillFillHover
        : ColorUtils.mix(Tacit.inkMain, Tacit.ground, 0.08)
    readonly property color cardFillActive: root.glassEnabled
        ? ColorUtils.applyAlpha(root.accentColor, root.glassDark ? 0.16 : 0.11)
        : Tacit.raised
    readonly property color cardFillActiveHover: root.glassEnabled
        ? ColorUtils.applyAlpha(root.accentColor, root.glassDark ? 0.22 : 0.16)
        : Tacit.raisedHot
    readonly property color recessedFill: root.glassEnabled
        ? ColorUtils.applyAlpha(Tacit.inkMain, root.glassDark ? 0.045 : 0.035)
        : ColorUtils.mix(Tacit.inkMain, Tacit.ground, 0.03)

    readonly property color badgeFillOn: root.glassEnabled
        ? Appearance.liquidGlass.pillFillActive
        : Tacit.accent
    readonly property color badgeFillOnHover: root.glassEnabled
        ? Appearance.liquidGlass.pillFillActiveHover
        : ColorUtils.mix(Tacit.inkMain, Tacit.accent, 0.12)
    readonly property color badgeFillOff: root.glassEnabled
        ? ColorUtils.applyAlpha(Tacit.inkMain, root.glassDark ? 0.10 : 0.075)
        : ColorUtils.mix(Tacit.inkMain, Tacit.ground, 0.10)
    readonly property color badgeFillOffHover: root.glassEnabled
        ? ColorUtils.applyAlpha(Tacit.inkMain, root.glassDark ? 0.16 : 0.12)
        : ColorUtils.mix(Tacit.inkMain, Tacit.ground, 0.15)

    readonly property color rimColor: root.glassEnabled ? Appearance.liquidGlass.pillBorder : Tacit.hairline
    readonly property color rimActiveColor: root.glassEnabled
        ? ColorUtils.applyAlpha(root.accentColor, root.glassDark ? 0.44 : 0.34)
        : ColorUtils.applyAlpha(Tacit.accent, 0.45)
    readonly property color rimFocusOpenColor: root.glassEnabled
        ? ColorUtils.applyAlpha(root.accentColor, root.glassDark ? 0.68 : 0.56)
        : Tacit.accent
    readonly property color specularTopColor: root.glassEnabled
        ? ColorUtils.applyAlpha(Appearance.liquidGlass.rimPrimary, root.glassDark ? 0.36 : 0.62)
        : "transparent"
    readonly property color specularBottomColor: root.glassEnabled
        ? ColorUtils.applyAlpha(Appearance.liquidGlass.rimPrimary, root.glassDark ? 0.14 : 0.28)
        : "transparent"
    readonly property color thumbColor: root.glassDark ? Tacit.inkMain : Tacit.inkOnAccent
    readonly property color riskHoverFill: ColorUtils.applyAlpha(Tacit.kit.risk, root.glassDark ? 0.18 : 0.12)
    readonly property color riskHoverBorder: ColorUtils.applyAlpha(Tacit.kit.risk, root.glassDark ? 0.44 : 0.34)

    // Kept for backwards compatibility with any external reference to these names.
    readonly property color colPillOn: root.badgeFillOn
    readonly property color colPillOnHover: root.badgeFillOnHover
    readonly property color colPillOff: root.cardFill
    readonly property color colPillOffHover: root.cardFillHover

    // ------------------------------------------------------------------ undo
    property var _undoSnapshot: null
    function pushUndo(line) {
        _undoSnapshot = {
            primary: root.primary.slice(),
            secondary: root.secondary.slice()
        };
        _undoBox.show(line, "Undo");
    }
    function doUndo() {
        if (!root._undoSnapshot)
            return;
        const s = root._undoSnapshot;
        root.primary = s.primary.slice();
        root.secondary = s.secondary.slice();
        root._undoSnapshot = null;
        root.saveArrangement();
        _undoBox.hide();
    }

    // ------------------------------------------------------------------ arrangement
    readonly property list<string> defaultPrimary: ["wifi", "bluetooth", "vpn", "nightLight"]
    readonly property list<string> defaultSecondary: ["mic", "notifications", "keepAwake"]
    property list<string> primary
    property list<string> secondary
    readonly property bool arrangementLoaded: primary.length > 0 || secondary.length > 0

    function loadArrangement() {
        const known = id => root.catalogEntry(id) !== null;
        const p = (arrangementAdapter.primary ?? []).filter(known);
        const s = (arrangementAdapter.secondary ?? []).filter(known);
        root.primary = p.length > 0 ? p : root.defaultPrimary.filter(id => !s.includes(id));
        root.secondary = s.length > 0 ? s : root.defaultSecondary.filter(id => !p.includes(id));
    }
    function saveArrangement() {
        arrangementAdapter.primary = root.primary;
        arrangementAdapter.secondary = root.secondary;
        arrangementFile.writeAdapter();
    }
    function demote(id) {
        root.primary = root.primary.filter(v => v !== id);
        root.secondary = root.secondary.filter(v => v !== id);
        root.saveArrangement();
    }

    // ------------------------------------------------------------------ drag & drop
    property bool dragging: false
    property string dragTarget: ""
    property string dragIcon: ""
    property string dragName: ""
    property point dragPoint

    function beginDrag(icon, name, rootPos) {
        root.dragIcon = icon;
        root.dragName = name;
        root.dragPoint = rootPos;
        root.dragging = true;
    }
    function moveDrag(rootPos) {
        root.dragPoint = rootPos;
    }
    function primaryIndex(pointInGrid) {
        const cell = (root.togglesWidth - root.primaryGap) / 2;
        const col = Math.min(1, Math.max(0, Math.floor((pointInGrid.x + root.primaryGap / 2) / (cell + root.primaryGap))));
        const row = Math.min(1, Math.max(0, Math.floor((pointInGrid.y + root.primaryGap / 2) / (root.primaryHeight + root.primaryGap))));
        return row * 2 + col;
    }
    function secondaryIndex(pointInGrid) {
        const pitch = root.secondarySize + root.secondaryGap;
        const idx = Math.min(6, Math.max(0, Math.floor(pointInGrid.x / pitch)));
        return idx < 6 ? idx : -1;
    }
    function zoneAt(rootPos) {
        const p0 = primaryZone.mapToItem(root, 0, 0);
        const s0 = secondaryZone.mapToItem(root, 0, 0);
        if (rootPos.x >= p0.x && rootPos.x < p0.x + primaryZone.width
            && rootPos.y >= p0.y && rootPos.y < p0.y + primaryZone.height)
            return "primary";
        if (rootPos.x >= s0.x && rootPos.x < s0.x + secondaryZone.width
            && rootPos.y >= s0.y && rootPos.y < s0.y + secondaryZone.height)
            return "secondary";
        return "";
    }
    function endDrag(rootPos) {
        const pill = root.dragTarget;
        const name = root.dragName;
        root.dragging = false;
        root.dragTarget = "";
        root.dragIcon = "";
        root.dragName = "";
        if (pill.length === 0)
            return;
        const zone = root.zoneAt(rootPos);
        root.pushUndo(Translation.tr("Moved %1").arg(name));
        if (zone === "primary") {
            root.promoteAt(pill, "primary", root.primaryIndex(root.mapToItem(primaryZone, rootPos.x, rootPos.y)));
        } else if (zone === "secondary") {
            const idx = root.secondaryIndex(root.mapToItem(secondaryZone, rootPos.x, rootPos.y));
            if (idx >= 0)
                root.promoteAt(pill, "secondary", idx);
            else
                root.demote(pill);
        } else {
            root.demote(pill);
        }
    }
    function cancelDrag() {
        root.dragging = false;
        root.dragTarget = "";
        root.dragIcon = "";
        root.dragName = "";
    }
    function promoteAt(id, level, index) {
        root.demote(id);
        if (level === "primary") {
            const i = Math.max(0, Math.min(index ?? 0, 3));
            const list = root.primary.filter(v => v !== id);
            list.splice(i, 0, id);
            if (list.length > 4) {
                const retired = list[4];
                root.primary = list.slice(0, 4);
                root.secondary = root.secondary.filter(v => v !== retired);
            } else {
                root.primary = list;
            }
        } else {
            const i = Math.max(0, Math.min(index ?? 0, 5));
            const list = root.secondary.filter(v => v !== id);
            list.splice(i, 0, id);
            if (list.length > 6) {
                const retired = list[6];
                root.secondary = list.slice(0, 6);
                root.primary = root.primary.filter(v => v !== retired);
            } else {
                root.secondary = list;
            }
        }
        root.saveArrangement();
    }

    // ------------------------------------------------------------------ keyboard
    property string pendingFocus: ""
    function focusNext(id) {
        if (id.length > 0)
            root.pendingFocus = id;
    }
    function keyboardMove(id, name, level, dir) {
        if (level === "primary") {
            const i = root.primary.indexOf(id);
            if ((dir === "left" || dir === "right") && i >= 0) {
                const j = i + (dir === "left" ? -1 : 1);
                if (j < 0 || j >= root.primary.length)
                    return;
                root.pushUndo(Translation.tr("Swapped %1 with its neighbour").arg(name));
                const list = root.primary.slice();
                list[i] = list[j];
                list[j] = id;
                root.primary = list;
                root.saveArrangement();
                root.focusNext(id);
            } else if (dir === "down") {
                root.pushUndo(Translation.tr("Moved %1 to the row").arg(name));
                root.promoteAt(id, "secondary", root.secondary.length);
                root.focusNext(id);
            }
        } else if (level === "secondary") {
            const i = root.secondary.indexOf(id);
            if ((dir === "left" || dir === "right") && i >= 0) {
                const j = i + (dir === "left" ? -1 : 1);
                if (j < 0 || j >= root.secondary.length)
                    return;
                root.pushUndo(Translation.tr("Swapped %1 with its neighbour").arg(name));
                const list = root.secondary.slice();
                list[i] = list[j];
                list[j] = id;
                root.secondary = list;
                root.saveArrangement();
                root.focusNext(id);
            } else if (dir === "up") {
                root.pushUndo(Translation.tr("Moved %1 to the top buttons").arg(name));
                root.promoteAt(id, "primary", root.primary.length);
                root.focusNext(id);
            } else if (dir === "down") {
                root.pushUndo(Translation.tr("Moved %1 to More").arg(name));
                root.demote(id);
                root.focusNext(id);
            }
        } else if (level === "drawer") {
            if (dir === "up") {
                root.pushUndo(Translation.tr("Moved %1 to the top buttons").arg(name));
                root.promoteAt(id, "primary", root.primary.length);
                root.focusNext(id);
            }
        }
    }

    // ------------------------------------------------------------------ catalog
    readonly property var toggleCatalog: [
        ["wifi", networkComp, "showWifiDialog"],
        ["vpn", vpnComp, "showVpn"],
        ["bluetooth", bluetoothComp, "showBluetoothDialog"],
        ["notifications", notificationComp, ""],
        ["nightLight", nightLightComp, "showNightLightDialog"],
        ["mic", micComp, "showAudioInputDialog"],
        ["keepAwake", idleComp, ""],
        ["audio", audioComp, "showAudioOutputDialog"],
        ["screenRecord", screenRecordComp, ""],
        ["screenSnip", screenSnipComp, ""],
        ["colorPicker", colorPickerComp, ""],
        ["darkMode", darkModeComp, ""],
        ["glassTone", liquidGlassToneComp, ""],
        ["powerProfiles", powerProfilesComp, ""],
        ["osk", oskComp, ""],
        ["wallpaper", wallpaperComp, ""]
    ]
    function catalogEntry(id) {
        return root.toggleCatalog.find(e => e[0] === id) ?? null;
    }

    function rowIds() {
        return root.secondary.concat(root.rowFillerIds());
    }
    function unplacedIds() {
        return root.toggleCatalog.map(e => e[0]).filter(id => root.primary.indexOf(id) < 0 && root.secondary.indexOf(id) < 0);
    }
    function rowFillerIds() {
        return root.unplacedIds().slice(0, 6 - root.secondary.length);
    }
    function drawerIds() {
        const filler = root.rowFillerIds();
        return root.unplacedIds().filter(id => filler.indexOf(id) < 0);
    }

    // ------------------------------------------------------------------ geometry
    property real maxHeight: 700
    property bool compositorEnabled: false
    property string compositorMonitor: ""
    property real screenRightEdge: 0
    property real screenBottomEdge: 0
    property real screenTopEdge: 0
    property real slideOffsetY: 0
    property bool embedded: false

    readonly property real resolvedWidth: Math.min(root.sidebarWidth, Appearance.sizes.sidebarWidth)
    readonly property real togglesWidth: Math.max(280, root.resolvedWidth - root.sidebarPadding * 2)
    readonly property int secondarySize: Math.floor((root.togglesWidth - root.secondaryGap * 6) / 7)
    readonly property real primaryTileWidth: (root.togglesWidth - root.primaryGap) / 2
    readonly property real drawerTileWidth: (root.togglesWidth - root.secondaryGap) / 2

    implicitWidth: root.resolvedWidth
    implicitHeight: Math.min(column.implicitHeight + root.topPadding + root.sidebarPadding, root.maxHeight)

    property var brightnessMonitor: Brightness.getMonitorForScreen(root.QsWindow.window?.screen)
    property bool drawerOpen: false
    property bool editMode: false

    readonly property QtObject arrangementView: arrangementFile

    FileView {
        id: arrangementFile
        objectName: "arrangementFile"
        path: `${Directories.state}/user/sidebar-arrangement.json`
        watchChanges: true
        blockLoading: true
        printErrors: false
        onFileChanged: root.loadArrangement()
        onLoaded: root.loadArrangement()
        adapter: JsonAdapter {
            id: arrangementAdapter
            property list<string> primary: []
            property list<string> secondary: []
        }
    }

    Rectangle {
        id: sidebarRightBackground
        anchors.fill: parent
        color: "transparent"
        radius: Appearance.rounding.verylarge

        Item {
            id: panelContent
            anchors.fill: parent

            DockedRect {
                id: dockedBg
                anchors.fill: parent
                visible: !root.embedded
                edge: "top-right"
                floating: root.glassEnabled
                useCompositorPlugin: root.glassEnabled && root.compositorEnabled && !root.embedded
                compositorId: "shell:sidebarRight"
                compositorMonitor: root.compositorMonitor
                compositorX: root.screenRightEdge - dockedBg.width
                compositorY: root.screenTopEdge > 0 ? root.screenTopEdge : (root.screenBottomEdge - dockedBg.height + root.slideOffsetY)
                designUnit: 0.85
                cornerRadius: root.glassEnabled ? 32 : sidebarRightBackground.radius
                fillet: root.glassEnabled ? 0 : 12
                color: Appearance.colors.colPanelFrost
            }

            StyledFlickable {
                id: body
                anchors.fill: parent
                anchors.leftMargin: root.sidebarPadding
                anchors.rightMargin: root.sidebarPadding
                anchors.topMargin: root.topPadding
                anchors.bottomMargin: root.sidebarPadding
                contentHeight: column.implicitHeight
                interactive: contentHeight > height
                clip: true

                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Escape) {
                        if (root.submenuActive)
                            root.closeSubmenus();
                        else if (root.drawerOpen)
                            root.drawerOpen = false;
                        else
                            root.editMode = false;
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Z && (event.modifiers & Qt.ControlModifier)) {
                        root.doUndo();
                        event.accepted = true;
                    }
                }

                ColumnLayout {
                    id: column
                    width: body.width
                    spacing: root.sectionGap

                    // -------------------------------------------------- 1. Utility header
                    // Time & date anchored at the top-left (the center clock hides while this
                    // panel is open), with quick action glass buttons anchored top-right so
                    // they never shift downward when a submenu or the More drawer expands.
                    RowLayout {
                        id: headerRow
                        Layout.fillWidth: true
                        Layout.preferredHeight: 36
                        spacing: Kit.tokens.space.s

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: 2
                            spacing: 7

                            StyledText {
                                text: DateTime.time
                                font.family: Appearance.font.family.numbers
                                font.pixelSize: Appearance.font.pixelSize.larger
                                font.weight: Font.DemiBold
                                color: Tacit.inkMain
                            }
                            StyledText {
                                text: "·"
                                font.pixelSize: Appearance.font.pixelSize.smallie
                                font.weight: Font.Medium
                                color: Tacit.inkFaint
                            }
                            StyledText {
                                Layout.fillWidth: true
                                text: DateTime.longDate
                                elide: Text.ElideRight
                                font.family: Appearance.font.family.main
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.Medium
                                color: Tacit.inkMeta
                            }
                        }

                        Row {
                            Layout.alignment: Qt.AlignVCenter
                            spacing: 6

                            HeaderIconButton {
                                visible: root.glassEnabled
                                glyph: root.glassDark ? "light_mode" : "dark_mode"
                                label: root.glassDark
                                    ? Translation.tr("Switch Liquid Glass to Light")
                                    : Translation.tr("Switch Liquid Glass to Dark")
                                tip: root.glassDark
                                    ? Translation.tr("Light Glass")
                                    : Translation.tr("Dark Glass")
                                onActivated: {
                                    Config.options.appearance.liquidGlassTone = root.glassDark ? "light" : "dark";
                                }
                            }
                            HeaderIconButton {
                                glyph: "settings"
                                label: Translation.tr("Settings")
                                tip: Translation.tr("Settings")
                                onActivated: {
                                    GlobalStates.sidebarRightOpen = false;
                                    SettingsApp.open("");
                                }
                            }
                            HeaderIconButton {
                                glyph: "power_settings_new"
                                destructive: true
                                label: Translation.tr("Ends the session")
                                tip: Translation.tr("Ends the session")
                                onActivated: {
                                    GlobalStates.sidebarRightOpen = false;
                                    GlobalStates.sessionOpen = true;
                                }
                            }
                        }
                    }

                    // -------------------------------------------------- 2. Controls stack
                    // Placed manually (not in a layout) so animated drawers/submenus carry
                    // their own trailing/leading gaps inside their animated height with zero snap.
                    Item {
                        id: togglesBlock
                        Layout.fillWidth: true
                        implicitWidth: root.togglesWidth
                        implicitHeight: slidersCard.y + slidersCard.height

                        // --- Primary 2×2 connectivity grid
                        Item {
                            id: primaryZone
                            objectName: "primaryZone"
                            x: 0
                            y: 0
                            readonly property int rows: Math.ceil(Math.max(1, root.primary.length) / 2)
                            implicitWidth: root.togglesWidth
                            implicitHeight: primaryZone.rows * root.primaryHeight + (primaryZone.rows - 1) * root.primaryGap
                            width: implicitWidth
                            height: implicitHeight

                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: -6
                                radius: 24
                                color: ColorUtils.applyAlpha(root.accentColor, 0.14)
                                border.width: 1
                                border.color: ColorUtils.applyAlpha(root.accentColor, 0.36)
                                opacity: root.dragging && root.zoneAt(root.dragPoint) === "primary" ? 1 : 0
                                Behavior on opacity {
                                    NumberAnimation { duration: Kit.ms(Kit.motion("fadeFast").ms) }
                                }
                            }

                            Grid {
                                id: primaryGrid
                                columns: 2
                                spacing: root.primaryGap

                                Repeater {
                                    model: root.primary
                                    delegate: PrimaryPill {
                                        required property string modelData
                                        pillId: modelData
                                        editMode: root.editMode
                                        onDemoted: id => root.demote(id)
                                    }
                                }
                            }
                        }

                        // --- Secondary quick actions row (6 circles + More disclosure)
                        Item {
                            id: secondaryZone
                            objectName: "secondaryZone"
                            y: primaryZone.height + root.sectionGap
                            implicitWidth: root.togglesWidth
                            implicitHeight: root.secondarySize
                            width: implicitWidth
                            height: implicitHeight

                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: -5
                                radius: (height) / 2
                                color: ColorUtils.applyAlpha(root.accentColor, 0.14)
                                border.width: 1
                                border.color: ColorUtils.applyAlpha(root.accentColor, 0.36)
                                opacity: root.dragging && root.zoneAt(root.dragPoint) === "secondary" ? 1 : 0
                                Behavior on opacity {
                                    NumberAnimation { duration: Kit.ms(Kit.motion("fadeFast").ms) }
                                }
                            }

                            Row {
                                id: secondaryGrid
                                objectName: "secondaryGrid"
                                anchors.horizontalCenter: parent.horizontalCenter
                                spacing: root.secondaryGap

                                Repeater {
                                    model: root.rowIds()
                                    delegate: TogglePill {
                                        required property string modelData
                                        pillId: modelData
                                        editMode: root.editMode
                                        onDemoted: id => root.demote(id)
                                    }
                                }

                                // Expand / collapse the More drawer
                                Item {
                                    id: moreButton
                                    width: root.secondarySize
                                    height: root.secondarySize
                                    activeFocusOnTab: true
                                    readonly property bool keyboardFocus: moreButton.activeFocus
                                        && (moreButton.focusReason === Qt.TabFocusReason
                                            || moreButton.focusReason === Qt.BacktabFocusReason
                                            || moreButton.focusReason === Qt.ShortcutFocusReason)

                                    scale: moreArea.pressed ? 0.91 : (moreArea.containsMouse ? 1.04 : 1.0)
                                    Behavior on scale { Anim { type: Anim.FastSpatial } }

                                    SpecularSurface {
                                        anchors.fill: parent
                                        radius: height / 2
                                        fillColor: root.drawerOpen
                                            ? (moreArea.containsMouse ? root.cardFillActiveHover : root.cardFillActive)
                                            : (moreArea.containsMouse ? root.cardFillHover : root.cardFill)
                                        strokeColor: root.drawerOpen ? root.rimActiveColor : root.rimColor
                                    }

                                    Symbol {
                                        anchors.centerIn: parent
                                        text: "expand_more"
                                        size: Kit.tokens.icon.nav
                                        color: root.drawerOpen ? root.accentColor : Tacit.inkMain
                                        rotation: root.drawerOpen ? 180 : 0
                                        Behavior on rotation { Anim { type: Anim.FastSpatial } }
                                    }

                                    FocusRing {
                                        shown: moreButton.keyboardFocus
                                        corner: height / 2
                                    }

                                    MouseArea {
                                        id: moreArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.drawerOpen = !root.drawerOpen
                                    }

                                    StyledToolTip {
                                        extraVisibleCondition: moreArea.containsMouse
                                        text: root.drawerOpen ? Translation.tr("Fewer controls") : Translation.tr("More controls")
                                    }

                                    Keys.onPressed: event => {
                                        Kit.focusVisible = true;
                                        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                                            root.drawerOpen = !root.drawerOpen;
                                            event.accepted = true;
                                        }
                                    }

                                    Accessible.role: Accessible.Button
                                    Accessible.name: Translation.tr("More")
                                    Accessible.checkable: true
                                    Accessible.checked: root.drawerOpen
                                }
                            }
                        }

                        // --- Expandable More drawer (labeled 2-column compact tile grid)
                        Item {
                            id: drawerWrapper
                            x: 0
                            y: secondaryZone.y + secondaryZone.height
                            width: root.togglesWidth
                            implicitHeight: root.drawerOpen ? (drawerColumn.implicitHeight + root.sectionGap) : 0
                            height: implicitHeight
                            visible: implicitHeight > 0.5
                            clip: true

                            Behavior on implicitHeight {
                                Anim { type: Anim.Emphasized }
                            }

                            ColumnLayout {
                                id: drawerColumn
                                objectName: "drawerColumn"
                                x: 0
                                y: root.sectionGap
                                width: parent.width
                                spacing: Kit.tokens.space.s

                                Hairline {}

                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 28
                                    spacing: Kit.tokens.space.s

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: root.dragging
                                            ? Translation.tr("Drop on top cards or row · Elsewhere keeps it here")
                                            : (root.editMode
                                                ? Translation.tr("Drag controls to rearrange")
                                                : Translation.tr("More controls"))
                                        elide: Text.ElideRight
                                        font.pixelSize: Appearance.font.pixelSize.tiny
                                        font.weight: Font.Medium
                                        color: Tacit.inkMeta
                                    }

                                    Item {
                                        id: editPill
                                        implicitWidth: editPillRow.implicitWidth + 20
                                        implicitHeight: 26
                                        activeFocusOnTab: true
                                        readonly property bool keyboardFocus: editPill.activeFocus
                                            && (editPill.focusReason === Qt.TabFocusReason
                                                || editPill.focusReason === Qt.BacktabFocusReason
                                                || editPill.focusReason === Qt.ShortcutFocusReason)

                                        scale: editArea.pressed ? 0.94 : 1.0
                                        Behavior on scale { Anim { type: Anim.FastSpatial } }

                                        SpecularSurface {
                                            anchors.fill: parent
                                            radius: height / 2
                                            fillColor: root.editMode
                                                ? (editArea.containsMouse ? root.badgeFillOnHover : root.badgeFillOn)
                                                : (editArea.containsMouse ? root.cardFillHover : root.cardFill)
                                            strokeColor: root.editMode ? root.rimActiveColor : root.rimColor
                                        }

                                        Row {
                                            id: editPillRow
                                            anchors.centerIn: parent
                                            spacing: 5
                                            Symbol {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: root.editMode ? "check" : "edit"
                                                size: 14
                                                color: root.editMode ? Tacit.inkOnAccent : Tacit.inkSec
                                            }
                                            StyledText {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: root.editMode ? Translation.tr("Done") : Translation.tr("Edit")
                                                font.pixelSize: Appearance.font.pixelSize.tiny
                                                font.weight: Font.DemiBold
                                                color: root.editMode ? Tacit.inkOnAccent : Tacit.inkMain
                                            }
                                        }

                                        FocusRing {
                                            shown: editPill.keyboardFocus
                                            corner: height / 2
                                        }

                                        MouseArea {
                                            id: editArea
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: root.editMode = !root.editMode
                                        }

                                        Keys.onPressed: event => {
                                            Kit.focusVisible = true;
                                            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                                                root.editMode = !root.editMode;
                                                event.accepted = true;
                                            }
                                        }

                                        Accessible.role: Accessible.Button
                                        Accessible.name: root.editMode ? Translation.tr("Done") : Translation.tr("Edit")
                                        Accessible.checkable: true
                                        Accessible.checked: root.editMode
                                    }
                                }

                                Grid {
                                    id: drawerGrid
                                    objectName: "drawerGrid"
                                    Layout.fillWidth: true
                                    columns: 2
                                    spacing: root.secondaryGap

                                    Repeater {
                                        model: root.drawerIds()
                                        delegate: DrawerPill {
                                            required property string modelData
                                            pillId: modelData
                                            editMode: root.editMode
                                        }
                                    }
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    visible: root.drawerIds().length === 0
                                    horizontalAlignment: Text.AlignHCenter
                                    topPadding: 6
                                    bottomPadding: 4
                                    text: Translation.tr("All controls are placed above")
                                    font.pixelSize: Appearance.font.pixelSize.tiny
                                    color: Tacit.inkMeta
                                }
                            }
                        }

                        // --- Inline expandable submenu card (Wi-Fi, VPN, Bluetooth, Audio, Night Light)
                        Item {
                            id: submenuWrapper
                            x: 0
                            y: drawerWrapper.y + drawerWrapper.height
                            width: root.togglesWidth
                            implicitHeight: root.submenuActive ? (submenuCard.height + root.sectionGap) : 0
                            height: implicitHeight
                            visible: implicitHeight > 0.5
                            clip: true

                            Behavior on implicitHeight {
                                Anim { type: Anim.Emphasized }
                            }

                            SpecularSurface {
                                id: submenuCard
                                x: 0
                                y: root.sectionGap
                                width: parent.width
                                height: submenuColumn.implicitHeight + 14
                                radius: root.glassEnabled ? 20 : Kit.tokens.radius.panel
                                fillColor: root.recessedFill
                                strokeColor: root.rimColor

                                opacity: root.submenuActive ? 1 : 0
                                Behavior on opacity { Anim { type: Anim.DefaultEffects } }

                                ColumnLayout {
                                    id: submenuColumn
                                    anchors.top: parent.top
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.topMargin: 6
                                    anchors.bottomMargin: 8
                                    anchors.leftMargin: Kit.tokens.space.s
                                    anchors.rightMargin: Kit.tokens.space.s
                                    spacing: 0

                                    WifiSection {
                                        shown: root.showWifiDialog
                                    }
                                    VpnSection {
                                        shown: root.showVpn
                                    }
                                    BluetoothSection {
                                        shown: root.showBluetoothDialog
                                    }
                                    AudioSection {
                                        input: false
                                        shown: root.showAudioOutputDialog
                                    }
                                    AudioSection {
                                        input: true
                                        shown: root.showAudioInputDialog
                                    }
                                    NightLightSection {
                                        shown: root.showNightLightDialog
                                    }
                                }
                            }
                        }

                        // --- Unified Sliders glass card (Display Brightness + Sound Volume)
                        SpecularSurface {
                            id: slidersCard
                            x: 0
                            y: submenuWrapper.y + submenuWrapper.height + root.sectionGap
                            width: root.togglesWidth
                            height: slidersColumn.implicitHeight + 24
                            radius: root.glassEnabled ? 20 : Kit.tokens.radius.slab
                            fillColor: root.cardFill
                            strokeColor: root.rimColor

                            ColumnLayout {
                                id: slidersColumn
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.leftMargin: 14
                                anchors.rightMargin: 14
                                spacing: 10

                                LineSlider {
                                    Layout.fillWidth: true
                                    glyph: "brightness_6"
                                    label: Translation.tr("Brightness")
                                    value: root.brightnessMonitor?.brightness ?? 0
                                    onMoved: v => {
                                        if (Hyprsunset.gamma !== 100 && (root.brightnessMonitor?.brightness ?? 1) < 0.01)
                                            Hyprsunset.setGamma(100);
                                        root.brightnessMonitor?.setBrightness(Math.max(0.02, v));
                                    }
                                }

                                Hairline {}

                                LineSlider {
                                    id: soundSlider
                                    Layout.fillWidth: true
                                    muted: Audio.sink?.audio?.muted ?? false
                                    glyph: soundSlider.muted ? "volume_off"
                                        : ((Audio.sink?.audio?.volume ?? 0) < 0.34 ? "volume_down" : "volume_up")
                                    label: Translation.tr("Sound")
                                    iconClickable: true
                                    iconTip: soundSlider.muted ? Translation.tr("Unmute") : Translation.tr("Mute")
                                    hasMenuButton: true
                                    menuOpen: root.showAudioOutputDialog
                                    menuTip: Translation.tr("Sound output & apps")
                                    value: Audio.sink?.audio?.volume ?? 0
                                    onIconClicked: Audio.toggleMute()
                                    onMenuClicked: root.showAudioOutputDialog = !root.showAudioOutputDialog
                                    onMoved: v => {
                                        if (Audio.sink?.audio)
                                            Audio.sink.audio.volume = v;
                                    }
                                }
                            }
                        }
                    }

                    // Spacer that opens when the Undo bar appears so it never covers sliders
                    Item {
                        Layout.fillWidth: true
                        implicitHeight: _undoBox.isShown ? undoRow.height + Kit.tokens.space.s : 0
                        visible: implicitHeight > 0
                        Behavior on implicitHeight {
                            NumberAnimation { duration: Kit.ms(Kit.motion("arriveSmall").ms) }
                        }
                    }
                }
            }
        }

        // Floating drag ghost following the pointer in edit mode
        Item {
            id: dragOverlay
            anchors.fill: parent
            z: 300
            visible: root.dragging

            Item {
                x: root.dragPoint.x - width / 2
                y: root.dragPoint.y - height / 2
                width: root.secondarySize
                height: root.secondarySize

                SpecularSurface {
                    anchors.fill: parent
                    radius: height / 2
                    fillColor: root.badgeFillOn
                    strokeColor: root.rimFocusOpenColor
                }

                Symbol {
                    anchors.centerIn: parent
                    text: root.dragIcon
                    size: Kit.tokens.icon.nav
                    color: Tacit.inkOnAccent
                }

                Behavior on x {
                    NumberAnimation { duration: Kit.ms(Kit.motion("hover").ms) }
                }
                Behavior on y {
                    NumberAnimation { duration: Kit.ms(Kit.motion("hover").ms) }
                }
            }
        }
    }

    // ------------------------------------------------------------------ undo banner
    Item {
        id: _undoBox
        parent: sidebarRightBackground
        z: 400
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: root.sidebarPadding
        width: Math.min(root.togglesWidth, undoRow.implicitWidth + 20)
        height: undoRow.implicitHeight + 10
        property string text: ""
        property string actionWords: ""
        property bool isShown: false

        function show(line, words) {
            _undoBox.text = line;
            _undoBox.actionWords = words ?? "";
            isShown = true;
            stay.restart();
        }
        function hide() {
            if (!isShown)
                return;
            isShown = false;
            stay.stop();
        }

        Timer {
            id: stay
            interval: Kit.ms(Kit.motion("notice").ms)
            onTriggered: _undoBox.hide()
        }

        opacity: _undoBox.isShown ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity {
            NumberAnimation { duration: Kit.ms(Kit.motion("fadeFast").ms) }
        }

        HoverHandler {
            onHoveredChanged: if (_undoBox.isShown) hovered ? stay.stop() : stay.restart()
        }

        SpecularSurface {
            anchors.fill: parent
            radius: height / 2
            fillColor: root.cardFillHover
            strokeColor: root.rimColor
        }

        RowLayout {
            id: undoRow
            anchors.centerIn: parent
            spacing: Kit.tokens.space.s

            StyledText {
                Layout.maximumWidth: root.togglesWidth - 110
                text: _undoBox.text
                elide: Text.ElideRight
                font.pixelSize: Appearance.font.pixelSize.smaller
                font.weight: Font.Medium
                color: Tacit.inkMain
            }

            RippleButton {
                implicitWidth: undoWords.implicitWidth + 20
                implicitHeight: 26
                buttonRadius: height / 2
                borderWidth: 0
                toggled: true
                colBackgroundToggled: root.badgeFillOn
                colBackgroundToggledHover: root.badgeFillOnHover
                onClicked: {
                    root.doUndo();
                    stay.restart();
                }
                contentItem: StyledText {
                    id: undoWords
                    anchors.centerIn: parent
                    text: Translation.tr(_undoBox.actionWords)
                    font.pixelSize: Appearance.font.pixelSize.tiny
                    font.weight: Font.DemiBold
                    color: Tacit.inkOnAccent
                }
                FocusRing {
                    shown: parent.keyboardFocus
                    corner: height / 2
                }
                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Escape) {
                        _undoBox.hide();
                        event.accepted = true;
                    }
                }
                Accessible.role: Accessible.Button
                Accessible.name: Translation.tr("Undo")
            }
        }
    }

    // ------------------------------------------------------------------ reusable specular glass surface
    component SpecularSurface: Rectangle {
        id: surf
        property color fillColor: root.cardFill
        property color strokeColor: root.rimColor
        property real strokeWidth: 1
        property bool showSpecular: root.glassEnabled

        color: surf.fillColor
        border.width: surf.strokeWidth
        border.color: surf.strokeColor

        Behavior on color {
            ColorAnimation { duration: 150; easing.type: Easing.OutCubic }
        }
        Behavior on border.color {
            ColorAnimation { duration: 150; easing.type: Easing.OutCubic }
        }

        // Curved top specular lens highlight matching IslandHeader's GlassHoverPill
        Rectangle {
            visible: surf.showSpecular && surf.width > 20 && surf.height > 14
            anchors.top: parent.top
            anchors.topMargin: 1
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: Math.min(parent.radius * 0.65, parent.width * 0.25)
            anchors.rightMargin: Math.min(parent.radius * 0.65, parent.width * 0.25)
            height: 1
            radius: 0.5
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: "transparent" }
                GradientStop { position: 0.5; color: root.specularTopColor }
                GradientStop { position: 1.0; color: "transparent" }
            }
        }

        // Soft bottom inner reflection lip
        Rectangle {
            visible: surf.showSpecular && surf.width > 24 && surf.height > 20
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 1
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: Math.min(parent.radius * 0.75, parent.width * 0.3)
            anchors.rightMargin: Math.min(parent.radius * 0.75, parent.width * 0.3)
            height: 1
            radius: 0.5
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: "transparent" }
                GradientStop { position: 0.5; color: root.specularBottomColor }
                GradientStop { position: 1.0; color: "transparent" }
            }
        }
    }

    // ------------------------------------------------------------------ header utility button
    component HeaderIconButton: Item {
        id: hBtn
        property string glyph: ""
        property string label: ""
        property string tip: ""
        property bool destructive: false
        signal activated

        width: 34
        height: 34
        activeFocusOnTab: true
        readonly property bool keyboardFocus: hBtn.activeFocus
            && (hBtn.focusReason === Qt.TabFocusReason
                || hBtn.focusReason === Qt.BacktabFocusReason
                || hBtn.focusReason === Qt.ShortcutFocusReason)

        scale: hArea.pressed ? 0.90 : (hArea.containsMouse ? 1.05 : 1.0)
        Behavior on scale { Anim { type: Anim.FastSpatial } }

        SpecularSurface {
            anchors.fill: parent
            radius: height / 2
            fillColor: hBtn.destructive && hArea.containsMouse
                ? root.riskHoverFill
                : (hArea.containsMouse ? root.cardFillHover : root.cardFill)
            strokeColor: hBtn.destructive && hArea.containsMouse
                ? root.riskHoverBorder
                : root.rimColor
        }

        Symbol {
            anchors.centerIn: parent
            text: hBtn.glyph
            size: 18
            color: hBtn.destructive ? Tacit.kit.risk : (hArea.containsMouse ? Tacit.inkMain : Tacit.inkSec)
        }

        FocusRing {
            shown: hBtn.keyboardFocus
            corner: height / 2
        }

        MouseArea {
            id: hArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: hBtn.activated()
        }

        StyledToolTip {
            extraVisibleCondition: hBtn.tip.length > 0 && hArea.containsMouse
            text: hBtn.tip
        }

        Keys.onPressed: event => {
            Kit.focusVisible = true;
            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                hBtn.activated();
                event.accepted = true;
            }
        }

        Accessible.role: Accessible.Button
        Accessible.name: hBtn.label
    }

    // ------------------------------------------------------------------ hairline divider
    component Hairline: Rectangle {
        Layout.fillWidth: true
        implicitHeight: 1
        color: Tacit.hairline
    }

    // ------------------------------------------------------------------ slider row inside unified glass card
    component LineSlider: ColumnLayout {
        id: line
        property string glyph: "tune"
        property string label: ""
        property bool muted: false
        property bool iconClickable: false
        property string iconTip: ""
        property bool hasMenuButton: false
        property bool menuOpen: false
        property string menuTip: ""
        property alias value: fallbackSlider.value
        signal moved(real value)
        signal iconClicked
        signal menuClicked

        readonly property real clamped: Math.max(0, Math.min(1, line.value))
        spacing: 6

        // Micro header row: label left, live % (+ optional sound output button) right
        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            StyledText {
                text: line.label
                font.family: Appearance.font.family.main
                font.pixelSize: Appearance.font.pixelSize.tiny
                font.weight: Font.DemiBold
                color: Tacit.inkSec
            }

            Item {
                Layout.fillWidth: true
            }

            StyledText {
                text: line.muted ? Translation.tr("Muted") : `${Math.round(line.clamped * 100)}%`
                font.family: Appearance.font.family.numbers
                font.pixelSize: Appearance.font.pixelSize.tiny
                font.weight: Font.Medium
                color: line.muted ? Tacit.inkFaint : Tacit.inkMeta
            }

            Item {
                id: menuBtn
                visible: line.hasMenuButton
                Layout.preferredWidth: 24
                Layout.preferredHeight: 20
                implicitWidth: 24
                implicitHeight: 20
                scale: menuArea.pressed ? 0.90 : 1.0
                Behavior on scale { Anim { type: Anim.FastSpatial } }

                Rectangle {
                    anchors.fill: parent
                    radius: height / 2
                    color: line.menuOpen
                        ? root.cardFillActive
                        : (menuArea.containsMouse ? root.cardFillHover : "transparent")
                    border.width: (line.menuOpen || menuArea.containsMouse) ? 1 : 0
                    border.color: line.menuOpen ? root.rimActiveColor : root.rimColor
                }

                Symbol {
                    anchors.centerIn: parent
                    text: "chevron_right"
                    size: 16
                    color: line.menuOpen ? root.accentColor : Tacit.inkMeta
                    rotation: line.menuOpen ? 90 : 0
                    Behavior on rotation { Anim { type: Anim.FastSpatial } }
                }

                MouseArea {
                    id: menuArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: line.menuClicked()
                }

                StyledToolTip {
                    extraVisibleCondition: line.menuTip.length > 0 && menuArea.containsMouse
                    text: line.menuTip
                }
            }
        }

        // Control row: clickable circular icon pill + slider track
        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            Item {
                id: sliderIconBtn
                Layout.preferredWidth: 30
                Layout.preferredHeight: 30
                implicitWidth: 30
                implicitHeight: 30
                scale: (line.iconClickable && sliderIconArea.pressed) ? 0.88 : ((line.iconClickable && sliderIconArea.containsMouse) ? 1.06 : 1.0)
                Behavior on scale { Anim { type: Anim.FastSpatial } }

                Rectangle {
                    anchors.fill: parent
                    radius: height / 2
                    color: line.muted
                        ? root.badgeFillOff
                        : (line.iconClickable && sliderIconArea.containsMouse ? root.badgeFillOffHover : root.badgeFillOff)
                    border.width: root.glassEnabled ? 1 : 0
                    border.color: root.rimColor
                }

                Symbol {
                    anchors.centerIn: parent
                    text: line.glyph
                    size: 17
                    color: line.muted ? Tacit.inkFaint : Tacit.inkMain
                }

                MouseArea {
                    id: sliderIconArea
                    anchors.fill: parent
                    enabled: line.iconClickable
                    hoverEnabled: line.iconClickable
                    cursorShape: line.iconClickable ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: line.iconClicked()
                }

                StyledToolTip {
                    extraVisibleCondition: line.iconClickable && line.iconTip.length > 0 && sliderIconArea.containsMouse
                    text: line.iconTip
                }
            }

            // Non-glass fallback uses Tacit Kit's standard Slider
            Slider {
                id: fallbackSlider
                visible: !root.glassEnabled
                Layout.fillWidth: true
                label: line.label
                word: `${Math.round(value * 100)}%`
                onMoved: v => line.moved(v)
            }

            // Liquid Glass capsule track with refractive lens thumb
            Item {
                id: glassCapsule
                visible: root.glassEnabled
                Layout.fillWidth: true
                implicitHeight: 30
                activeFocusOnTab: true
                readonly property bool keyboardFocus: glassCapsule.activeFocus
                    && (glassCapsule.focusReason === Qt.TabFocusReason
                        || glassCapsule.focusReason === Qt.BacktabFocusReason
                        || glassCapsule.focusReason === Qt.ShortcutFocusReason)
                readonly property real thumbW: glassDragArea.pressed ? 38 : 26
                readonly property real thumbH: glassDragArea.pressed ? 24 : 18
                readonly property real thumbTravel: Math.max(1, width - thumbW)
                readonly property real thumbX: line.clamped * thumbTravel
                readonly property real fillWidth: Math.max(12, thumbX + thumbW * 0.5)

                Accessible.role: Accessible.Slider
                Accessible.name: line.label

                Keys.onPressed: event => {
                    Kit.focusVisible = true;
                    if (event.key === Qt.Key_Left || event.key === Qt.Key_Down) {
                        line.moved(Math.max(0, line.clamped - 0.05));
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Right || event.key === Qt.Key_Up) {
                        line.moved(Math.min(1, line.clamped + 0.05));
                        event.accepted = true;
                    }
                }

                Item {
                    id: glassTrackSource
                    anchors.fill: parent

                    Rectangle {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        height: 12
                        radius: height / 2
                        color: Appearance.liquidGlass.sliderTrack
                        border.width: 1
                        border.color: glassDragArea.containsMouse ? Appearance.liquidGlass.rimPrimary : Appearance.liquidGlass.pillBorder

                        Rectangle {
                            id: glassFill
                            x: 0
                            y: 0
                            height: parent.height
                            width: Math.min(parent.width, glassCapsule.fillWidth)
                            radius: height / 2
                            color: line.muted ? Tacit.inkFaint : root.accentColor

                            Behavior on width {
                                enabled: !glassDragArea.pressed
                                SmoothedAnimation {
                                    velocity: Appearance.animation.elementMoveFast.velocity
                                }
                            }
                            Behavior on color {
                                ColorAnimation { duration: 150; easing.type: Easing.OutCubic }
                            }
                        }
                    }
                }

                Item {
                    id: glassThumb
                    x: glassCapsule.thumbX
                    y: (glassCapsule.height - height) / 2
                    width: glassCapsule.thumbW
                    height: glassCapsule.thumbH

                    Behavior on width { Anim { type: Anim.FastSpatial } }
                    Behavior on height { Anim { type: Anim.FastSpatial } }

                    LiquidGlassLens {
                        anchors.fill: parent
                        visible: glassDragArea.pressed
                        darkMode: root.glassDark
                        surfaceColor: Appearance.liquidGlass.surfaceColor
                        sourceItem: glassTrackSource
                        live: true
                        optics: Appearance.liquidGlass.sliderOptics
                        shadowSoft: Appearance.liquidGlass.sliderOptics.shadowSoft ?? 10.0
                        shadowOffset: Appearance.liquidGlass.sliderOptics.shadowOffset ?? 4.0
                        radius: height / 2
                        tintColor: ColorUtils.transparentize(root.thumbColor, 0.86)
                        rimColor: Appearance.liquidGlass.rimPrimary
                        shadowEnabled: true
                        useExplicitOffset: true
                        sourceOffsetX: glassThumb.x
                        sourceOffsetY: glassThumb.y
                    }

                    Rectangle {
                        anchors.fill: parent
                        radius: height / 2
                        opacity: glassDragArea.pressed ? 0.14 : 1.0
                        color: root.thumbColor
                        border.width: 1
                        border.color: Appearance.liquidGlass.rimPrimary
                        Behavior on opacity { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                    }
                }

                FocusRing {
                    shown: glassCapsule.keyboardFocus
                    corner: 12
                }

                MouseArea {
                    id: glassDragArea
                    anchors.fill: parent
                    hoverEnabled: true
                    preventStealing: true
                    cursorShape: pressed ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                    function pushX(mx) {
                        const span = Math.max(1, width - glassCapsule.thumbW);
                        const v = Math.max(0, Math.min(1, (mx - glassCapsule.thumbW * 0.5) / span));
                        line.moved(v);
                    }
                    onPressed: mouse => pushX(mouse.x)
                    onPositionChanged: mouse => {
                        if (pressed)
                            pushX(mouse.x);
                    }
                    onWheel: wheel => {
                        const step = wheel.angleDelta.y > 0 ? 0.05 : -0.05;
                        line.moved(Math.max(0, Math.min(1, line.clamped + step)));
                        wheel.accepted = true;
                    }
                }
            }
        }
    }

    // ------------------------------------------------------------------ primary 2×2 connectivity card
    // Circular icon badge toggles power directly on left-click; card body / chevron
    // expands the inline submenu. Right-click anywhere still toggles power.
    component PrimaryPill: Item {
        id: primary
        property string pillId: ""
        property bool editMode: false
        signal demoted(string id)
        property var model

        readonly property var entry: pillId.length > 0 ? root.catalogEntry(pillId) : null
        readonly property string dialog: entry?.[2] ?? ""
        readonly property bool hasSubmenu: primary.dialog.length > 0
        readonly property bool submenuOpen: primary.hasSubmenu && Boolean(root[primary.dialog])
        readonly property bool toggled: primary.model?.toggled ?? false
        readonly property bool available: (primary.model?.available ?? false)
        readonly property bool busy: (primary.model?.busy ?? false)
        readonly property bool interactiveCard: primary.editMode || primary.available || primary.hasSubmenu
        readonly property string statusLine: (primary.model?.hasStatusText && (primary.model?.statusText ?? "").length > 0)
            ? primary.model.statusText
            : ""
        readonly property bool keyboardFocus: primary.activeFocus
            && (primary.focusReason === Qt.TabFocusReason
                || primary.focusReason === Qt.BacktabFocusReason
                || primary.focusReason === Qt.ShortcutFocusReason)

        width: root.primaryTileWidth
        height: root.primaryHeight
        activeFocusOnTab: true
        opacity: root.dragging && root.dragTarget === primary.pillId ? 0.3 : 1

        Component.onCompleted: {
            if (primary.entry)
                primary.model = primary.entry[1].createObject(primary);
            if (root.pendingFocus === primary.pillId) {
                root.pendingFocus = "";
                primary.forceActiveFocus();
            }
        }

        function rootBeginDrag(mouse) {
            const p = primary.mapToItem(root, mouse.x, mouse.y);
            root.beginDrag(primary.model?.icon ?? "", primary.model?.name ?? primary.pillId, p);
            root.dragTarget = primary.pillId;
        }
        function rootMoveDrag(mouse) {
            if (!root.dragging)
                return;
            root.moveDrag(primary.mapToItem(root, mouse.x, mouse.y));
        }
        function rootEndDrag(mouse) {
            if (!root.dragging)
                return;
            root.endDrag(primary.mapToItem(root, mouse.x, mouse.y));
        }
        function arrowMove(dir) {
            root.keyboardMove(primary.pillId, primary.model?.name ?? primary.pillId, "primary", dir);
        }

        scale: cardArea.pressed ? 0.96 : 1.0
        Behavior on scale { Anim { type: Anim.FastSpatial } }

        SpecularSurface {
            anchors.fill: parent
            radius: root.glassEnabled ? 20 : Kit.tokens.radius.slab
            fillColor: primary.toggled
                ? (cardArea.containsMouse ? root.cardFillActiveHover : root.cardFillActive)
                : (cardArea.containsMouse ? root.cardFillHover : root.cardFill)
            strokeColor: primary.submenuOpen
                ? root.rimFocusOpenColor
                : (primary.toggled
                    ? root.rimActiveColor
                    : (primary.editMode ? ColorUtils.applyAlpha(root.accentColor, 0.34) : root.rimColor))
            strokeWidth: primary.submenuOpen ? 1.5 : 1
        }

        // Badge visual (left 40×40 circular power disc)
        Item {
            id: badgeVisual
            x: 12
            anchors.verticalCenter: parent.verticalCenter
            width: 40
            height: 40
            scale: badgeArea.pressed ? 0.89 : (badgeArea.containsMouse ? 1.06 : 1.0)
            Behavior on scale { Anim { type: Anim.FastSpatial } }

            Rectangle {
                anchors.fill: parent
                radius: height / 2
                color: primary.toggled
                    ? (badgeArea.containsMouse ? root.badgeFillOnHover : root.badgeFillOn)
                    : (badgeArea.containsMouse ? root.badgeFillOffHover : root.badgeFillOff)
                border.width: root.glassEnabled ? 1 : 0
                border.color: primary.toggled ? Appearance.liquidGlass.pillBorderActive : root.rimColor

                Behavior on color {
                    ColorAnimation { duration: 150; easing.type: Easing.OutCubic }
                }
            }

            Symbol {
                anchors.centerIn: parent
                text: primary.model?.icon ?? "apps"
                filled: primary.toggled
                size: 20
                color: !primary.interactiveCard
                    ? Tacit.inkFaint
                    : (primary.toggled
                        ? (primary.busy ? ColorUtils.mix(Tacit.inkOnAccent, root.badgeFillOn, 0.65) : Tacit.inkOnAccent)
                        : (primary.busy ? Tacit.inkMeta : Tacit.inkSec))
            }
        }

        // Label + status subtitle
        Column {
            anchors.left: badgeVisual.right
            anchors.leftMargin: 10
            anchors.right: trailingGlyph.left
            anchors.rightMargin: 4
            anchors.verticalCenter: parent.verticalCenter
            spacing: 1

            StyledText {
                width: parent.width
                text: primary.model?.name ?? ""
                elide: Text.ElideRight
                font.family: Appearance.font.family.main
                font.pixelSize: Appearance.font.pixelSize.smallie
                font.weight: Font.DemiBold
                color: primary.interactiveCard ? Tacit.inkMain : Tacit.inkFaint
            }
            StyledText {
                visible: primary.statusLine.length > 0
                width: parent.width
                text: primary.statusLine
                elide: Text.ElideRight
                font.family: Appearance.font.family.main
                font.pixelSize: Appearance.font.pixelSize.tiny
                font.weight: Font.Medium
                color: !primary.interactiveCard ? Tacit.inkFaint : (primary.toggled ? Tacit.inkSec : Tacit.inkMeta)
            }
        }

        // Disclosure chevron (or drag handle in edit mode)
        Symbol {
            id: trailingGlyph
            anchors.right: parent.right
            anchors.rightMargin: 9
            anchors.verticalCenter: parent.verticalCenter
            width: visible ? 18 : 0
            visible: primary.hasSubmenu || primary.editMode
            text: primary.editMode ? "drag_indicator" : "chevron_right"
            size: 18
            color: primary.submenuOpen ? root.accentColor : Tacit.inkMeta
            rotation: (!primary.editMode && primary.submenuOpen) ? 90 : 0
            Behavior on rotation { Anim { type: Anim.FastSpatial } }
        }

        FocusRing {
            shown: primary.keyboardFocus
            corner: root.glassEnabled ? 20 : Kit.tokens.radius.slab
        }

        // Card body hit area (opens submenu when available, else runs mainAction)
        MouseArea {
            id: cardArea
            anchors.fill: parent
            z: 1
            enabled: !primary.editMode && primary.interactiveCard
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: mouse => {
                if (mouse.button === Qt.RightButton) {
                    if (primary.hasSubmenu) {
                        if (primary.available && primary.model)
                            primary.model.mainAction();
                    } else if (primary.model?.altAction) {
                        primary.model.altAction();
                    }
                    return;
                }
                if (primary.hasSubmenu)
                    root[primary.dialog] = !root[primary.dialog];
                else if (primary.model)
                    primary.model.mainAction();
            }
        }

        // Direct power-toggle hit area over the circular badge for submenu tiles
        MouseArea {
            id: badgeArea
            x: badgeVisual.x
            y: badgeVisual.y
            width: badgeVisual.width
            height: badgeVisual.height
            z: 2
            enabled: !primary.editMode && primary.hasSubmenu && primary.available
            hoverEnabled: enabled
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: mouse => {
                if (mouse.button === Qt.RightButton) {
                    root[primary.dialog] = !root[primary.dialog];
                    return;
                }
                if (primary.model)
                    primary.model.mainAction();
            }
        }

        // Edit-mode drag layer
        MouseArea {
            anchors.fill: parent
            z: 10
            enabled: primary.editMode
            preventStealing: true
            cursorShape: Qt.ClosedHandCursor
            onPressed: mouse => {
                primary.rootBeginDrag(mouse);
                mouse.accepted = true;
            }
            onCanceled: root.cancelDrag()
            onPositionChanged: mouse => primary.rootMoveDrag(mouse)
            onReleased: mouse => primary.rootEndDrag(mouse)
        }

        StyledToolTip {
            extraVisibleCondition: !root.dragging && (badgeArea.containsMouse || cardArea.containsMouse)
            text: primary.editMode
                ? Translation.tr("Drag to its place")
                : (badgeArea.containsMouse && primary.hasSubmenu
                    ? (primary.toggled ? Translation.tr("Turn off %1").arg(primary.model?.name ?? "") : Translation.tr("Turn on %1").arg(primary.model?.name ?? ""))
                    : ((primary.model?.name ?? "") + (primary.hasSubmenu ? Translation.tr("\nClick card for options · Click icon to toggle") : "")))
        }

        Keys.onPressed: event => {
            Kit.focusVisible = true;
            switch (event.key) {
            case Qt.Key_Left: primary.arrowMove("left"); event.accepted = true; break;
            case Qt.Key_Right: primary.arrowMove("right"); event.accepted = true; break;
            case Qt.Key_Up: primary.arrowMove("up"); event.accepted = true; break;
            case Qt.Key_Down: primary.arrowMove("down"); event.accepted = true; break;
            case Qt.Key_Return:
            case Qt.Key_Enter:
            case Qt.Key_Space:
                if (!primary.editMode) {
                    if (primary.hasSubmenu)
                        root[primary.dialog] = !root[primary.dialog];
                    else if (primary.model)
                        primary.model.mainAction();
                }
                event.accepted = true;
                break;
            }
        }

        Accessible.role: Accessible.Button
        Accessible.name: primary.model?.name ?? primary.pillId
        Accessible.checkable: true
        Accessible.checked: primary.toggled
    }

    // ------------------------------------------------------------------ secondary circular glass toggle
    component TogglePill: Item {
        id: pill
        property string pillId: ""
        property bool editMode: false
        property bool inDrawer: false
        signal demoted(string id)
        property var model

        readonly property var entry: pillId.length > 0 ? root.catalogEntry(pillId) : null
        readonly property string dialog: entry?.[2] ?? ""
        readonly property bool hasSubmenu: pill.dialog.length > 0
        readonly property bool submenuOpen: pill.hasSubmenu && Boolean(root[pill.dialog])
        readonly property string name: model?.name ?? pillId
        readonly property bool toggled: pill.model?.toggled ?? false
        readonly property bool available: (pill.model?.available ?? false)
        readonly property bool interactivePill: pill.editMode || pill.hasSubmenu || pill.inDrawer || pill.available || Boolean(pill.model?.altAction)
        readonly property string statusLine: (pill.model?.hasStatusText && (pill.model?.statusText ?? "").length > 0)
            ? pill.model.statusText
            : ""
        readonly property bool keyboardFocus: pill.activeFocus
            && (pill.focusReason === Qt.TabFocusReason
                || pill.focusReason === Qt.BacktabFocusReason
                || pill.focusReason === Qt.ShortcutFocusReason)

        width: root.secondarySize
        height: root.secondarySize
        activeFocusOnTab: true
        opacity: root.dragging && root.dragTarget === pill.pillId ? 0.3 : 1

        Component.onCompleted: {
            if (pill.entry)
                pill.model = pill.entry[1].createObject(pill);
            if (root.pendingFocus === pill.pillId) {
                root.pendingFocus = "";
                pill.forceActiveFocus();
            }
        }

        function rootBeginDrag(mouse) {
            const p = pill.mapToItem(root, mouse.x, mouse.y);
            root.beginDrag(pill.model?.icon ?? "", pill.name, p);
            root.dragTarget = pill.pillId;
        }
        function rootMoveDrag(mouse) {
            if (!root.dragging)
                return;
            root.moveDrag(pill.mapToItem(root, mouse.x, mouse.y));
        }
        function rootEndDrag(mouse) {
            if (!root.dragging)
                return;
            root.endDrag(pill.mapToItem(root, mouse.x, mouse.y));
        }
        function arrowMove(dir) {
            root.keyboardMove(pill.pillId, pill.name, pill.inDrawer ? "drawer" : "secondary", dir);
        }

        transform: Scale {
            origin.x: pill.width / 2
            origin.y: pill.height / 2
            xScale: pillArea.pressed ? 1.05 : (pillArea.containsMouse ? 1.04 : 1.0)
            yScale: pillArea.pressed ? 0.92 : (pillArea.containsMouse ? 1.04 : 1.0)
            Behavior on xScale { Anim { type: Anim.FastSpatial } }
            Behavior on yScale { Anim { type: Anim.FastSpatial } }
        }

        SpecularSurface {
            anchors.fill: parent
            radius: height / 2
            fillColor: pill.toggled
                ? (pillArea.containsMouse ? root.badgeFillOnHover : root.badgeFillOn)
                : (pillArea.containsMouse ? root.cardFillHover : root.cardFill)
            strokeColor: pill.submenuOpen
                ? root.rimFocusOpenColor
                : (pill.toggled
                    ? Appearance.liquidGlass.pillBorderActive
                    : (pill.editMode ? ColorUtils.applyAlpha(root.accentColor, 0.34) : root.rimColor))
            strokeWidth: pill.submenuOpen ? 1.5 : 1
        }

        Symbol {
            anchors.centerIn: parent
            text: pill.model?.icon ?? "apps"
            filled: pill.toggled
            size: 21
            color: !pill.interactivePill
                ? Tacit.inkFaint
                : (pill.toggled
                    ? ((pill.model?.busy ?? false) ? ColorUtils.mix(Tacit.inkOnAccent, root.badgeFillOn, 0.65) : Tacit.inkOnAccent)
                    : ((pill.model?.busy ?? false) ? Tacit.inkMeta : Tacit.inkSec))
        }

        FocusRing {
            shown: pill.keyboardFocus
            corner: height / 2
        }

        MouseArea {
            id: pillArea
            anchors.fill: parent
            enabled: !pill.editMode && pill.interactivePill
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: mouse => {
                if (mouse.button === Qt.RightButton) {
                    if (pill.hasSubmenu) {
                        if (pill.available && pill.model)
                            pill.model.mainAction();
                    } else if (pill.model?.altAction) {
                        pill.model.altAction();
                    }
                    return;
                }
                if (pill.hasSubmenu)
                    root[pill.dialog] = !root[pill.dialog];
                else if (pill.model)
                    pill.model.mainAction();
            }
        }

        MouseArea {
            anchors.fill: parent
            z: 10
            enabled: pill.editMode
            preventStealing: true
            cursorShape: Qt.ClosedHandCursor
            onPressed: mouse => {
                pill.rootBeginDrag(mouse);
                mouse.accepted = true;
            }
            onCanceled: root.cancelDrag()
            onPositionChanged: mouse => pill.rootMoveDrag(mouse)
            onReleased: mouse => pill.rootEndDrag(mouse)
        }

        StyledToolTip {
            extraVisibleCondition: !root.dragging && pillArea.containsMouse
            text: pill.editMode
                ? Translation.tr("Drag to its place")
                : (pill.statusLine.length > 0 ? `${pill.name} · ${pill.statusLine}` : pill.name)
        }

        Keys.onPressed: event => {
            Kit.focusVisible = true;
            switch (event.key) {
            case Qt.Key_Left: pill.arrowMove("left"); event.accepted = true; break;
            case Qt.Key_Right: pill.arrowMove("right"); event.accepted = true; break;
            case Qt.Key_Up: pill.arrowMove("up"); event.accepted = true; break;
            case Qt.Key_Down: pill.arrowMove("down"); event.accepted = true; break;
            case Qt.Key_Return:
            case Qt.Key_Enter:
            case Qt.Key_Space:
                if (!pill.editMode) {
                    if (pill.hasSubmenu)
                        root[pill.dialog] = !root[pill.dialog];
                    else if (pill.model)
                        pill.model.mainAction();
                }
                event.accepted = true;
                break;
            }
        }

        Accessible.role: Accessible.Button
        Accessible.name: pill.name + (pill.inDrawer ? Translation.tr(", in More") : "")
        Accessible.checkable: true
        Accessible.checked: pill.toggled
    }

    // ------------------------------------------------------------------ drawer compact labeled tile
    component DrawerPill: Item {
        id: dp
        property string pillId: ""
        property bool editMode: false
        property var model

        readonly property var entry: pillId.length > 0 ? root.catalogEntry(pillId) : null
        readonly property string dialog: entry?.[2] ?? ""
        readonly property bool hasSubmenu: dp.dialog.length > 0
        readonly property bool submenuOpen: dp.hasSubmenu && Boolean(root[dp.dialog])
        readonly property string name: model?.name ?? pillId
        readonly property bool toggled: dp.model?.toggled ?? false
        readonly property bool available: (dp.model?.available ?? false)
        readonly property bool interactiveTile: dp.editMode || dp.hasSubmenu || dp.available || Boolean(dp.model?.altAction)
        readonly property string statusLine: (dp.model?.hasStatusText && (dp.model?.statusText ?? "").length > 0)
            ? dp.model.statusText
            : ""
        readonly property bool keyboardFocus: dp.activeFocus
            && (dp.focusReason === Qt.TabFocusReason
                || dp.focusReason === Qt.BacktabFocusReason
                || dp.focusReason === Qt.ShortcutFocusReason)

        width: root.drawerTileWidth
        height: root.drawerTileHeight
        activeFocusOnTab: true
        opacity: root.dragging && root.dragTarget === dp.pillId ? 0.3 : 1

        Component.onCompleted: {
            if (dp.entry)
                dp.model = dp.entry[1].createObject(dp);
            if (root.pendingFocus === dp.pillId) {
                root.pendingFocus = "";
                dp.forceActiveFocus();
            }
        }

        function rootBeginDrag(mouse) {
            const p = dp.mapToItem(root, mouse.x, mouse.y);
            root.beginDrag(dp.model?.icon ?? "", dp.name, p);
            root.dragTarget = dp.pillId;
        }
        function rootMoveDrag(mouse) {
            if (!root.dragging)
                return;
            root.moveDrag(dp.mapToItem(root, mouse.x, mouse.y));
        }
        function rootEndDrag(mouse) {
            if (!root.dragging)
                return;
            root.endDrag(dp.mapToItem(root, mouse.x, mouse.y));
        }

        scale: dpArea.pressed ? 0.96 : 1.0
        Behavior on scale { Anim { type: Anim.FastSpatial } }

        SpecularSurface {
            anchors.fill: parent
            radius: root.glassEnabled ? 16 : Kit.tokens.radius.slab
            fillColor: dp.toggled
                ? (dpArea.containsMouse ? root.cardFillActiveHover : root.cardFillActive)
                : (dpArea.containsMouse ? root.cardFillHover : root.cardFill)
            strokeColor: dp.submenuOpen
                ? root.rimFocusOpenColor
                : (dp.toggled
                    ? root.rimActiveColor
                    : (dp.editMode ? ColorUtils.applyAlpha(root.accentColor, 0.34) : root.rimColor))
        }

        Item {
            id: dpBadge
            x: 8
            anchors.verticalCenter: parent.verticalCenter
            width: 32
            height: 32
            scale: dpBadgeArea.pressed ? 0.89 : (dpBadgeArea.containsMouse ? 1.06 : 1.0)
            Behavior on scale { Anim { type: Anim.FastSpatial } }

            Rectangle {
                anchors.fill: parent
                radius: height / 2
                color: dp.toggled
                    ? (dpBadgeArea.containsMouse ? root.badgeFillOnHover : root.badgeFillOn)
                    : (dpBadgeArea.containsMouse ? root.badgeFillOffHover : root.badgeFillOff)
                border.width: root.glassEnabled ? 1 : 0
                border.color: dp.toggled ? Appearance.liquidGlass.pillBorderActive : root.rimColor
            }

            Symbol {
                anchors.centerIn: parent
                text: dp.model?.icon ?? "apps"
                filled: dp.toggled
                size: 17
                color: !dp.interactiveTile ? Tacit.inkFaint : (dp.toggled ? Tacit.inkOnAccent : Tacit.inkSec)
            }
        }

        Column {
            anchors.left: dpBadge.right
            anchors.leftMargin: 8
            anchors.right: dpTrailing.left
            anchors.rightMargin: 4
            anchors.verticalCenter: parent.verticalCenter
            spacing: 0

            StyledText {
                width: parent.width
                text: dp.name
                elide: Text.ElideRight
                font.family: Appearance.font.family.main
                font.pixelSize: Appearance.font.pixelSize.smaller
                font.weight: Font.DemiBold
                color: dp.interactiveTile ? Tacit.inkMain : Tacit.inkFaint
            }
            StyledText {
                visible: dp.statusLine.length > 0
                width: parent.width
                text: dp.statusLine
                elide: Text.ElideRight
                font.family: Appearance.font.family.main
                font.pixelSize: Appearance.font.pixelSize.tiny
                font.weight: Font.Medium
                color: !dp.interactiveTile ? Tacit.inkFaint : (dp.toggled ? Tacit.inkSec : Tacit.inkMeta)
            }
        }

        Symbol {
            id: dpTrailing
            anchors.right: parent.right
            anchors.rightMargin: 7
            anchors.verticalCenter: parent.verticalCenter
            width: visible ? 16 : 0
            visible: dp.hasSubmenu || dp.editMode
            text: dp.editMode ? "drag_indicator" : "chevron_right"
            size: 16
            color: dp.submenuOpen ? root.accentColor : Tacit.inkMeta
            rotation: (!dp.editMode && dp.submenuOpen) ? 90 : 0
            Behavior on rotation { Anim { type: Anim.FastSpatial } }
        }

        FocusRing {
            shown: dp.keyboardFocus
            corner: root.glassEnabled ? 16 : Kit.tokens.radius.slab
        }

        MouseArea {
            id: dpArea
            anchors.fill: parent
            z: 1
            enabled: !dp.editMode && dp.interactiveTile
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: mouse => {
                if (mouse.button === Qt.RightButton) {
                    if (dp.hasSubmenu) {
                        if (dp.available && dp.model)
                            dp.model.mainAction();
                    } else if (dp.model?.altAction) {
                        dp.model.altAction();
                    }
                    return;
                }
                if (dp.hasSubmenu)
                    root[dp.dialog] = !root[dp.dialog];
                else if (dp.model)
                    dp.model.mainAction();
            }
        }

        MouseArea {
            id: dpBadgeArea
            x: dpBadge.x
            y: dpBadge.y
            width: dpBadge.width
            height: dpBadge.height
            z: 2
            enabled: !dp.editMode && dp.hasSubmenu && dp.available
            hoverEnabled: enabled
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: mouse => {
                if (mouse.button === Qt.RightButton) {
                    root[dp.dialog] = !root[dp.dialog];
                    return;
                }
                if (dp.model)
                    dp.model.mainAction();
            }
        }

        MouseArea {
            anchors.fill: parent
            z: 10
            enabled: dp.editMode
            preventStealing: true
            cursorShape: Qt.ClosedHandCursor
            onPressed: mouse => {
                dp.rootBeginDrag(mouse);
                mouse.accepted = true;
            }
            onCanceled: root.cancelDrag()
            onPositionChanged: mouse => dp.rootMoveDrag(mouse)
            onReleased: mouse => dp.rootEndDrag(mouse)
        }

        StyledToolTip {
            extraVisibleCondition: !root.dragging && (dpBadgeArea.containsMouse || dpArea.containsMouse)
            text: dp.editMode
                ? Translation.tr("Drag to its place")
                : ((dp.model?.tooltipText ?? "").length > 0 ? dp.model.tooltipText : dp.name)
        }

        Keys.onPressed: event => {
            Kit.focusVisible = true;
            if (event.key === Qt.Key_Up) {
                root.keyboardMove(dp.pillId, dp.name, "drawer", "up");
                event.accepted = true;
            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                if (!dp.editMode) {
                    if (dp.hasSubmenu)
                        root[dp.dialog] = !root[dp.dialog];
                    else if (dp.model)
                        dp.model.mainAction();
                }
                event.accepted = true;
            }
        }

        Accessible.role: Accessible.Button
        Accessible.name: dp.name + Translation.tr(", in More")
        Accessible.checkable: true
        Accessible.checked: dp.toggled
    }

    // ------------------------------------------------------------------ toggle model components
    Component {
        id: networkComp
        NetworkToggle {}
    }
    Component {
        id: vpnComp
        VpnToggle {}
    }
    Component {
        id: bluetoothComp
        BluetoothToggle {}
    }
    Component {
        id: notificationComp
        NotificationToggle {}
    }
    Component {
        id: nightLightComp
        NightLightToggle {}
    }
    Component {
        id: micComp
        MicToggle {}
    }
    Component {
        id: idleComp
        IdleInhibitorToggle {}
    }
    Component {
        id: audioComp
        AudioToggle {}
    }
    Component {
        id: screenRecordComp
        ScreenRecordToggle {}
    }
    Component {
        id: screenSnipComp
        ScreenSnipToggle {}
    }
    Component {
        id: colorPickerComp
        ColorPickerToggle {}
    }
    Component {
        id: darkModeComp
        DarkModeToggle {}
    }
    Component {
        id: liquidGlassToneComp
        LiquidGlassToneToggle {}
    }
    Component {
        id: powerProfilesComp
        PowerProfilesToggle {}
    }
    Component {
        id: oskComp
        OnScreenKeyboardToggle {}
    }
    Component {
        id: wallpaperComp
        WallpaperToggle {}
    }

    Component.onCompleted: {
        root.loadArrangement();
    }
}
