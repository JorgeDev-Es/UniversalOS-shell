pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs
import qs.services
import UniversalOS.Libs
import UniversalOS.Libs.Widgets
import qs.modules.common.widgets
import qs.modules.ii.island.states

/**
 * Dedicated DropShelf panel ("shelf"), opened by hovering or clicking the
 * latest-item shelf pill to the left of the clock in the top bar, or by
 * dragging files onto the top bar.
 */
Item {
    id: root

    property bool active: false
    property bool dragOver: false
    readonly property bool draggingOut: shelfView.draggingOut

    implicitWidth: 560
    implicitHeight: shelfView.implicitHeight + 8

    onDraggingOutChanged: TopPanelManager.centerDraggingOut = root.draggingOut
    onActiveChanged: {
        if (root.active)
            DropShelf.prune();
        else
            root.dragOver = false;
    }

    function isOwn(item) {
        for (let p = item; p; p = p.parent)
            if (p === root)
                return true;
        return false;
    }

    // Drag proxy stays alive outside shelf tiles so Qt never segfaults mid-drag
    Item {
        id: dragProxy
        Drag.dragType: Drag.Automatic
        Drag.supportedActions: Qt.CopyAction
    }

    DropArea {
        anchors.fill: parent
        keys: ["text/uri-list"]
        onEntered: drag => {
            drag.accepted = drag.hasUrls;
            if (drag.accepted)
                root.dragOver = true;
        }
        onExited: root.dragOver = false
        onDropped: drop => {
            if (root.isOwn(drop.source)) {
                drop.accepted = false;
                return;
            }
            if (drop.hasUrls) {
                const vpnFiles = drop.urls.filter(u => Vpn.isVpnFile(u));
                for (const u of vpnFiles)
                    Vpn.importFile(u);
                const rest = drop.urls.filter(u => !Vpn.isVpnFile(u));
                if (rest.length > 0)
                    DropShelf.addItems(rest);
                drop.accept();
            } else {
                drop.accepted = false;
            }
            root.dragOver = false;
        }
    }

    IslandShelf {
        id: shelfView
        anchors.top: parent.top
        anchors.topMargin: 4
        anchors.left: parent.left
        anchors.right: parent.right
        dragProxy: dragProxy
        dragOver: root.dragOver
        onOpenFile: path => {
            if (path.length > 0)
                Quickshell.execDetached(["xdg-open", path]);
            TopPanelManager.close();
        }
    }
}
