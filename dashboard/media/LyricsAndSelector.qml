import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services

Item {
    id: root

    // an open mpv movie, set by Media.qml; shows a button to jump to its card
    property MprisPlayer movie: null
    // no movie open: the last unfinished one (movie.py resume), for a resume button instead
    property string resumePath: ""
    readonly property bool showMovieBtn: movie !== null || resumePath !== ""

    function findResume(): void {
        if (movie || !visible)
            return;
        resume.running = false;
        resume.running = true;
    }

    onMovieChanged: findResume()
    onVisibleChanged: findResume()
    Component.onCompleted: findResume()

    Process {
        id: resume

        command: ["python3", "-I", Qt.resolvedUrl("movie.py").toString().replace("file://", ""), "resume"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.resumePath = JSON.parse(text).path ?? "";
                } catch (e) {
                    root.resumePath = "";
                }
            }
        }
    }

    ColumnLayout {
        id: layout

        anchors.fill: parent
        anchors.leftMargin: Tokens.padding.medium
        spacing: Tokens.spacing.medium

        RowLayout {
            Layout.bottomMargin: -Tokens.spacing.medium
            spacing: Tokens.spacing.medium
            z: 1

            MaterialIcon {
                Layout.topMargin: Math.round(fontInfo.pointSize * 0.12)
                text: "lyrics"
                fontStyle: Tokens.font.icon.medium
            }

            StyledText {
                Layout.fillWidth: true
                text: Tr.tr("Lyrics")
                font: Tokens.font.title.medium
            }

            LyricsInfo {}
        }

        LyricList {
            Layout.fillWidth: true
            Layout.fillHeight: true
        }

        RowLayout {
            Layout.alignment: Qt.AlignHCenter
            spacing: Tokens.spacing.small

            SplitButton {
                type: SplitButton.Tonal
                disabled: !Players.list.length
                active: menuItems.find(m => m.modelData === Players.active) ?? menuItems[0] ?? null
                menu.onItemSelected: item => Players.manualActive = (item as PlayerItem).modelData

                menuItems: playerList.instances
                fallbackIcon: "music_off"
                fallbackText: Tr.trCtx("No players", "no media players active")

                minLeftWidth: layout.width - expandBtn.implicitWidth - spacing - (root.showMovieBtn ? movieBtn.implicitWidth + Tokens.spacing.small : 0)
                label.Layout.maximumWidth: minLeftWidth - iconLabel.implicitWidth - textRow.spacing - textRow.anchors.horizontalCenterOffset / 2 - horizontalPadding * 2
                label.elide: Text.ElideRight

                stateLayer.disabled: true
                menuOnTop: true

                Variants {
                    id: playerList

                    model: Players.list

                    PlayerItem {}
                }
            }

            IconButton {
                id: movieBtn

                visible: root.showMovieBtn
                type: IconButton.Text
                icon: root.movie ? "movie" : "resume"
                // mpv picks up the saved position on its own
                onClicked: root.movie ? Players.manualActive = root.movie : Quickshell.execDetached(["mpv", root.resumePath])
            }
        }
    }

    component PlayerItem: MenuItem {
        required property MprisPlayer modelData

        icon: modelData === Players.active ? "check" : ""
        text: Players.getIdentity(modelData)
        activeIcon: modelData.dbusName.includes("kdeconnect") ? "mobile" : "animated_images"
    }
}
