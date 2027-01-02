pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Services.Mpris
import qs
import qs.services
import UniversalOS.Libs.Services
import UniversalOS.Libs
import UniversalOS.Libs.Widgets
import qs.modules.ii.island.states

/**
 * Dedicated playback control panel ("media"), opened by hovering or clicking the
 * independent music pill next to the clock in the top bar.
 */
Item {
    id: root

    property bool active: false
    readonly property MprisPlayer player: MprisController.activePlayer
    readonly property bool hasPlayer: root.player !== null && IslandController.mediaPresent
    readonly property var players: MprisController.players ?? []
    readonly property real headerHeight: 36

    implicitWidth: 460
    implicitHeight: root.headerHeight + (root.hasPlayer ? 156 : 76)

    // Header: player identity + player switcher (when multiple players exist) + open window button
    Item {
        id: mediaHeader
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.topMargin: 6
        anchors.leftMargin: 20
        anchors.rightMargin: 16
        height: root.headerHeight

        Row {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6

            MaterialSymbol {
                anchors.verticalCenter: parent.verticalCenter
                text: MprisController.isPlaying ? "graphic_eq" : "music_note"
                iconSize: 16
                color: MprisController.isPlaying ? Appearance.colors.colPrimary : IslandController.subtextColor
            }
            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                text: root.player?.identity || Translation.tr("Media")
                font.family: Appearance.font.family.main
                font.pixelSize: 13
                font.weight: Font.Medium
                color: Tacit.inkMain
            }
        }

        Row {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 4

            // Cycle active player when more than one MPRIS source is alive
            IslandControlButton {
                visible: root.players.length > 1
                implicitWidth: 26
                implicitHeight: 26
                glyph: "swap_horiz"
                iconSize: 16
                onActivated: {
                    const list = root.players;
                    if (list.length < 2)
                        return;
                    const idx = list.indexOf(root.player);
                    MprisController.setActivePlayer(list[(idx + 1) % list.length]);
                }
            }

            // Raise the player window
            IslandControlButton {
                visible: root.hasPlayer
                implicitWidth: 26
                implicitHeight: 26
                glyph: "open_in_new"
                iconSize: 15
                onActivated: {
                    IslandController.raisePlayer();
                    TopPanelManager.close();
                }
            }
        }
    }

    // Main playback controls (reuses IslandSheet: art, title, artist, seekable slider, transport)
    IslandSheet {
        id: playbackSheet
        anchors.top: mediaHeader.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        onRaise: TopPanelManager.close()
    }
}
