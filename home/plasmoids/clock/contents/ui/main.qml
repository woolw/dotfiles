// Panel clock: "HH:mm" bold and larger in the text colour, "yyyy-MM-dd"
// smaller in the dimmer inactive-text colour (both from the colour scheme).
// Plasma's own digital clock can't style the time and date separately.
// Clicking it opens a month calendar, like the stock clock.
import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.kirigami as Kirigami
import org.kde.plasma.workspace.calendar as PlasmaCalendar

PlasmoidItem {
    id: root

    property date now: new Date()

    Timer {
        interval: 1000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.now = new Date()
    }

    toolTipMainText: Qt.formatDate(root.now, Qt.locale().dateFormat(Locale.LongFormat))
    toolTipSubText: ""

    preferredRepresentation: compactRepresentation

    compactRepresentation: MouseArea {
        Layout.minimumWidth: row.implicitWidth + Kirigami.Units.smallSpacing * 2
        Layout.preferredWidth: Layout.minimumWidth
        onClicked: root.expanded = !root.expanded

        RowLayout {
            id: row
            anchors.centerIn: parent
            spacing: Kirigami.Units.smallSpacing * 2

            Text {
                text: Qt.formatTime(root.now, "HH:mm")
                color: Kirigami.Theme.textColor
                font.pixelSize: Math.round(Kirigami.Theme.defaultFont.pixelSize * 1.3)
                font.weight: Font.DemiBold
                Layout.alignment: Qt.AlignBaseline
            }
            Text {
                text: Qt.formatDate(root.now, "yyyy-MM-dd")
                color: Kirigami.Theme.disabledTextColor
                font.pixelSize: Kirigami.Theme.defaultFont.pixelSize
                Layout.alignment: Qt.AlignBaseline
            }
        }
    }

    fullRepresentation: Item {
        Layout.preferredWidth: Kirigami.Units.gridUnit * 22
        Layout.preferredHeight: Kirigami.Units.gridUnit * 20

        PlasmaCalendar.MonthView {
            anchors.fill: parent
            anchors.margins: Kirigami.Units.smallSpacing
            today: root.now
            showWeekNumbers: true
        }
    }
}
