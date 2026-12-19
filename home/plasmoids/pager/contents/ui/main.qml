// Panel pager: one small rounded box per virtual desktop, outlined in the
// text colour, the current one in the accent colour over a faint accent tint.
// Click a box to switch to it; scroll over the boxes to step through them.
// The stock pager sizes its boxes to the panel height and can't round them.
import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.kirigami as Kirigami
import org.kde.taskmanager as TaskManager
import org.kde.plasma.workspace.dbus as DBus

PlasmoidItem {
    id: root

    TaskManager.VirtualDesktopInfo {
        id: desktops
    }

    readonly property int current: Math.max(0, desktops.desktopIds.indexOf(desktops.currentDesktop))

    // KWin numbers desktops from 1
    function activate(index) {
        DBus.SessionBus.asyncCall({
            service: "org.kde.KWin",
            path: "/KWin",
            iface: "org.kde.KWin",
            member: "setCurrentDesktop",
            arguments: [index + 1],
            signature: "(i)"
        });
    }

    // Shown inline in the panel; there's no popup
    preferredRepresentation: fullRepresentation

    fullRepresentation: Item {
        Layout.minimumWidth: row.implicitWidth + Kirigami.Units.smallSpacing * 2
        Layout.preferredWidth: Layout.minimumWidth

        Row {
            id: row
            anchors.centerIn: parent
            spacing: Kirigami.Units.smallSpacing

            Repeater {
                model: desktops.numberOfDesktops

                delegate: MouseArea {
                    id: box
                    required property int index
                    readonly property bool active: index === root.current

                    width: 28
                    height: 20
                    hoverEnabled: true
                    onClicked: root.activate(index)

                    Rectangle {
                        anchors.fill: parent
                        radius: 4
                        border.width: 1
                        border.color: box.active ? Kirigami.Theme.highlightColor
                            : Qt.alpha(Kirigami.Theme.textColor, box.containsMouse ? 0.6 : 0.3)
                        color: box.active ? Qt.alpha(Kirigami.Theme.highlightColor, 0.15)
                            : box.containsMouse ? Qt.alpha(Kirigami.Theme.textColor, 0.08) : "transparent"
                    }
                }
            }
        }

        WheelHandler {
            onWheel: event => {
                const step = event.angleDelta.y < 0 ? 1 : -1;
                const count = desktops.numberOfDesktops;
                root.activate((root.current + step + count) % count);
            }
        }
    }
}
