#!/usr/bin/env python3
"""
Session D-Bus Global Menu Registrar & Reader for Tacit's top notch.

Implements:
  - com.canonical.AppMenu.Registrar (/com/canonical/AppMenu/Registrar)
    for Qt, KDE, Electron, Chromium, LibreOffice, and GTK (appmenu-gtk-module) apps.
  - com.canonical.dbusmenu client with lazy AboutToShow and live LayoutUpdated signals.
  - Fallback org.gtk.Menus + org.gtk.Actions discovery for native GTK3/GTK4 apps.

Protocol: newline-delimited JSON on stdin (commands) and stdout (events).
"""

import json
import sys
import time

import dbus
import dbus.mainloop.glib
import dbus.service
from gi.repository import GLib

REGISTRAR_BUS = "com.canonical.AppMenu.Registrar"
REGISTRAR_PATH = "/com/canonical/AppMenu/Registrar"
DBUSMENU_IFACE = "com.canonical.dbusmenu"
GTK_MENUS_IFACE = "org.gtk.Menus"
GTK_ACTIONS_IFACE = "org.gtk.Actions"
INTROSPECT_IFACE = "org.freedesktop.DBus.Introspectable"

MENU_PROPS = [
    "label",
    "enabled",
    "visible",
    "type",
    "children-display",
    "toggle-type",
    "toggle-state",
    "shortcut",
    "icon-name",
]


def emit(obj):
    try:
        sys.stdout.write(json.dumps(obj, ensure_ascii=False) + "\n")
        sys.stdout.flush()
    except BrokenPipeError:
        sys.exit(0)


def strip_mnemonic(label):
    """Strip Qt/GTK mnemonic underscores while preserving escaped '__' -> '_'."""
    if not label:
        return ""
    out = []
    i = 0
    n = len(label)
    while i < n:
        ch = label[i]
        if ch == "_":
            if i + 1 < n and label[i + 1] == "_":
                out.append("_")
                i += 2
                continue
            i += 1
            continue
        out.append(ch)
        i += 1
    return "".join(out).strip()


def format_shortcut(raw):
    """Format com.canonical.dbusmenu shortcut (aas) into a readable string."""
    if not raw:
        return ""
    try:
        first = raw[0] if len(raw) > 0 else []
        parts = []
        mapping = {
            "Control": "Ctrl",
            "Control_L": "Ctrl",
            "Control_R": "Ctrl",
            "Alt": "Alt",
            "Shift": "Shift",
            "Super": "Super",
            "Meta": "Super",
            "Return": "Enter",
            "Escape": "Esc",
            "BackSpace": "Backspace",
            "Delete": "Del",
            "Prior": "PgUp",
            "Next": "PgDn",
        }
        for key in first:
            k = str(key)
            parts.append(mapping.get(k, k.upper() if len(k) == 1 else k))
        return "+".join(parts)
    except Exception:
        return ""


def get_parent_pid(pid):
    try:
        with open(f"/proc/{pid}/stat", "r", encoding="utf-8") as f:
            data = f.read()
        rparen = data.rfind(")")
        if rparen == -1:
            return 0
        fields = data[rparen + 2 :].split()
        return int(fields[1]) if len(fields) > 1 else 0
    except Exception:
        return 0


def pid_ancestors(pid, depth=6):
    res = []
    cur = int(pid or 0)
    seen = set()
    while cur > 1 and cur not in seen and len(res) < depth:
        res.append(cur)
        seen.add(cur)
        cur = get_parent_pid(cur)
    return res


def unwrap_dbus(val):
    if isinstance(val, (dbus.Boolean,)):
        return bool(val)
    if isinstance(val, (dbus.Int16, dbus.Int32, dbus.Int64, dbus.UInt16, dbus.UInt32, dbus.UInt64, dbus.Byte)):
        return int(val)
    if isinstance(val, dbus.Double):
        return float(val)
    if isinstance(val, (dbus.String, dbus.ObjectPath, dbus.Signature)):
        return str(val)
    if isinstance(val, dbus.Array):
        return [unwrap_dbus(x) for x in val]
    if isinstance(val, dbus.Dictionary):
        return {str(k): unwrap_dbus(v) for k, v in val.items()}
    if isinstance(val, dbus.Struct):
        return [unwrap_dbus(x) for x in val]
    return val


