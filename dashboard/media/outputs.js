.pragma library

// `pactl -f json list sinks` -> one entry per usable output (Speakers / Headphones jack / Bluetooth / HDMI / USB DAC).
// Shared by the output chips in Details.qml and the movie card's output pill.
function parseSinks(text, defaultSink) {
    let sinks = [];
    try {
        sinks = JSON.parse(text);
    } catch (e) {}
    // no Array.flatMap in this Qt's JS engine, hence reduce + concat
    // easyeffects and the virtual surround sinks (effect_input.*) are processing stages, not places to pick
    return sinks.filter(s => !s.name.includes("easyeffects") && !s.name.startsWith("effect_input.")).reduce((all, s) => {
        const bt = s.name.startsWith("bluez");
        const hdmi = s.name.includes("hdmi");
        const usb = s.name.startsWith("alsa_output.usb");
        const ports = s.ports.filter(p => p.availability !== "not available");
        // HDMI with nothing plugged in: hide instead of showing a dead entry
        if (hdmi && s.ports.length && !ports.length)
            return all;
        return all.concat((ports.length ? ports : [{
                    name: "",
                    description: s.description
                }]).map(p => ({
                    sink: s.name,
                    port: p.name,
                    label: bt || hdmi || usb ? s.description : p.description,
                    icon: bt ? "bluetooth" : hdmi ? "tv" : usb || p.name.includes("headphones") ? "headphones" : "speaker",
                    active: s.name === defaultSink && (!p.name || p.name === s.active_port)
                })));
    }, []);
}

// Same command the output chips use: default sink, then the port if there is one.
function selectCommand(entry) {
    return ["sh", "-c", 'pactl set-default-sink "$1" && { [ -z "$2" ] || pactl set-sink-port "$1" "$2"; }', "sh", entry.sink, entry.port];
}
