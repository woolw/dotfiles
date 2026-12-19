// Panel system monitor: "CPU 12 %  GPU 4 %  RAM 38 %", each label in the
// dimmer inactive-text colour and each value bold in a Srcery colour. The
// stock text-only system monitor can colour only a small marker, not the
// value. Hovering shows temperatures and memory in use.
import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.kirigami as Kirigami
import org.kde.ksysguard.sensors as Sensors

PlasmoidItem {
    id: root

    // One "LABEL value" pair
    component Monitor: RowLayout {
        id: monitor
        property string label
        property alias sensorId: sensor.sensorId
        property color valueColor
        spacing: Kirigami.Units.smallSpacing

        Sensors.Sensor {
            id: sensor
            updateRateLimit: 2000
        }
        // Widest value, so the panel doesn't shift as numbers change
        TextMetrics {
            id: widest
            text: "100 %"
            font: value.font
        }

        Text {
            text: monitor.label
            color: Kirigami.Theme.disabledTextColor
            font.pixelSize: Kirigami.Theme.defaultFont.pixelSize
            Layout.alignment: Qt.AlignBaseline
        }
        Text {
            id: value
            text: isNaN(sensor.value) ? "–" : Math.round(sensor.value) + " %"
            color: monitor.valueColor
            font.pixelSize: Kirigami.Theme.defaultFont.pixelSize
            font.weight: Font.DemiBold
            horizontalAlignment: Text.AlignRight
            Layout.minimumWidth: widest.width
            Layout.alignment: Qt.AlignBaseline
        }
    }

    Sensors.Sensor { id: cpuTemp; sensorId: "cpu/all/averageTemperature"; updateRateLimit: 5000 }
    Sensors.Sensor { id: gpuTemp; sensorId: "gpu/gpu0/temperature"; updateRateLimit: 5000 }
    Sensors.Sensor { id: ramUsed; sensorId: "memory/physical/used"; updateRateLimit: 5000 }
    Sensors.Sensor { id: ramTotal; sensorId: "memory/physical/total"; updateRateLimit: 60000 }

    toolTipMainText: "System load"
    toolTipSubText: "CPU " + cpuTemp.formattedValue + "\nGPU " + gpuTemp.formattedValue
        + "\nRAM " + ramUsed.formattedValue + " of " + ramTotal.formattedValue

    // Shown inline in the panel; there's no popup. (A compactRepresentation
    // alone stays blank: with no fullRepresentation, Plasma shows nothing.)
    preferredRepresentation: fullRepresentation

    fullRepresentation: Item {
        Layout.minimumWidth: row.implicitWidth + Kirigami.Units.smallSpacing * 2
        Layout.preferredWidth: Layout.minimumWidth

        RowLayout {
            id: row
            anchors.centerIn: parent
            spacing: Kirigami.Units.largeSpacing * 2

            // Srcery bright blue, bright red and bright green
            Monitor { label: "CPU"; sensorId: "cpu/all/usage"; valueColor: "#68a8e4" }
            Monitor { label: "GPU"; sensorId: "gpu/gpu0/usage"; valueColor: "#f75341" }
            Monitor { label: "RAM"; sensorId: "memory/physical/usedPercent"; valueColor: "#98bc37" }
        }
    }
}
