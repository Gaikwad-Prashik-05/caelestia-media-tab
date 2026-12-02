-- Virtual surround for movies on headphones.
-- A file under ~/Videos/Movies, played while the default output is your headphones, goes to a
-- "Virtual Surround" sink (PipeWire filter-chain, ~/.config/pipewire/filter-chain.conf.d/virtual-surround.conf)
-- with the full 5.1/7.1 audio. Anything else, or another output, plays normally.
-- For the dashboard movie card:
--   user-data/surround       "on" | "off" | "unavailable" ("" when not a movie)
--   user-data/surround-name  short name of the flavour, e.g. "DTS:X"
--   script-message surround toggle   on/off, remembered in ~/.config/mpv/surround-off
--   script-message surround next     next flavour, remembered in ~/.config/mpv/surround-flavour
local utils = require "mp.utils"

local HOME = os.getenv("HOME")
local MOVIES = HOME .. "/Videos/Movies/"
-- start of your headphone sink name, from `pactl list short sinks` (same one as in virtual-surround.conf)
local HEADPHONES = "YOUR_HEADPHONE_SINK"
local OFF_FILE = HOME .. "/.config/mpv/surround-off"
local FLAVOUR_FILE = HOME .. "/.config/mpv/surround-flavour"
local SINK_PREFIX = "pipewire/effect_input.virtual-surround."
local DEFAULT_FLAVOUR = "dtshx" -- rated the best synthetic profile on Head-Fi; the others stay one right-click away
local SHORT = { dtshx = "DTS:X", atmos = "Atmos", ["dolby-headphone"] = "Dolby HP" }
local CONF_VOLUME, MOVIE_VOLUME = 70, 100 -- mpv.conf's 70 suits music; movies are mixed quieter (dialogue sits low)

local timer = nil
local touched = false -- only undo audio-device if this script set it

local function exists(path)
    return utils.file_info(path) ~= nil
end

local function read(path)
    local f = io.open(path)
    if not f then
        return nil
    end
    local s = f:read("*l")
    f:close()
    return s
end

local function write(path, text)
    local f = io.open(path, "w")
    if f then
        f:write(text .. "\n")
        f:close()
    end
end

local function is_movie()
    local path = mp.get_property("path")
    if not path or path:find("^%a+://") then
        return false
    end
    if not path:find("^/") then
        path = utils.join_path(mp.get_property("working-directory") or "", path)
    end
    return path:sub(1, #MOVIES) == MOVIES
end

local function default_sink()
    local r = mp.command_native({ name = "subprocess", args = { "pactl", "get-default-sink" },
        capture_stdout = true, playback_only = false })
    return (r.stdout or ""):gsub("%s+$", "")
end

-- installed flavours, in the order of the PipeWire config
local function flavours()
    local list = {}
    for _, d in ipairs(mp.get_property_native("audio-device-list") or {}) do
        if d.name:sub(1, #SINK_PREFIX) == SINK_PREFIX then
            list[#list + 1] = d.name:sub(#SINK_PREFIX + 1)
        end
    end
    return list
end

local function chosen()
    local list = flavours()
    local want = read(FLAVOUR_FILE) or DEFAULT_FLAVOUR
    for _, f in ipairs(list) do
        if f == want then
            return f, list
        end
    end
    return list[1], list
end

local function apply(device, channels)
    if mp.get_property("audio-device") ~= device then
        mp.set_property("audio-channels", channels) -- before the device, so the new output opens with it
        mp.set_property("audio-device", device)
    end
end

local function update()
    if not is_movie() then
        mp.set_property("user-data/surround", "")
        return
    end
    local flavour = chosen()
    mp.set_property("user-data/surround-name", flavour and (SHORT[flavour] or flavour) or "")
    local state
    if not flavour or default_sink():sub(1, #HEADPHONES) ~= HEADPHONES then
        state = "unavailable"
    elseif exists(OFF_FILE) then
        state = "off"
    else
        state = "on"
    end
    if state == "on" then
        apply(SINK_PREFIX .. flavour, "7.1,5.1,stereo")
        touched = true
    elseif touched then
        apply("auto", "auto-safe")
    end
    mp.set_property("user-data/surround", state)
end

mp.register_event("file-loaded", function()
    if timer then
        timer:kill()
        timer = nil
    end
    if is_movie() then
        -- a resumed movie brings its own saved volume; only lift the plain music default
        if mp.get_property_number("volume") == CONF_VOLUME then
            mp.set_property_number("volume", MOVIE_VOLUME)
        end
        timer = mp.add_periodic_timer(5, update) -- follows output changes (headphones unplugged, speakers picked)
    end
    update()
end)

mp.register_script_message("surround", function(cmd)
    if cmd == "toggle" then
        if exists(OFF_FILE) then
            os.remove(OFF_FILE)
        else
            write(OFF_FILE, "surround turned off from the dashboard")
        end
    elseif cmd == "next" then
        local current, list = chosen()
        for i, f in ipairs(list) do
            if f == current then
                write(FLAVOUR_FILE, list[i % #list + 1])
            end
        end
        os.remove(OFF_FILE) -- picking a flavour means wanting to hear it
    end
    update()
end)
