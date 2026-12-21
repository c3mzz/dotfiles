import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import qs
import qs.lucidui

// thermal / power profile pill on the bar: click to pick Power saver, Balanced
// or Performance; scroll on the pill to cycle through them
BarPill {
    id: root

    readonly property int cur: Power.profile
    readonly property string shortLabel: {
        if (root.cur === PowerProfile.Performance)
            return I18n.tr("Perf");

        if (root.cur === PowerProfile.PowerSaver)
            return I18n.tr("Quiet");

        return I18n.tr("Balanced");
    }
    readonly property color accentColor: {
        if (root.cur === PowerProfile.Performance)
            return Theme.warning;

        if (root.cur === PowerProfile.PowerSaver)
            return Theme.accent;

        return Theme.text;
    }

    property string cpuTemp: ""
    property string gpuTemp: ""

    shown: Prefs.showProfile && Power.available.length > 0
    compactWidth: compactRow.implicitWidth + Theme.barDp(20)
    panelWidth: Theme.dp(300)
    panelHeight: panelColumn.implicitHeight + Theme.dp(32)
    expandedRadius: Theme.shapeXl

    onExpandedChanged: {
        if (root.expanded) {
            tempProbe.running = false;
            tempProbe.running = true;
            tempTimer.restart();
        } else {
            tempTimer.stop();
        }
    }

    Timer {
        id: tempTimer

        interval: 2500
        repeat: true
        onTriggered: {
            if (root.expanded && !tempProbe.running)
                tempProbe.running = true;

        }
    }

    // read CPU + GPU temperatures only while the dropdown is open
    Process {
        id: tempProbe

        command: ["sh", "-c", "cpu=''; for d in /sys/class/hwmon/hwmon*; do n=$(cat \"$d/name\" 2>/dev/null); if [ \"$n\" = 'k10temp' ] || [ \"$n\" = 'coretemp' ]; then t=$(cat \"$d/temp1_input\" 2>/dev/null); [ -n \"$t\" ] && cpu=$((t / 1000)); break; fi; done; [ -z \"$cpu\" ] && [ -r /sys/class/thermal/thermal_zone0/temp ] && cpu=$(($(cat /sys/class/thermal/thermal_zone0/temp) / 1000)); gpu=$(nvidia-smi --query-gpu=temperature.gpu --format=csv,noheader,nounits 2>/dev/null | head -n1 | cut -d. -f1); printf '%s\\n%s\\n' \"$cpu\" \"$gpu\""]

        stdout: StdioCollector {
            onStreamFinished: {
                const lines = this.text.split("\n");
                const c = (lines[0] || "").trim();
                const g = (lines[1] || "").trim();
                root.cpuTemp = c !== "" ? c + "°" : "";
                root.gpuTemp = g !== "" ? g + "°" : "";
            }
        }

    }

    compactContent: [
        Row {
            id: compactRow

            anchors.centerIn: parent
            spacing: Theme.barDp(6)

            Icon {
                anchors.verticalCenter: parent.verticalCenter
                name: Power.symbol(root.cur)
                size: Theme.barDp(16)
                fill: 1
                color: root.accentColor

                Behavior on color {
                    enabled: !Theme.paletteSwap

                    ColorAnimation {
                        duration: Theme.barMs(180)
                    }

                }

            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: root.shortLabel
                color: root.cur === PowerProfile.Performance ? Theme.warning : Theme.text
                font.family: Theme.fontFamily
                font.pixelSize: Theme.barFs(12)
                font.weight: Font.Medium

                Behavior on color {
                    enabled: !Theme.paletteSwap

                    ColorAnimation {
                        duration: Theme.barMs(180)
                    }

                }

            }

        },
        WheelHandler {
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: (event) => {
                if (root.expanded)
                    return ;

                event.accepted = true;
                const avail = Power.available;
                if (avail.length < 2)
                    return ;

                const idx = avail.indexOf(Power.profile);
                const step = event.angleDelta.y > 0 ? 1 : -1;
                const next = ((idx + step) % avail.length + avail.length) % avail.length;
                Power.set(avail[next]);
            }
        }
    ]

    panelContent: [
        Column {
            id: panelColumn

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Theme.dp(16)
            spacing: Theme.dp(10)

            Item {
                width: parent.width
                height: Theme.dp(28)

                Text {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    text: I18n.tr("Thermal profile")
                    color: Theme.accent
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontTitleSm
                    font.weight: Font.DemiBold
                }

                Rectangle {
                    visible: root.cpuTemp !== "" || root.gpuTemp !== ""
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: tempLabel.implicitWidth + Theme.dp(18)
                    height: Theme.dp(24)
                    radius: Theme.dp(12)
                    color: Theme.accentContainer

                    Text {
                        id: tempLabel

                        anchors.centerIn: parent
                        text: {
                            const parts = [];
                            if (root.cpuTemp !== "")
                                parts.push("CPU " + root.cpuTemp);
                            if (root.gpuTemp !== "")
                                parts.push("GPU " + root.gpuTemp);
                            return parts.join(" · ");
                        }
                        color: Theme.fgAccentContainer
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontLabelMd
                        font.weight: Font.Medium
                    }

                }

            }

            PowerPanel {
                width: parent.width
            }

        }
    ]

}