def parse_dbusmenu_node(node):
    """Convert a (id, props, children) dbusmenu struct to a clean JSON dict."""
    item_id = int(node[0])
    props = {str(k): unwrap_dbus(v) for k, v in node[1].items()}
    raw_children = node[2] if len(node) > 2 else []

    visible = props.get("visible", True)
    if visible is False:
        return None

    item_type = str(props.get("type", "standard"))
    is_separator = item_type == "separator"
    label = strip_mnemonic(str(props.get("label", "")))
    enabled = bool(props.get("enabled", True))
    children_display = str(props.get("children-display", ""))
    toggle_type = str(props.get("toggle-type", ""))
    toggle_state = int(props.get("toggle-state", -1))
    shortcut = format_shortcut(props.get("shortcut", []))

    children = []
    for child in raw_children:
        parsed = parse_dbusmenu_node(child)
        if parsed is not None:
            children.append(parsed)

    # Collapse consecutive or leading/trailing separators
    cleaned = []
    for c in children:
        if c["separator"]:
            if not cleaned or cleaned[-1]["separator"]:
                continue
        cleaned.append(c)
    while cleaned and cleaned[-1]["separator"]:
        cleaned.pop()

    has_submenu = children_display == "submenu" or len(cleaned) > 0

    return {
        "id": item_id,
        "label": label,
        "enabled": enabled,
        "separator": is_separator,
        "hasSubmenu": has_submenu,
        "toggleType": toggle_type,
        "toggleState": toggle_state,
        "shortcut": shortcut,
        "children": cleaned,
    }


