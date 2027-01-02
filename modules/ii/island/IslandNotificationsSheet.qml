pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs
import qs.services
import UniversalOS.Libs.Services
import UniversalOS.Libs
import UniversalOS.Libs.Widgets
import qs.modules.common.widgets

/**
 * Inner content for the "notifications" morphed panel (top-right bell button hover/click):
 * displays the notification centre header (count, silent toggle, clear all) and the full
 * scrollable NotificationListView inside the top bar's unified Liquid Glass surface.
 */
Item {
    id: root

    property real maxHeight: 600
    readonly property int pad: 12
    readonly property real headerHeight: 36
    readonly property real maxListHeight: Math.max(80, root.maxHeight - root.headerHeight - root.pad * 2)

    implicitWidth: Appearance.sizes.notificationPopupWidth
    implicitHeight: Math.min(
        root.maxHeight,
        root.headerHeight + root.pad * 2 + (Notifications.list.length > 0
            ? Math.min(Math.max(56, centerList.contentHeight), root.maxListHeight)
            : 40)
    )

    component HeaderAction: RippleButton {
        id: action
        property string glyph: ""
        property string tip: ""
        property bool active: false
        implicitWidth: 30
        implicitHeight: 30
        buttonRadius: 15
        border: Appearance.liquidGlass.enabled
        borderWidth: Appearance.liquidGlass.enabled ? 1 : 0
        colBorder: action.active ? Appearance.liquidGlass.pillBorderActive : Appearance.liquidGlass.pillBorder
        colBackground: Appearance.liquidGlass.enabled ? Appearance.liquidGlass.pillFill : "transparent"
        colBackgroundHover: Appearance.liquidGlass.enabled ? Appearance.liquidGlass.pillFillHover : Appearance.colors.colLayer1Hover
        contentItem: MaterialSymbol {
            anchors.centerIn: parent
            text: action.glyph
            iconSize: 18
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            color: action.active ? Appearance.colors.colPrimary : (Appearance.liquidGlass.enabled ? Tacit.inkSec : Appearance.colors.colSubtext)
        }
        StyledToolTip {
            text: action.tip
        }
    }

    // Header: count, silent, clear all
    Item {
        id: centerHeader
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.topMargin: root.pad
        anchors.leftMargin: root.pad + 8
        anchors.rightMargin: root.pad + 4
        height: root.headerHeight

        StyledText {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: Notifications.list.length > 0
                ? Translation.tr("Notifications · %1").arg(Notifications.list.length)
                : Translation.tr("Notifications")
            font.pixelSize: Appearance.font.pixelSize.small
            font.weight: Font.Medium
            color: Tacit.inkMain
        }

        Row {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 4

            HeaderAction {
                glyph: Notifications.silent ? "notifications_paused" : "notifications"
                active: Notifications.silent
                tip: Translation.tr("Silent")
                onClicked: Notifications.silent = !Notifications.silent
            }
            HeaderAction {
                glyph: "delete_sweep"
                tip: Translation.tr("Clear all")
                visible: Notifications.list.length > 0
                onClicked: Notifications.discardAllNotifications()
            }
        }
    }

    // Empty state
    StyledText {
        visible: Notifications.list.length === 0
        anchors.top: centerHeader.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.bottomMargin: root.pad
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        text: Translation.tr("No notifications")
        font.pixelSize: Appearance.font.pixelSize.small
        color: Tacit.inkMeta
    }

    // Full notification archive list
    NotificationListView {
        id: centerList
        visible: Notifications.list.length > 0
        anchors.top: centerHeader.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: root.pad
        anchors.topMargin: 4
        popup: false
        flat: true
        clip: true
    }
}
