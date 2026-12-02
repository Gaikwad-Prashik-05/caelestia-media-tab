import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Caelestia.Config
import qs.components
import qs.services

// Empty Media tab: offer the newest unfinished movie mpv saved a position for (movie.py resume).
// Nothing found -> invisible, and the usual "Nothing playing" shows underneath.
Item {
    id: root

    // set by the parent: true while the tab is on screen with nothing playing
    property bool wanted: false
    property var movie: ({})
    readonly property bool has: !!movie.path
    readonly property string helper: Qt.resolvedUrl("movie.py").toString().replace("file://", "")

    function fmt(secs: real): string {
        const s = Math.max(0, Math.floor(secs));
        const h = Math.floor(s / 3600);
        const m = Math.floor((s % 3600) / 60);
        const ss = String(s % 60).padStart(2, "0");
        return h > 0 ? `${h}:${String(m).padStart(2, "0")}:${ss}` : `${m}:${ss}`;
    }

    function when(epoch: int): string {
        const day = d => new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime();
        const days = Math.round((day(new Date()) - day(new Date(epoch * 1000))) / 86400000);
        return days <= 0 ? "today" : days === 1 ? "yesterday" : `${days} days ago`;
    }

    visible: wanted && has
    onWantedChanged: if (wanted) {
        proc.running = false;
        proc.running = true;
    }

    Process {
        id: proc

        command: ["python3", "-I", root.helper, "resume"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.movie = JSON.parse(text);
                } catch (e) {
                    root.movie = {};
                }
            }
        }
    }

    StyledClippingRect {
        anchors.fill: parent
        radius: Tokens.rounding.large
        color: Colours.palette.m3surfaceContainer

        Image {
            anchors.fill: parent
            source: root.movie.picture ? `file://${root.movie.picture}` : ""
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            sourceSize.width: 960
            opacity: status === Image.Ready ? 0.45 : 0
        }

        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                orientation: Gradient.Horizontal

                GradientStop {
                    position: 0
                    color: Qt.alpha(Colours.palette.m3surfaceContainer, 0.95)
                }
                GradientStop {
                    position: 0.55
                    color: Qt.alpha(Colours.palette.m3surfaceContainer, 0.6)
                }
                GradientStop {
                    position: 1
                    color: Qt.alpha(Colours.palette.m3surfaceContainer, 0.1)
                }
            }
        }

        ColumnLayout {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: Tokens.padding.extraLarge * 1.5
            width: parent.width * 0.6
            spacing: Tokens.spacing.small

            StyledText {
                text: root.has ? `You stopped ${root.fmt(root.movie.start)} in, ${root.when(root.movie.stopped)}` : ""
                font: Tokens.font.body.large
                color: Colours.palette.m3onSurfaceVariant
            }

            StyledText {
                Layout.fillWidth: true
                text: (root.movie.title ?? "") + (root.movie.year ? `  ${root.movie.year}` : "")
                font: Tokens.font.headline.medium
                color: Colours.palette.m3onSurface
                elide: Text.ElideRight
            }

            StyledText {
                text: {
                    const left = (root.movie.duration ?? 0) - (root.movie.start ?? 0);
                    return `${root.fmt(left)} left · would end at ${Qt.formatTime(new Date(Date.now() + left * 1000), "h:mm AP")}`;
                }
                font: Tokens.font.body.large
                color: Colours.palette.m3onSurfaceVariant
            }

            Rectangle {
                Layout.topMargin: Tokens.spacing.small
                Layout.preferredWidth: 300
                implicitHeight: 4
                radius: 2
                color: Qt.alpha(Colours.palette.m3onSurface, 0.2)

                Rectangle {
                    height: parent.height
                    radius: parent.radius
                    width: parent.width * Math.min(1, (root.movie.start ?? 0) / Math.max(1, root.movie.duration ?? 1))
                    color: Colours.palette.m3primary
                }
            }

            StyledRect {
                Layout.topMargin: Tokens.spacing.large
                implicitWidth: resumeRow.implicitWidth + Tokens.padding.large * 2
                implicitHeight: resumeRow.implicitHeight + Tokens.padding.medium * 2
                radius: Tokens.rounding.full
                color: Colours.palette.m3primary

                StateLayer {
                    color: Colours.palette.m3onPrimary
                    // mpv resumes on its own from the saved position
                    onClicked: Quickshell.execDetached(["mpv", root.movie.path])
                }

                Row {
                    id: resumeRow

                    anchors.centerIn: parent
                    spacing: Tokens.spacing.small

                    MaterialIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "play_arrow"
                        color: Colours.palette.m3onPrimary
                    }

                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Resume"
                        font: Tokens.font.title.medium
                        color: Colours.palette.m3onPrimary
                    }
                }
            }
        }
    }
}
