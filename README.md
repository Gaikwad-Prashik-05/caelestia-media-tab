# caelestia-media-tab

A reworked Media tab for the [Caelestia](https://github.com/caelestia-dots/shell) dashboard. Music looks like the normal tab with a few extras. When mpv plays a movie, the tab turns into a movie card. When nothing is playing, it offers to resume the last movie you didn't finish.

Tested on caelestia-shell 2.5.0 with Hyprland.

![Music card](screenshots/music.png)
![Movie card](screenshots/movie.png)
![Continue watching](screenshots/resume.png)

## What you get

### Music

- Volume slider for the player and buttons to switch output (speakers, headphone jack, Bluetooth, USB DAC, HDMI when plugged in)
- Quality badge for local files, e.g. `Lossless · FLAC 16-bit / 44.1 kHz` or `Hi-Res · FLAC 24-bit / 96 kHz`
- Synced lyrics fill in line by line as the song plays
- Film button next to the player picker: jumps to the movie if one is open, otherwise resumes the last movie you didn't finish

### Movies

This kicks in when mpv plays anything under `~/Videos/Movies`.

- Top bar: title, year, chapter, resolution and audio channels (`1080p`, `7.1`)
- A wide picture from the movie: `fanart.jpg` / `backdrop.jpg` next to the file if you have one, otherwise a frame from the film
- Seek bar split at chapters, time left and when it ends
- Small buttons for subtitles, audio track, surround and output
- Music button to go back to your music player

Series and anime in other folders are left alone on purpose.

### Continue watching

- When nothing is playing or paused, the tab shows the newest movie you stopped partway through, how much is left, and a Resume button. Movies you stopped in the last 2 minutes count as watched and don't show up

## Needs

- caelestia-shell (the AUR package, installed to `/etc/xdg/quickshell/caelestia`)
- `mpv` and `mpv-mpris` (so mpv shows up in the dashboard)
- `ffmpeg` (ffprobe for the badges, ffmpeg for the movie frame)
- `python3`
- `pactl` (comes with `pipewire-pulse` or `libpulse`)

```sh
sudo pacman -S mpv mpv-mpris ffmpeg python libpulse
```

## Install

```sh
git clone https://github.com/Gaikwad-Prashik-05/caelestia-media-tab
cd caelestia-media-tab
./install.sh
qs kill -c caelestia; qs -c caelestia -n -d
```

The script does the steps below. If it replaces a file you already had, the old one stays next to it as `<name>.bak-<date>`. Running it again is safe.

### By hand

1. Make your own copy of the shell. Skip this if you already have `~/.config/quickshell/caelestia`.

   ```sh
   mkdir -p ~/.config/quickshell
   cp -r /etc/xdg/quickshell/caelestia ~/.config/quickshell/
   ```

   Your copy won't update with the package anymore. After a caelestia-shell update, copy it again and redo step 2.

2. Drop in the files:

   ```sh
   cd caelestia-media-tab
   D=~/.config/quickshell/caelestia/modules/dashboard
   cp dashboard/Media.qml "$D/"
   cp dashboard/media/* "$D/media/"
   ```

3. mpv: add the IPC script and two lines to `mpv.conf`. The movie card talks to mpv through the script, and the two lines let Continue watching find your movie.

   ```sh
   mkdir -p ~/.config/mpv/scripts
   cp mpv/scripts/ipc-socket.lua ~/.config/mpv/scripts/
   printf 'save-position-on-quit\nwrite-filename-in-watch-later-config\n' >> ~/.config/mpv/mpv.conf
   ```

4. Restart the shell:

   ```sh
   qs kill -c caelestia
   qs -c caelestia -n -d
   ```

Put movies in `~/Videos/Movies`, one folder each is fine. Names like `Some Film (2019).mkv` or `Some.Film.2019.1080p.BluRay.mkv` both come out as "Some Film 2019".

An mpv window that was already open before step 3 won't have the script. Quit it with `q` and open the movie again.

## Optional: virtual surround on headphones

5.1 and 7.1 movies get turned into 3D sound for headphones using HeSuVi profiles. There are three flavours: DTS Headphone:X (default), Dolby Atmos and Dolby Headphone. The LFE (rumble) channel gets +10 dB, which is the level films are mixed for. PipeWire's stock HeSuVi config plays it 10 dB lower.

It only kicks in for files in `~/Videos/Movies`, and only when your headphones are the default output. Music and everything else play as normal.

1. Get the HeSuVi profiles. They aren't included here, so download the HeSuVi installer from [SourceForge](https://sourceforge.net/projects/hesuvi/), unpack it with `7z x HeSuVi_*.exe`, and copy three files from its `hrir` folder (the 48 kHz ones, not `hrir/44`):

   ```sh
   mkdir -p ~/.local/share/hesuvi
   cp hrir/dtshx.wav hrir/atmos.wav ~/.local/share/hesuvi/
   cp hrir/dh.wav ~/.local/share/hesuvi/dolby-headphone.wav
   ```

2. Find your headphone output name:

   ```sh
   pactl list short sinks
   ```

   It looks like `alsa_output.usb-Some_DAC-00.analog-stereo`.

3. Run the script with your sink name:

   ```sh
   ./install.sh --surround alsa_output.usb-Some_DAC-00.analog-stereo
   ```

   Or by hand:

   ```sh
   sudo pacman -S lsp-plugins-lv2
   mkdir -p ~/.config/pipewire/filter-chain.conf.d
   sed -e "s|YOUR_USER|$USER|g" -e "s|YOUR_HEADPHONE_SINK|<your sink name>|g" \
       pipewire/virtual-surround.conf > ~/.config/pipewire/filter-chain.conf.d/virtual-surround.conf
   sed "s|YOUR_HEADPHONE_SINK|<your sink name>|" mpv/scripts/surround.lua > ~/.config/mpv/scripts/surround.lua
   systemctl --user enable --now filter-chain
   ```

In the movie card, click the surround button to turn it on or off, and right-click it to switch flavour. Both choices are remembered.

To remove it: `systemctl --user disable --now filter-chain`, then delete the two files.

## Tests

The movie helper has tests:

```sh
cd dashboard/media
python3 -m unittest test_movie -v
```

## Credits

Built on top of [Caelestia shell](https://github.com/caelestia-dots/shell). `Media.qml`, `Details.qml`, `LyricList.qml` and `LyricsAndSelector.qml` are changed copies of its files. The surround config is based on PipeWire's `sink-virtual-surround-7.1-hesuvi.conf`.

GPL-3.0, same as Caelestia. See `LICENSE`.
