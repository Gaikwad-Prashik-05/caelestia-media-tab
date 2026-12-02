-- One IPC socket per mpv window (~/.cache/mpv-ipc/<pid>.sock), so the dashboard movie card
-- talks to the window that is playing the movie, not whichever mpv started last.
local utils = require "mp.utils"
local dir = mp.command_native({ "expand-path", "~/.cache/mpv-ipc" })
mp.command_native({ name = "subprocess", args = { "mkdir", "-p", dir }, playback_only = false })
mp.set_property("input-ipc-server", dir .. "/" .. utils.getpid() .. ".sock")
