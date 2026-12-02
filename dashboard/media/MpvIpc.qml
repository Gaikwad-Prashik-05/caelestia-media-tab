import QtQuick
import Quickshell
import Quickshell.Io

// One mpv window's JSON socket (~/.cache/mpv-ipc/<pid>.sock, made by ~/.config/mpv/scripts/ipc-socket.lua):
// chapters and current subtitle/audio tracks, pushed by mpv through observe_property, so nothing is polled.
Item {
    id: root

    // which socket: found by `movie.py socket <path>` in MovieMode
    property string socketPath: ""

    readonly property bool ready: socket.connected
    property var chapters: [] // [{ title, time }]
    property int chapter: -1
    property var sub: null
    property var audio: null
    // set by ~/.config/mpv/scripts/surround.lua: "on" | "off" | "unavailable" | ""
    property string surround: ""
    property string surroundName: "" // flavour name while several are installed
    property int subCount: 0
    property int audioCount: 0

    readonly property var langs: ({
            eng: "English",
            en: "English",
            hin: "Hindi",
            hi: "Hindi",
            jpn: "Japanese",
            ja: "Japanese",
            tam: "Tamil",
            tel: "Telugu",
            mar: "Marathi",
            spa: "Spanish",
            fre: "French",
            fra: "French",
            ger: "German",
            deu: "German",
            kor: "Korean",
            chi: "Chinese",
            zho: "Chinese"
        })

    function langName(track: var): string {
        const lang = (track.lang ?? "").toLowerCase();
        return langs[lang] ?? track.title ?? (lang ? lang.toUpperCase() : "On");
    }

    // "EN", "HI", "JA": two letters fit a pill
    function short(track: var): string {
        return langName(track).slice(0, 2).toUpperCase();
    }

    function nextSurround(): void {
        send(["script-message", "surround", "next"]);
    }

    function send(cmd: var): void {
        if (socket.connected) {
            socket.write(JSON.stringify({
                command: cmd
            }) + "\n");
            socket.flush();
        }
    }

    function cycleSub(): void {
        send(["cycle", "sub"]);
    }

    function cycleAudio(): void {
        send(["cycle", "audio"]);
    }

    function toggleSurround(): void {
        send(["script-message", "surround", "toggle"]);
    }

    function seekChapter(index: int): void {
        send(["set_property", "chapter", index]);
    }

    Socket {
        id: socket

        path: root.socketPath
        connected: root.socketPath !== ""

        onConnectedChanged: {
            if (connected) {
                ["chapter-list", "chapter", "current-tracks/sub", "current-tracks/audio", "user-data/surround", "user-data/surround-name", "track-list"].forEach((p, i) => root.send(["observe_property", i + 1, p]));
            } else {
                root.chapters = [];
                root.chapter = -1;
                root.sub = null;
                root.audio = null;
                root.surround = "";
                root.surroundName = "";
                root.subCount = 0;
                root.audioCount = 0;
            }
        }

        parser: SplitParser {
            onRead: line => {
                let msg;
                try {
                    msg = JSON.parse(line);
                } catch (e) {
                    return;
                }
                if (msg.event !== "property-change")
                    return;
                if (msg.name === "chapter-list")
                    root.chapters = (msg.data ?? []).map(c => ({
                                title: c.title ?? "",
                                time: c.time
                            }));
                else if (msg.name === "chapter")
                    root.chapter = msg.data ?? -1;
                else if (msg.name === "current-tracks/sub")
                    root.sub = msg.data ?? null;
                else if (msg.name === "current-tracks/audio")
                    root.audio = msg.data ?? null;
                else if (msg.name === "user-data/surround")
                    root.surround = msg.data ?? "";
                else if (msg.name === "user-data/surround-name")
                    root.surroundName = msg.data ?? "";
                else if (msg.name === "track-list") {
                    const tracks = msg.data ?? [];
                    root.subCount = tracks.filter(t => t.type === "sub").length;
                    root.audioCount = tracks.filter(t => t.type === "audio").length;
                }
            }
        }
    }
}
