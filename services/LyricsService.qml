pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import UniversalOS.Libs
import UniversalOS.Libs.Functions
import UniversalOS.Native

Singleton {
    id: root

    readonly property MprisPlayer activePlayer: MprisController.activePlayer

    // Rebinding to another player fires no trackTitle change: the player that took over usually
    // has its title set already, so the previous song's words kept scrolling. Watch the pair,
    // which also catches two consecutive tracks that share a title.
    readonly property string trackKey: `${root.activePlayer?.trackTitle ?? ""}§${root.activePlayer?.trackArtist ?? ""}`
    onTrackKeyChanged: if (root.watched) refetchTimer.restart()

    // Lyrics widgets on screen (Lyrics.qml counts itself in and out). With none, no lookup runs:
    // lyrics.py asks lrclib.net for every track that is not cached.
    property int viewers: 0
    readonly property bool watched: root.viewers > 0
    onWatchedChanged: {
        if (root.watched) {
            root.restartLyrics()
        } else {
            refetchTimer.stop()
            root.lyricsReqSeq++
        }
    }

    Timer {
        // One track change arrives as two property changes, title and artist. A fetch per change
        // killed the first run halfway; wait for the pair to settle and fetch once.
        id: refetchTimer
        interval: 150
        onTriggered: root.restartLyrics()
    }

    property var lyricsLines: []
    property int activeIndex: -1
    property string status: "loading"
    property var slots: ["", "", "", "", "", "", ""]

    readonly property int before: 3
    readonly property int after:  3
    readonly property int total:  7

    function buildSlots(idx) {
        let result = []
        for (let i = 0; i < root.total; i++) {
            let lineIdx = idx - root.before + i
            if (lineIdx >= 0 && lineIdx < root.lyricsLines.length)
                result.push(root.lyricsLines[lineIdx].text || "♪")
            else
                result.push("")
        }
        return result
    }

    Timer {
        id: syncTimer
        interval: 300
        repeat: true
        running: root.status === "ok" && root.lyricsLines.length > 0
        onTriggered: {
            const pos = root.activePlayer?.position ?? 0
            let idx = -1
            for (let i = 0; i < root.lyricsLines.length; i++) {
                if (root.lyricsLines[i].time <= pos) idx = i
                else break
            }
            if (idx !== root.activeIndex) {
                root.activeIndex = idx
                root.slots = root.buildSlots(idx)
            }
        }
    }

    property int lyricsReqSeq: 0
    property string lyricsReqId: ""
    Connections {
        target: NativeSystem
        function onLyricsReady(requestId, status, lines) {
            if (requestId !== root.lyricsReqId) return
            if (status !== "ok" || !Array.isArray(lines) || lines.length === 0) {
                root.status = status === "no_info" ? "no_info" : "not_found"
                return
            }
            root.lyricsLines = lines
            root.activeIndex = -1
            root.slots = root.buildSlots(-1)
            root.status = "ok"
        }
    }

    function restartLyrics() {
        if (!root.watched) return
        root.lyricsLines = []
        root.activeIndex = -1
        root.slots = ["", "", "", "", "", "", ""]
        root.status = "loading"

        const title    = root.activePlayer?.trackTitle  ?? ""
        const artist   = root.activePlayer?.trackArtist ?? ""
        const duration = root.activePlayer?.length       ?? 0

        if (!title || !artist) { root.status = "no_info"; return }

        root.lyricsReqSeq++
        root.lyricsReqId = `lyr-${root.lyricsReqSeq}`
        NativeSystem.fetchLyrics(root.lyricsReqId, title, artist, Math.floor(duration))
    }
}