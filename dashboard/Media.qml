import "media"
import QtQuick
import QtQuick.Layouts
import M3Shapes
import Quickshell
import Quickshell.Services.Mpris
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.services

Item {
    id: root

    required property ScreenState screenState

    implicitWidth: Tokens.sizes.dashboard.mediaTabWidth
    // grows to fit the added volume + output rows in Details
    implicitHeight: Math.max(Tokens.sizes.dashboard.mediaTabHeight, (normal.item?.contentHeight ?? 0) + Tokens.padding.large * 2)

    // Movie mode: mpv playing a file from ~/Videos/Movies (any depth). Everything else keeps the normal tab.
    function moviePathOf(p: MprisPlayer): string {
        if (!p || Players.getIdentity(p).toLowerCase() !== "mpv")
            return "";
        const url = p.metadata?.["xesam:url"] ?? "";
        if (!url.startsWith("file://"))
            return "";
        let path;
        try {
            path = decodeURIComponent(url.slice(7));
        } catch (e) {
            path = url.slice(7);
        }
        return path.startsWith(`${Quickshell.env("HOME")}/Videos/Movies/`) ? path : "";
    }

    // The active player, or an mpv movie that is playing while the active one (e.g. an idle browser tab) is not.
    // A player picked by hand (selector or the card's switch button) always wins.
    readonly property MprisPlayer moviePlayer: {
        const a = Players.active;
        if (moviePathOf(a))
            return a;
        if (Players.manualActive || a?.isPlaying)
            return null;
        return Players.list.find(p => p.isPlaying && moviePathOf(p)) ?? null;
    }
    readonly property string moviePath: moviePathOf(moviePlayer)

    // Movie paused and music starts somewhere else: follow the music
    readonly property MprisPlayer otherPlaying: Players.list.find(p => p.isPlaying && !moviePathOf(p)) ?? null
    onOtherPlayingChanged: {
        if (otherPlaying && moviePlayer && !moviePlayer.isPlaying)
            Players.manualActive = otherPlaying;
    }

    // ...and back: the movie plays again while nothing else does
    readonly property MprisPlayer playingMovie: Players.list.find(p => p.isPlaying && moviePathOf(p)) ?? null
    onPlayingMovieChanged: {
        if (playingMovie && !(Players.active?.isPlaying ?? false))
            Players.manualActive = playingMovie;
    }

    // Blurred cover art behind the tab: the cover's own colours, the theme stays as it is
    StyledClippingRect {
        anchors.fill: parent
        radius: Tokens.rounding.large
        opacity: Players.active && !root.moviePath && art.status === Image.Ready ? 0.35 : 0

        Behavior on opacity {
            Anim {}
        }

        // Blur for free: decode the cover tiny and let smooth scaling stretch it.
        // A MultiEffect blur here cost ~45% CPU (it reruns every frame with the visualiser).
        Image {
            id: art

            anchors.fill: parent
            source: Players.getArtUrl(Players.active)
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            smooth: true
            sourceSize.width: 24
        }
    }

    BackgroundShapes {
        anchors.fill: parent
        visible: !root.moviePath
    }

    Loader {
        id: normal

        anchors.fill: parent
        active: !root.moviePath

        sourceComponent: RowLayout {
            readonly property real contentHeight: content.item?.implicitHeight ?? 0

            anchors.fill: parent
            anchors.margins: Tokens.padding.large
            spacing: Tokens.spacing.extraLarge

            CoverVisualiser {
                Layout.fillHeight: true
                implicitWidth: Tokens.sizes.dashboard.mediaSectionWidth
            }

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                state: Players.active ? "" : "noMedia"

                states: State {
                    name: "noMedia"

                    PropertyChanges {
                        noMedia.opacity: 1
                        content.opacity: 0
                    }
                }

                transitions: [
                    Transition {
                        from: ""

                        SequentialAnimation {
                            Anim {
                                target: content
                                property: "opacity"
                                type: Anim.DefaultEffects
                            }
                            Anim {
                                target: noMedia
                                property: "opacity"
                                type: Anim.SlowEffects
                            }
                        }
                    },
                    Transition {
                        to: ""

                        SequentialAnimation {
                            Anim {
                                target: noMedia
                                property: "opacity"
                                type: Anim.DefaultEffects
                            }
                            Anim {
                                target: content
                                property: "opacity"
                                type: Anim.SlowEffects
                            }
                        }
                    }
                ]

                Loader {
                    id: noMedia

                    anchors.centerIn: parent
                    anchors.horizontalCenterOffset: -Tokens.padding.extraLarge * 2
                    asynchronous: true
                    active: opacity > 0
                    opacity: 0

                    sourceComponent: ColumnLayout {
                        spacing: Tokens.spacing.small

                        MaterialShape {
                            Layout.topMargin: (pathBounds().height - implicitSize) / 2
                            Layout.bottomMargin: (pathBounds().height - implicitSize) / 2 + Tokens.spacing.small
                            Layout.alignment: Qt.AlignHCenter
                            color: Colours.palette.m3primaryContainer
                            implicitSize: icon.implicitHeight + Tokens.padding.extraLarge * 2
                            shape: MaterialShape.ClamShell

                            Behavior on color {
                                CAnim {}
                            }

                            MaterialIcon {
                                id: icon

                                anchors.centerIn: parent
                                text: "queue_music"
                                fontStyle: Tokens.font.icon.builders.large.scale(2).build()
                                color: Colours.palette.m3onPrimaryContainer
                            }
                        }

                        StyledText {
                            Layout.alignment: Qt.AlignHCenter
                            text: Tr.tr("Nothing playing")
                            font: Tokens.font.headline.medium
                        }

                        StyledText {
                            text: Tr.tr("Play something for it to show up here!")
                            color: Colours.palette.m3onSurfaceVariant
                            font: Tokens.font.body.large
                        }
                    }
                }

                Loader {
                    id: content

                    anchors.fill: parent
                    asynchronous: true
                    active: opacity > 0

                    sourceComponent: RowLayout {
                        spacing: Tokens.spacing.extraLarge

                        Details {
                            Layout.fillWidth: true
                        }

                        LyricsAndSelector {
                            Layout.fillHeight: true
                            movie: Players.list.find(p => root.moviePathOf(p)) ?? null
                            implicitWidth: Tokens.sizes.dashboard.mediaSectionWidth
                        }
                    }
                }
            }
        }
    }

    Loader {
        anchors.fill: parent
        active: root.moviePath !== ""

        sourceComponent: MovieMode {
            path: root.moviePath
            player: root.moviePlayer
        }
    }

    ContinueWatching {
        anchors.fill: parent
        // no player, or only stopped ones (a browser stays listed after its video ends)
        wanted: !Players.list.some(p => p.playbackState !== MprisPlaybackState.Stopped) && root.visible
    }
}
