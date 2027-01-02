pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.services
import UniversalOS.Libs.Services

/**
 * What you are doing now, read once and shared: the focused window's app, its title
 * (cleaned of the browser's suffix), its address, and - on demand - the working directory of
 * the shell inside a focused terminal. Origins asks it at the moment a file arrives (which
 * page a download came from, which window a screenshot shows); Files asks it to choose where
 * to open; hand-to-Claude asks it for the folder.
 */
Singleton {
    id: root

    readonly property var top: ToplevelManager.activeToplevel
    readonly property string app: root.top?.appId ?? ""
    readonly property string rawTitle: root.top?.title ?? ""
    readonly property string title: root.cleanTitle(root.app, root.rawTitle)
    readonly property string address: root.top?.HyprlandToplevel?.address ? `0x${root.top.HyprlandToplevel.address}` : ""
    readonly property bool terminal: ["foot", "footclient", "kitty", "alacritty", "org.wezfurlong.wezterm", "com.mitchellh.ghostty"].includes(root.app)
    readonly property bool browser: ["zen", "zen-browser", "firefox", "chromium", "thorium-browser", "google-chrome"].some(b => root.app.toLowerCase().includes(b))
    // A private window's title is nobody's business: nothing that happens in it is recorded.
    readonly property bool privateWindow: /private browsing|inprivate|incognito|privat fönster/i.test(root.rawTitle)

    // "Tiger wallpapers 4k — Zen Browser" -> "Tiger wallpapers 4k"
    function cleanTitle(app, title) {
        let t = (title ?? "").trim();
        t = t.replace(/\s+[—–-]\s+(Zen Browser|Zen|Mozilla Firefox|Firefox|Chromium|Thorium|Google Chrome)$/i, "");
        t = t.replace(/^\(\d+\)\s+/, "");   // "(3) Inbox" badges
        return t;
    }

    // The folder a terminal window is in: its shell's cwd (the first child of the terminal's
    // pid), read from /proc. Asynchronous: a process, so never on a frame. cb("") when unknown.
    function cwdFor(address, cb) {
        const client = HyprlandData.windowByAddress[address];
        const pid = client?.pid ?? 0;
        if (!pid) {
            cb("");
            return;
        }
        const p = cwdProc.createObject(root, { "pid": pid, "cb": cb });
        p.running = true;
    }
    function cwdOfFocused(cb) {
        if (!root.terminal) {
            cb("");
            return;
        }
        root.cwdFor(root.address, cb);
    }

    Component {
        id: cwdProc
        Process {
            id: proc
            property int pid: 0
            property var cb
            command: ["bash", "-c", `c=$(pgrep -P ${proc.pid} | head -1); [ -n "$c" ] || c=${proc.pid}; d=$(pgrep -P "$c" | head -1); for p in "$d" "$c"; do [ -n "$p" ] && w=$(readlink /proc/$p/cwd 2>/dev/null) && [ -d "$w" ] && { printf '%s' "$w"; exit 0; }; done`]
            stdout: StdioCollector {
                onStreamFinished: {
                    proc.cb(text.trim());
                    proc.destroy();
                }
            }
        }
    }
}
