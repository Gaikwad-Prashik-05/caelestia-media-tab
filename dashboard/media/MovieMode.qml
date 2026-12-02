import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services

// The Media tab while mpv plays something from ~/Videos/Movies: "cinema bars".
// Top bar: title, year, chapter, badges. Middle: one still picture. Bottom bar: seek + controls + pills.
// Light on purpose: the picture and badges come from movie.py once per file (cached), chapters and
// tracks are pushed by mpv, and the only timer runs while this is visible and playing.
Item {
    id: root

    required property string path
    required property MprisPlayer player

    readonly property string helper: Qt.resolvedUrl("movie.py").toString().replace("file://", "")
    property var info: ({})
    property string picture: ""

    readonly property real len: root.player?.length ?? 0
    property bool dragging: false
    property real dragFrac: 0
    readonly property real pos: dragging ? dragFrac * len : root.player?.position ?? 0

    function fmt(secs: real): string {
        const s = Math.max(0, Math.floor(secs));
        const h = Math.floor(s / 3600);
        const m = Math.floor((s % 3600) / 60);
        const ss = String(s % 60).padStart(2, "0");
        return h > 0 ? `${h}:${String(m).padStart(2, "0")}:${ss}` : `${m}:${ss}`;
    }

    function seekTo(secs: real): void {
        const p = root.player;
        if (p?.canSeek && p?.positionSupported)
            p.position = Math.max(0, Math.min(len - 1, secs));
    }

    function load(): void {
        info = {};
        picture = "";
        infoProc.running = false;
        picProc.running = false;
        ipc.socketPath = "";
        sockProc.command = ["python3", "-I", helper, "socket", path];
        sockProc.running = true;
        infoProc.command = ["python3", "-I", helper, "info", path];
        picProc.command = ["python3", "-I", helper, "picture", path];
        infoProc.running = true;
        picProc.running = true;
    }

    onPathChanged: load()
    Component.onCompleted: load()

    Process {
        id: infoProc

        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.info = JSON.parse(text);
                } catch (e) {
                    root.info = {};
                }
            }
        }
    }

    Process {
        id: picProc

        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.picture = JSON.parse(text).picture ?? "";
                } catch (e) {
                    root.picture = "";
                }
            }
        }
    }

    MpvIpc {
        id: ipc
    }

    Process {
        id: sockProc

        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    ipc.socketPath = JSON.parse(text).socket ?? "";
                } catch (e) {
                    ipc.socketPath = "";
                }
            }
        }
    }

    // mpv windows started before ipc-socket.lua existed have no socket: keep looking while shown
    Timer {
        running: root.visible && !ipc.ready && !sockProc.running
        interval: 3000
        repeat: true
        onTriggered: sockProc.running = true
    }

    Timer {
        running: root.visible && (root.player?.isPlaying ?? false)
        interval: 1000
        repeat: true
        triggeredOnStart: true
        onTriggered: root.player?.positionChanged()
    }

    // Small round control: an icon, plus a short label when there is one ("EN", "DTS:X")
    component Pill: StyledRect {
        id: pill

        property string icon
        property string text
        property bool on: false
        signal clicked
        signal rightClicked

        implicitWidth: pillRow.implicitWidth + Tokens.padding.medium * 2
        implicitHeight: pillRow.implicitHeight + Tokens.padding.small * 2
        radius: Tokens.rounding.full
        color: on ? Colours.palette.m3primaryContainer : Colours.palette.m3surfaceContainer

        StateLayer {
            color: pill.on ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurface
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: mouse => mouse.button === Qt.RightButton ? pill.rightClicked() : pill.clicked()
        }

        Row {
            id: pillRow

            anchors.centerIn: parent
            spacing: Tokens.spacing.extraSmall

            MaterialIcon {
                anchors.verticalCenter: parent.verticalCenter
                text: pill.icon
                color: pill.on ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurfaceVariant
            }

            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                visible: text !== ""
                text: pill.text
                font: Tokens.font.label.medium
                color: pill.on ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurface
            }
        }
    }

    StyledClippingRect {
        anchors.fill: parent
        radius: Tokens.rounding.large
        color: Colours.palette.m3surfaceContainerLowest

        // Top bar
        RowLayout {
            id: topBar

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: Tokens.padding.extraLarge
            anchors.rightMargin: Tokens.padding.extraLarge
            height: parent.height * 0.22
            spacing: Tokens.spacing.medium

            StyledText {
                Layout.maximumWidth: topBar.width * 0.5
                text: root.info.title || (root.player?.trackTitle ?? "")
                font: Tokens.font.title.large
                color: Colours.palette.m3onSurface
                elide: Text.ElideRight
            }

            StyledText {
                visible: text !== ""
                text: root.info.year ?? ""
                font: Tokens.font.body.large
                color: Colours.palette.m3onSurfaceVariant
            }

            StyledText {
                Layout.fillWidth: true
                visible: ipc.chapters.length > 1 && ipc.chapter >= 0
                text: {
                    const c = ipc.chapters[ipc.chapter];
                    // "Chapter 01" / "Chapter 1" says nothing the number doesn't
                    const named = c?.title && !/^(chapter|ch\.?)\s*\d+$/i.test(c.title.trim());
                    return c ? `Ch ${ipc.chapter + 1}${named ? " · " + c.title : ""}` : "";
                }
                font: Tokens.font.body.large
                color: Colours.palette.m3tertiary
                elide: Text.ElideRight
            }

            Item {
                Layout.fillWidth: true
                visible: !(ipc.chapters.length > 1 && ipc.chapter >= 0)
            }

            Repeater {
                model: root.info.badges ?? []

                StyledRect {
                    required property string modelData

                    implicitWidth: badge.implicitWidth + Tokens.padding.medium * 2
                    implicitHeight: badge.implicitHeight + Tokens.padding.extraSmall * 2
                    radius: Tokens.rounding.full
                    color: Colours.palette.m3secondaryContainer

                    StyledText {
                        id: badge

                        anchors.centerIn: parent
                        text: parent.modelData
                        font: Tokens.font.label.medium
                        color: Colours.palette.m3onSecondaryContainer
                    }
                }
            }

            // Back to the normal tab: the music player if one is playing, else the default one, else any other
            IconButton {
                readonly property var target: {
                    const others = Players.list.filter(p => p !== root.player);
                    return others.find(p => p.isPlaying) ?? others.find(p => Players.getIdentity(p) === GlobalConfig.services.defaultPlayer) ?? others[0] ?? null;
                }

                visible: target !== null
                type: IconButton.Text
                icon: "queue_music"
                onClicked: Players.manualActive = target
            }
        }

        // The picture, nothing on top of it
        Image {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: topBar.bottom
            anchors.bottom: bottomBar.top
            source: root.picture ? `file://${root.picture}` : ""
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            smooth: true
            sourceSize.width: 960
            opacity: status === Image.Ready ? 1 : 0

            Behavior on opacity {
                Anim {}
            }
        }

        // Bottom bar
        ColumnLayout {
            id: bottomBar

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.leftMargin: Tokens.padding.extraLarge
            anchors.rightMargin: Tokens.padding.extraLarge
            height: parent.height * 0.22
            spacing: 0

            Item {
                Layout.fillHeight: true
            }

            // Seek bar, split at chapters when the file has them
            Item {
                id: seek

                readonly property var segs: {
                    const ch = ipc.chapters;
                    if (ch.length < 2 || root.len <= 0)
                        return [
                            {
                                start: 0,
                                end: root.len || 1
                            }
                        ];
                    return ch.map((c, i) => ({
                                start: c.time,
                                end: i + 1 < ch.length ? ch[i + 1].time : root.len
                            }));
                }
                readonly property real gap: segs.length > 1 ? 3 : 0
                readonly property real total: segs.length ? segs[segs.length - 1].end - segs[0].start : 1

                Layout.fillWidth: true
                implicitHeight: 14

                Row {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: seek.gap

                    Repeater {
                        model: seek.segs

                        Rectangle {
                            id: seg

                            required property var modelData

                            width: Math.max(2, (modelData.end - modelData.start) / seek.total * (seek.width - seek.gap * (seek.segs.length - 1)))
                            height: 4
                            radius: 2
                            color: Qt.alpha(Colours.palette.m3onSurface, 0.22)

                            Rectangle {
                                height: parent.height
                                radius: parent.radius
                                color: Colours.palette.m3primary
                                width: parent.width * Math.max(0, Math.min(1, (root.pos - seg.modelData.start) / Math.max(1, seg.modelData.end - seg.modelData.start)))
                            }
                        }
                    }
                }

                Rectangle {
                    x: Math.max(0, Math.min(seek.width, seek.width * root.pos / Math.max(1, root.len))) - width / 2
                    anchors.verticalCenter: parent.verticalCenter
                    width: 11
                    height: 11
                    radius: 6
                    color: Colours.palette.m3primary
                }

                MouseArea {
                    anchors.fill: parent
                    enabled: (root.player?.canSeek ?? false) && root.len > 0
                    cursorShape: Qt.PointingHandCursor
                    onPressed: mouse => {
                        root.dragFrac = Math.max(0, Math.min(1, mouse.x / width));
                        root.dragging = true;
                    }
                    onPositionChanged: mouse => {
                        if (pressed)
                            root.dragFrac = Math.max(0, Math.min(1, mouse.x / width));
                    }
                    onReleased: {
                        root.seekTo(root.dragFrac * root.len);
                        root.dragging = false;
                    }
                }
            }

            Item {
                Layout.fillWidth: true
                Layout.topMargin: Tokens.spacing.small
                implicitHeight: Math.max(left.implicitHeight, centre.implicitHeight, right.implicitHeight)

                Row {
                    id: left

                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Tokens.spacing.small

                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.fmt(root.pos)
                        font: Tokens.font.label.large
                        color: Colours.palette.m3onSurface
                    }

                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: {
                            const left = (root.len - root.pos) / (root.player?.rate || 1);
                            return `ends ${Qt.formatTime(new Date(Date.now() + left * 1000), "h:mm AP")}`;
                        }
                        font: Tokens.font.label.large
                        color: Colours.palette.m3onSurfaceVariant
                    }
                }

                Row {
                    id: centre

                    anchors.centerIn: parent
                    spacing: Tokens.spacing.small

                    IconButton {
                        anchors.verticalCenter: parent.verticalCenter
                        type: IconButton.Text
                        icon: "replay_10"
                        onClicked: root.seekTo(root.pos - 10)
                    }

                    IconButton {
                        anchors.verticalCenter: parent.verticalCenter
                        type: IconButton.Text
                        icon: root.player?.isPlaying ? "pause" : "play_arrow"
                        font: Tokens.font.icon.large
                        label.color: Colours.palette.m3primary
                        disabled: !(root.player?.canTogglePlaying ?? false)
                        onClicked: root.player?.togglePlaying()
                    }

                    IconButton {
                        anchors.verticalCenter: parent.verticalCenter
                        type: IconButton.Text
                        icon: "forward_10"
                        onClicked: root.seekTo(root.pos + 10)
                    }
                }

                Row {
                    id: right

                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Tokens.spacing.small

                    // Subtitles: only when the file has any. Greyed if mpv can't be reached
                    // (a window opened before ~/.config/mpv/scripts/ipc-socket.lua existed).
                    Pill {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !ipc.ready || ipc.subCount > 0
                        opacity: ipc.ready ? 1 : 0.45
                        icon: ipc.sub ? "closed_caption" : "closed_caption_disabled"
                        text: ipc.sub ? ipc.short(ipc.sub) : ""
                        onClicked: ipc.cycleSub()
                    }

                    // Audio language: only worth a control when there is more than one track
                    Pill {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: ipc.audioCount > 1
                        icon: "record_voice_over"
                        text: ipc.audio ? ipc.short(ipc.audio) : ""
                        onClicked: ipc.cycleAudio()
                    }

                    // Virtual surround (headphones only): click on/off, right-click next flavour
                    Pill {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: ipc.surround === "on" || ipc.surround === "off"
                        on: ipc.surround === "on"
                        icon: on ? "spatial_audio" : "spatial_audio_off"
                        text: on ? ipc.surroundName : ""
                        onClicked: ipc.toggleSurround()
                        onRightClicked: ipc.nextSurround()
                    }

                    OutputPill {
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        leftPadding: Tokens.spacing.extraSmall
                        text: `-${root.fmt(root.len - root.pos)}`
                        font: Tokens.font.label.large
                        color: Colours.palette.m3onSurface
                    }
                }
            }

            Item {
                Layout.fillHeight: true
            }
        }
    }
}
