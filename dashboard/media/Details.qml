import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import Caelestia.Components
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services
import "outputs.js" as Outputs

ColumnLayout {
    id: root

    readonly property bool hasUnknownLength: (Players.active?.length ?? 0) > 2147483647

    function lengthStr(length: int): string {
        if (length < 0)
            return "-1:-1";

        const hours = Math.floor(length / 3600);
        const mins = Math.floor((length % 3600) / 60);
        const secs = Math.floor(length % 60).toString().padStart(2, "0");

        if (hours > 0)
            return `${hours}:${mins.toString().padStart(2, "0")}:${secs}`;
        return `${mins}:${secs}`;
    }

    spacing: Tokens.spacing.extraSmall

    Timer {
        running: Players.active?.isPlaying ?? false
        interval: GlobalConfig.dashboard.mediaUpdateInterval
        triggeredOnStart: true
        repeat: true
        onTriggered: Players.active?.positionChanged()
    }

    StyledText {
        Layout.fillWidth: true
        text: Players.active?.trackTitle ?? ""
        font: Tokens.font.title.large
        elide: Text.ElideRight
        animate: true
    }

    StyledText {
        Layout.fillWidth: true
        text: Players.active?.trackArtist || Tr.tr("Unknown artist")
        color: Colours.palette.m3onSurfaceVariant
        font: Tokens.font.title.medium
        elide: Text.ElideRight
        animate: true
    }

    StyledText {
        Layout.fillWidth: true
        text: Players.active?.trackAlbum || Tr.tr("Unknown album")
        color: Colours.palette.m3secondary
        font: Tokens.font.title.medium
        elide: Text.ElideRight
        animate: true
    }

    // Quality badge for local files: ffprobe the file the player reports (browsers/streams have no file, so no badge)
    StyledRect {
        id: quality

        property string label: ""
        readonly property string url: Players.active?.metadata?.["xesam:url"] ?? ""

        // ffprobe JSON -> "Lossless · FLAC 16-bit / 44.1 kHz" etc. "Hi-Res" alone: the longer "Hi-Res Lossless" pushed the lyrics off the card
        function describe(j) {
            const s = j.streams?.[0];
            if (!s)
                return "";
            const c = s.codec_name;
            const khz = (+s.sample_rate / 1000) + " kHz";
            const bits = +(s.bits_per_raw_sample || s.bits_per_sample) || 0;
            const names = { flac: "FLAC", alac: "ALAC", wavpack: "WavPack", ape: "APE", ac3: "AC3", eac3: "E-AC3", truehd: "TrueHD", aac: "AAC", mp3: "MP3", opus: "Opus", vorbis: "Vorbis" };
            const name = c.startsWith("pcm_") ? "WAV" : names[c] ?? c.toUpperCase();
            if (c.startsWith("pcm_") || ["flac", "alac", "wavpack", "ape", "tta"].includes(c)) {
                const hires = bits > 16 || +s.sample_rate > 48000;
                return `${hires ? "Hi-Res" : "Lossless"} · ${name} ${bits ? bits + "-bit / " : ""}${khz}`;
            }
            if (["ac3", "eac3", "truehd"].includes(c))
                return `Dolby · ${name} ${({ 2: "2.0", 6: "5.1", 8: "7.1" })[s.channels] ?? s.channels + "ch"}`;
            const kbps = Math.round(+(s.bit_rate || j.format?.bit_rate) / 1000);
            return kbps ? `${name} · ${kbps} kbps` : name;
        }

        onUrlChanged: {
            probe.running = false;
            label = "";
            if (!url.startsWith("file://"))
                return;
            let path;
            try {
                path = decodeURIComponent(url.slice(7));
            } catch (e) {
                path = url.slice(7); // a literal % in the name isn't encoded by every player
            }
            probe.command = ["ffprobe", "-v", "error", "-select_streams", "a:0", "-show_entries", "stream=codec_name,sample_rate,bits_per_raw_sample,bits_per_sample,channels,bit_rate:format=bit_rate", "-of", "json", path];
            probe.running = true;
        }
        Component.onCompleted: urlChanged()

        Layout.topMargin: Tokens.spacing.medium
        visible: label !== ""
        implicitWidth: qualityRow.implicitWidth + Tokens.padding.medium * 2
        implicitHeight: qualityRow.implicitHeight + Tokens.padding.small * 2
        radius: Tokens.rounding.full
        color: Colours.palette.m3secondaryContainer

        Process {
            id: probe

            stdout: StdioCollector {
                onStreamFinished: {
                    try {
                        quality.label = quality.describe(JSON.parse(text));
                    } catch (e) {
                        quality.label = "";
                    }
                }
            }
        }

        Row {
            id: qualityRow

            anchors.centerIn: parent
            spacing: Tokens.spacing.extraSmall

            MaterialIcon {
                anchors.verticalCenter: parent.verticalCenter
                text: quality.label.startsWith("Dolby") ? "surround_sound" : "graphic_eq"
                color: Colours.palette.m3onSecondaryContainer
            }

            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                text: quality.label
                font: Tokens.font.body.small
                color: Colours.palette.m3onSecondaryContainer
            }
        }
    }

    RowLayout {
        Layout.topMargin: Tokens.spacing.large
        Layout.fillWidth: true
        spacing: Tokens.spacing.small

        TextMetrics {
            id: timeMetrics

            text: Players.active ? root.lengthStr(Math.max(Players.active.position, root.hasUnknownLength ? 0 : Players.active.length)).replace(/[1-9]/g, "0") : "00:00"
            font: Tokens.font.label.medium
        }

        StyledText {
            id: positionLabel

            Layout.preferredWidth: timeMetrics.width
            text: root.lengthStr(Players.active?.position ?? -1)
            color: Colours.palette.m3onSurfaceVariant
            font: timeMetrics.font
            horizontalAlignment: Text.AlignHCenter
        }

        StyledSlider {
            id: positionSlider

            Layout.fillWidth: true
            value: Players.active ? Players.active.position / (Players.active.length || 1) : 0
            enabled: (Players.active?.canSeek ?? false) && !root.hasUnknownLength
            wavy: true
            animateWave: Players.active?.isPlaying ?? false
            waveFrequency: 5
            waveDuration: 2000
            interactionOnMove: false
            onInteraction: value => {
                const active = Players.active;
                if (active?.canSeek && active?.positionSupported)
                    active.position = value * active.length;
            }

            Binding {
                target: positionLabel
                property: "text"
                value: root.lengthStr(positionSlider.pos * (Players.active?.length ?? 0))
                when: positionSlider.dragging
            }
        }

        StyledText {
            Layout.preferredWidth: timeMetrics.width
            text: root.hasUnknownLength ? "--:--" : root.lengthStr(Players.active?.length ?? -1)
            color: Colours.palette.m3onSurfaceVariant
            font: timeMetrics.font
            horizontalAlignment: Text.AlignHCenter
        }
    }

    ButtonRow {
        Layout.topMargin: Tokens.spacing.medium
        Layout.fillWidth: true
        spacing: Tokens.spacing.extraSmall

        IconButton {
            type: IconButton.Tonal
            icon: "shuffle"
            isRound: true
            shapeMorph: true
            checked: Players.active?.shuffle ?? false
            font: Tokens.font.icon.builders.medium.weight(Font.Medium).build()
            disabled: !Players.active?.shuffleSupported
            onClicked: Players.active.shuffle = !Players.active?.shuffle
            implicitWidth: Math.round(implicitHeight * 0.9)
        }

        IconButton {
            id: previousBtn

            type: IconButton.Tonal
            icon: "skip_previous"
            isRound: true
            shapeMorph: true
            font: Tokens.font.icon.large
            disabled: !Players.active?.canGoPrevious
            onClicked: Players.active?.previous()
        }

        IconButton {
            id: playPauseBtn

            icon: Players.active?.isPlaying ? "pause" : "play_arrow"
            isRound: true
            shapeMorph: true
            fillWidth: true
            checked: Players.active?.isPlaying ?? false
            font: Tokens.font.icon.large
            disabled: !Players.active?.canTogglePlaying
            onClicked: Players.active?.togglePlaying()
        }

        IconButton {
            id: nextBtn

            type: IconButton.Tonal
            icon: "skip_next"
            isRound: true
            shapeMorph: true
            font: Tokens.font.icon.large
            disabled: !Players.active?.canGoNext
            onClicked: Players.active?.next()
        }

        IconButton {
            type: IconButton.Tonal
            icon: Players.active?.loopState === MprisLoopState.Track ? "repeat_one" : "repeat"
            isRound: true
            shapeMorph: true
            checked: Players.active?.loopState === MprisLoopState.Track || Players.active?.loopState === MprisLoopState.Playlist
            font: Tokens.font.icon.builders.medium.weight(Font.Medium).build()
            disabled: !Players.active?.loopSupported
            onClicked: {
                const state = Players.active.loopState;
                if (state === MprisLoopState.None)
                    Players.active.loopState = MprisLoopState.Track;
                else if (state === MprisLoopState.Track)
                    Players.active.loopState = MprisLoopState.Playlist;
                else
                    Players.active.loopState = MprisLoopState.None;
            }
            implicitWidth: Math.round(implicitHeight * 0.9)
        }
    }

    // Volume of this player only (system volume stays as it is)
    RowLayout {
        Layout.topMargin: Tokens.spacing.large
        Layout.fillWidth: true
        spacing: Tokens.spacing.small
        visible: Players.active?.volumeSupported ?? false

        MaterialIcon {
            text: (Players.active?.volume ?? 0) > 0 ? "volume_up" : "volume_off"
            color: Colours.palette.m3onSurfaceVariant
        }

        StyledSlider {
            Layout.fillWidth: true
            value: Players.active?.volume ?? 0
            enabled: Players.active?.canControl ?? false
            onInteraction: value => Players.active.volume = value
        }
    }

    // Where the sound goes: one chip per output (Speakers / Headphones jack / Bluetooth / HDMI).
    // Ports come from pactl since Pipewire nodes here don't expose them.
    Flow {
        id: outputs

        property var list: []

        Layout.topMargin: Tokens.spacing.small
        Layout.fillWidth: true
        spacing: Tokens.spacing.small

        Process {
            id: outputPoll

            command: ["pactl", "-f", "json", "list", "sinks"]
            stdout: StdioCollector {
                onStreamFinished: outputs.list = Outputs.parseSinks(text, Audio.sink?.name ?? "")
            }
        }

        Timer {
            running: root.visible
            interval: 2000
            repeat: true
            triggeredOnStart: true
            onTriggered: outputPoll.running = true
        }

        Repeater {
            model: outputs.list

            StyledRect {
                id: chip

                required property var modelData

                implicitWidth: chipRow.implicitWidth + Tokens.padding.medium * 2
                implicitHeight: chipRow.implicitHeight + Tokens.padding.small * 2
                radius: Tokens.rounding.full
                color: modelData.active ? Colours.palette.m3secondaryContainer : Colours.tPalette.m3surfaceContainer

                StateLayer {
                    color: chip.modelData.active ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurface
                    onClicked: {
                        Quickshell.execDetached(Outputs.selectCommand(chip.modelData));
                        outputPoll.running = true;
                    }
                }

                Row {
                    id: chipRow

                    anchors.centerIn: parent
                    spacing: Tokens.spacing.extraSmall

                    MaterialIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        text: chip.modelData.icon
                        color: chip.modelData.active ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurfaceVariant
                    }

                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: chip.modelData.label
                        font: Tokens.font.body.small
                        color: chip.modelData.active ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurface
                    }
                }
            }
        }
    }
}
