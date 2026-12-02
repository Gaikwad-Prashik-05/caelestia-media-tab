import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.Config
import qs.components
import qs.services
import "outputs.js" as Outputs

// Where the sound goes, as one pill; a click moves to the next output.
StyledRect {
    id: root

    property var list: []
    property bool showLabel: false
    readonly property int current: list.findIndex(o => o.active)
    readonly property var entry: list[current] ?? null

    visible: list.length > 0
    implicitWidth: row.implicitWidth + Tokens.padding.medium * 2
    implicitHeight: row.implicitHeight + Tokens.padding.small * 2
    radius: Tokens.rounding.full
    color: Colours.palette.m3surfaceContainer

    Process {
        id: poll

        command: ["pactl", "-f", "json", "list", "sinks"]
        stdout: StdioCollector {
            onStreamFinished: root.list = Outputs.parseSinks(text, Audio.sink?.name ?? "")
        }
    }

    Timer {
        running: root.visible || root.list.length === 0
        interval: 2000
        repeat: true
        triggeredOnStart: true
        onTriggered: poll.running = true
    }

    StateLayer {
        color: Colours.palette.m3onSurface
        disabled: root.list.length < 2
        onClicked: {
            Quickshell.execDetached(Outputs.selectCommand(root.list[(root.current + 1) % root.list.length]));
            poll.running = true;
        }
    }

    Row {
        id: row

        anchors.centerIn: parent
        spacing: Tokens.spacing.extraSmall

        MaterialIcon {
            anchors.verticalCenter: parent.verticalCenter
            text: root.entry?.icon ?? "speaker"
            color: Colours.palette.m3onSurfaceVariant
        }

        // icon only on the movie card; the full name is in the normal tab's output chips
        StyledText {
            anchors.verticalCenter: parent.verticalCenter
            visible: root.showLabel
            text: root.entry?.label ?? "Output"
            font: Tokens.font.body.small
            color: Colours.palette.m3onSurface
        }
    }
}