class AppMenuRegistrar(dbus.service.Object):
    def __init__(self, bus):
        self.bus = bus
        self.dbus_iface = dbus.Interface(
            bus.get_object("org.freedesktop.DBus", "/org/freedesktop/DBus"),
            "org.freedesktop.DBus",
        )
        self.bus_name = None
        try:
            self.bus_name = dbus.service.BusName(
                REGISTRAR_BUS, bus=bus, allow_replacement=True, replace_existing=False, do_not_queue=True
            )
            super().__init__(self.bus_name, REGISTRAR_PATH)
            self.owns_registrar = True
        except dbus.exceptions.NameExistsException:
            # Another registrar already owns the name; we can still query it or fall back.
            self.owns_registrar = False

        # windowId -> (sender, path, pid)
        self.by_window = {}
        # pid -> list of (windowId, sender, path) (most recent last)
        self.by_pid = {}
        # sender -> set of windowIds
        self.by_sender = {}

        # Currently focused window & menu target
        self.focused_pid = 0
        self.active_protocol = "none"
        self.active_service = ""
        self.active_path = ""
        self.active_actions_path = ""
        self._signal_matches = []
        self._refresh_source = None

        # Watch bus disconnects to prune stale registrations
        self.bus.add_signal_receiver(
            self._on_name_owner_changed,
            signal_name="NameOwnerChanged",
            dbus_interface="org.freedesktop.DBus",
        )

    def _sender_pid(self, sender):
        try:
            return int(self.dbus_iface.GetConnectionUnixProcessID(sender))
        except Exception:
            return 0

    def _on_name_owner_changed(self, name, old_owner, new_owner):
        if old_owner and not new_owner:
            wids = self.by_sender.pop(str(old_owner), None)
            if wids:
                changed = False
                for wid in list(wids):
                    entry = self.by_window.pop(wid, None)
                    if entry:
                        _, _, pid = entry
                        if pid in self.by_pid:
                            self.by_pid[pid] = [e for e in self.by_pid[pid] if e[0] != wid]
                            if not self.by_pid[pid]:
                                del self.by_pid[pid]
                        if self.owns_registrar:
                            self.WindowUnregistered(dbus.UInt32(wid))
                        changed = True
                if changed and str(old_owner) == self.active_service:
                    self._clear_active_menu()
                    self._emit_empty()

    @dbus.service.method(
        REGISTRAR_BUS,
        in_signature="uo",
        out_signature="",
        sender_keyword="sender",
    )
    def RegisterWindow(self, window_id, menu_object_path, sender=None):
        wid = int(window_id)
        path = str(menu_object_path)
        snd = str(sender)
        pid = self._sender_pid(snd)

        # Clean up any prior registration for this window_id
        old = self.by_window.get(wid)
        if old:
            old_snd, _, old_pid = old
            if old_snd in self.by_sender:
                self.by_sender[old_snd].discard(wid)
            if old_pid in self.by_pid:
                self.by_pid[old_pid] = [e for e in self.by_pid[old_pid] if e[0] != wid]
                if not self.by_pid[old_pid]:
                    del self.by_pid[old_pid]

        self.by_window[wid] = (snd, path, pid)
        self.by_sender.setdefault(snd, set()).add(wid)
        if pid > 0:
            entries = self.by_pid.setdefault(pid, [])
            entries = [e for e in entries if e[0] != wid]
            entries.append((wid, snd, path))
            self.by_pid[pid] = entries

        if self.owns_registrar:
            self.WindowRegistered(dbus.UInt32(wid), snd, dbus.ObjectPath(path))

        # If this registration belongs to the currently focused window, refresh immediately!
        if self.focused_pid > 0 and self._pids_match(self.focused_pid, pid):
            self._attach_dbusmenu(snd, path)

    @dbus.service.method(REGISTRAR_BUS, in_signature="u", out_signature="")
    def UnregisterWindow(self, window_id):
        wid = int(window_id)
        old = self.by_window.pop(wid, None)
        if not old:
            return
        snd, path, pid = old
        if snd in self.by_sender:
            self.by_sender[snd].discard(wid)
            if not self.by_sender[snd]:
                del self.by_sender[snd]
        if pid in self.by_pid:
            self.by_pid[pid] = [e for e in self.by_pid[pid] if e[0] != wid]
            if not self.by_pid[pid]:
                del self.by_pid[pid]
        if self.owns_registrar:
            self.WindowUnregistered(dbus.UInt32(wid))
        if snd == self.active_service and path == self.active_path:
            self._clear_active_menu()
            self._emit_empty()

    @dbus.service.method(REGISTRAR_BUS, in_signature="u", out_signature="so")
    def GetMenuForWindow(self, window_id):
        wid = int(window_id)
        entry = self.by_window.get(wid)
        if not entry:
            return ("", dbus.ObjectPath("/"))
        return (entry[0], dbus.ObjectPath(entry[1]))

    @dbus.service.signal(REGISTRAR_BUS, signature="uso")
    def WindowRegistered(self, window_id, service, menu_object_path):
        pass

    @dbus.service.signal(REGISTRAR_BUS, signature="u")
    def WindowUnregistered(self, window_id):
        pass

    # ------------------------------------------------------------------ matching & querying

    def _pids_match(self, focused_pid, candidate_pid):
        if focused_pid <= 0 or candidate_pid <= 0:
            return False
        if focused_pid == candidate_pid:
            return True
        f_anc = set(pid_ancestors(focused_pid, 4))
        c_anc = set(pid_ancestors(candidate_pid, 4))
        return (focused_pid in c_anc) or (candidate_pid in f_anc)

    def _find_dbusmenu_for_pid(self, pid):
        if pid <= 0:
            return None
        # Exact PID match first
        entries = self.by_pid.get(pid)
        if entries:
            _, snd, path = entries[-1]
            return (snd, path)
        # Ancestor / child PID match (e.g., Electron/Chromium multi-process)
        for cand_pid, cand_entries in self.by_pid.items():
            if cand_entries and self._pids_match(pid, cand_pid):
                _, snd, path = cand_entries[-1]
                return (snd, path)
        return None

    def _clear_active_menu(self):
        for match in self._signal_matches:
            try:
                match.remove()
            except Exception:
                pass
        self._signal_matches = []
        if self._refresh_source is not None:
            GLib.source_remove(self._refresh_source)
            self._refresh_source = None
        self.active_protocol = "none"
        self.active_service = ""
        self.active_path = ""
        self.active_actions_path = ""

    def _emit_empty(self):
        emit({"ev": "menu", "pid": self.focused_pid, "protocol": "none", "items": []})

    def _schedule_refresh(self):
        if self._refresh_source is not None:
            GLib.source_remove(self._refresh_source)
        self._refresh_source = GLib.timeout_add(60, self._do_scheduled_refresh)

    def _do_scheduled_refresh(self):
        self._refresh_source = None
        if self.active_protocol == "dbusmenu" and self.active_service and self.active_path:
            self._fetch_and_emit_dbusmenu()
        return False

    def _attach_dbusmenu(self, service, path):
        if self.active_protocol == "dbusmenu" and self.active_service == service and self.active_path == path:
            self._fetch_and_emit_dbusmenu()
            return
        self._clear_active_menu()
        self.active_protocol = "dbusmenu"
        self.active_service = service
        self.active_path = path

        try:
            m1 = self.bus.add_signal_receiver(
                self._on_layout_updated,
                signal_name="LayoutUpdated",
                dbus_interface=DBUSMENU_IFACE,
                bus_name=service,
                path=path,
            )
            m2 = self.bus.add_signal_receiver(
                self._on_items_updated,
                signal_name="ItemsPropertiesUpdated",
                dbus_interface=DBUSMENU_IFACE,
                bus_name=service,
                path=path,
            )
            self._signal_matches = [m1, m2]
        except Exception:
            pass

        self._fetch_and_emit_dbusmenu()

    def _on_layout_updated(self, revision, parent_id):
        self._schedule_refresh()

    def _on_items_updated(self, updated, removed):
        self._schedule_refresh()

    def _fetch_and_emit_dbusmenu(self):
        try:
            obj = self.bus.get_object(self.active_service, self.active_path)
            iface = dbus.Interface(obj, DBUSMENU_IFACE)
            _, layout = iface.GetLayout(dbus.Int32(0), dbus.Int32(2), dbus.Array(MENU_PROPS, signature="s"))
            root = parse_dbusmenu_node(layout)
            items = root["children"] if root else []
            # Filter out empty/separator top-level entries
            top = [it for it in items if not it["separator"] and it["label"]]
            emit({"ev": "menu", "pid": self.focused_pid, "protocol": "dbusmenu", "items": top})
        except Exception:
            self._emit_empty()

    # ------------------------------------------------------------------ GTK Menus fallback

    def _find_gtk_menu_for_pid(self, pid):
        """Best-effort discovery of org.gtk.Menus on well-known bus names owned by this PID."""
        if pid <= 0:
            return None
        try:
            names = self.dbus_iface.ListNames()
        except Exception:
            return None

        well_known = [str(n) for n in names if not str(n).startswith(":") and "." in str(n)]
        for name in well_known:
            # Skip system/desktop services
            if name.startswith(("org.freedesktop.", "org.a11y.", "org.bluez.", "ca.desrt.", "com.canonical.")):
                continue
            try:
                owner_pid = int(self.dbus_iface.GetConnectionUnixProcessID(name))
            except Exception:
                continue
            if not self._pids_match(pid, owner_pid):
                continue
            base_path = "/" + name.replace(".", "/")
            for candidate in (f"{base_path}/menus/menubar", f"{base_path}/menus/appmenu"):
                try:
                    obj = self.bus.get_object(name, candidate)
                    xml = dbus.Interface(obj, INTROSPECT_IFACE).Introspect()
                    if GTK_MENUS_IFACE in xml:
                        return (name, candidate, base_path)
                except Exception:
                    continue
        return None

    def _attach_gtk_menu(self, service, menu_path, actions_path):
        self._clear_active_menu()
        self.active_protocol = "gtk"
        self.active_service = service
        self.active_path = menu_path
        self.active_actions_path = actions_path
        self._fetch_and_emit_gtk_menu()

    def _fetch_and_emit_gtk_menu(self):
        try:
            obj = self.bus.get_object(self.active_service, self.active_path)
            iface = dbus.Interface(obj, GTK_MENUS_IFACE)
            groups = iface.Start(dbus.Array([dbus.UInt32(0)], signature="u"))
            # groups: a(uuaa{sv}) -> (subscription_id, menu_id, list_of_items)
            menus = {}
            for sub_id, menu_id, items in groups:
                menus[(int(sub_id), int(menu_id))] = [unwrap_dbus(it) for it in items]

            def build_group(sub_id, menu_id, depth=0):
                if depth > 4:
                    return []
                raw_items = menus.get((sub_id, menu_id), [])
                out = []
                for idx, it in enumerate(raw_items):
                    label = strip_mnemonic(str(it.get("label", "")))
                    action = str(it.get("action", ""))
                    target = it.get("target", None)
                    submenu_ref = it.get(":submenu")
                    section_ref = it.get(":section")
                    if section_ref and isinstance(section_ref, list) and len(section_ref) == 2:
                        sec_items = build_group(int(section_ref[0]), int(section_ref[1]), depth + 1)
                        if sec_items:
                            if out and not out[-1]["separator"]:
                                out.append({
                                    "id": -(len(out) + 1),
                                    "label": "",
                                    "enabled": False,
                                    "separator": True,
                                    "hasSubmenu": False,
                                    "toggleType": "",
                                    "toggleState": -1,
                                    "shortcut": "",
                                    "children": [],
                                })
                            out.extend(sec_items)
                        continue
                    children = []
                    has_sub = False
                    if submenu_ref and isinstance(submenu_ref, list) and len(submenu_ref) == 2:
                        has_sub = True
                        s_sub, s_menu = int(submenu_ref[0]), int(submenu_ref[1])
                        if (s_sub, s_menu) not in menus:
                            try:
                                extra = iface.Start(dbus.Array([dbus.UInt32(s_sub)], signature="u"))
                                for es, em, eitems in extra:
                                    menus[(int(es), int(em))] = [unwrap_dbus(x) for x in eitems]
                            except Exception:
                                pass
                        children = build_group(s_sub, s_menu, depth + 1)
                    if label:
                        out.append({
                            "id": (sub_id << 16) | (menu_id << 8) | idx,
                            "label": label,
                            "enabled": True,
                            "separator": False,
                            "hasSubmenu": has_sub or len(children) > 0,
                            "toggleType": "",
                            "toggleState": -1,
                            "shortcut": "",
                            "action": action,
                            "target": target,
                            "children": children,
                        })
                return out

            top = build_group(0, 0)
            top = [it for it in top if not it["separator"] and it["label"]]
            emit({"ev": "menu", "pid": self.focused_pid, "protocol": "gtk", "items": top})
        except Exception:
            self._emit_empty()

    # ------------------------------------------------------------------ commands from QML

    def handle_command(self, msg):
        cmd = msg.get("cmd", "")

        if cmd == "focus":
            pid = int(msg.get("pid") or 0)
            self.focused_pid = pid
            if pid <= 0:
                self._clear_active_menu()
                self._emit_empty()
                return
            match = self._find_dbusmenu_for_pid(pid)
            if match:
                self._attach_dbusmenu(match[0], match[1])
                return
            gtk_match = self._find_gtk_menu_for_pid(pid)
            if gtk_match:
                self._attach_gtk_menu(gtk_match[0], gtk_match[1], gtk_match[2])
                return
            self._clear_active_menu()
            self._emit_empty()

        elif cmd == "aboutToShow":
            item_id = int(msg.get("id") or 0)
            if self.active_protocol != "dbusmenu" or not self.active_service:
                return
            try:
                obj = self.bus.get_object(self.active_service, self.active_path)
                iface = dbus.Interface(obj, DBUSMENU_IFACE)
                try:
                    iface.AboutToShow(dbus.Int32(item_id))
                except Exception:
                    pass
                _, layout = iface.GetLayout(
                    dbus.Int32(item_id), dbus.Int32(2), dbus.Array(MENU_PROPS, signature="s")
                )
                node = parse_dbusmenu_node(layout)
                children = node["children"] if node else []
                emit({"ev": "submenu", "id": item_id, "items": children})
            except Exception:
                pass

        elif cmd == "activate":
            if self.active_protocol == "dbusmenu" and self.active_service:
                item_id = int(msg.get("id") or 0)
                try:
                    obj = self.bus.get_object(self.active_service, self.active_path)
                    iface = dbus.Interface(obj, DBUSMENU_IFACE)
                    iface.Event(
                        dbus.Int32(item_id),
                        "clicked",
                        dbus.String("", variant_level=1),
                        dbus.UInt32(int(time.time()) & 0xFFFFFFFF),
                    )
                except Exception:
                    pass
            elif self.active_protocol == "gtk" and self.active_service:
                action = str(msg.get("action") or "")
                if not action:
                    return
                # Strip "app." or "win." prefix
                if "." in action:
                    prefix, act_name = action.split(".", 1)
                else:
                    prefix, act_name = "app", action
                try:
                    target_path = self.active_actions_path
                    if prefix == "win":
                        target_path = f"{self.active_actions_path}/window/1"
                    obj = self.bus.get_object(self.active_service, target_path)
                    iface = dbus.Interface(obj, GTK_ACTIONS_IFACE)
                    param = dbus.Array([], signature="v")
                    if msg.get("target") is not None:
                        param = dbus.Array([dbus.String(str(msg["target"]), variant_level=1)], signature="v")
                    iface.Activate(act_name, param, dbus.Dictionary({}, signature="sv"))
                except Exception:
                    pass

        elif cmd == "refresh":
            if self.active_protocol == "dbusmenu":
                self._fetch_and_emit_dbusmenu()
            elif self.active_protocol == "gtk":
                self._fetch_and_emit_gtk_menu()


def main():
    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    bus = dbus.SessionBus()
    registrar = AppMenuRegistrar(bus)
    loop = GLib.MainLoop()

    def on_stdin(source, condition):
        if condition & GLib.IOCondition.HUP:
            loop.quit()
            return False
        line = sys.stdin.readline()
        if not line:
            loop.quit()
            return False
        line = line.strip()
        if not line:
            return True
        try:
            msg = json.loads(line)
            registrar.handle_command(msg)
        except Exception:
            pass
        return True

    GLib.io_add_watch(sys.stdin, GLib.IOCondition.IN | GLib.IOCondition.HUP, on_stdin)
    emit({"ev": "ready", "ownsRegistrar": registrar.owns_registrar})

    try:
        loop.run()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
