"""Helper for the dashboard movie card. Prints JSON, never a traceback.

  movie.py info <path>     title, year, badges, duration
  movie.py picture <path>  a landscape picture for the card (fanart/backdrop beside the file, else a frame)
  movie.py resume          the newest unfinished movie mpv saved a position for
  movie.py socket <path>   the IPC socket of the mpv window playing <path> (see ~/.config/mpv/scripts/ipc-socket.lua)
"""
import hashlib
import json
import os
import re
import socket
import subprocess
import sys
from pathlib import Path

HOME = Path(os.environ.get("HOME", str(Path.home())))
CACHE = Path(os.environ.get("XDG_CACHE_HOME", str(HOME / ".cache"))) / "caelestia" / "movies"
MOVIES = HOME / "Videos" / "Movies"
WATCH_LATER = HOME / ".local" / "state" / "mpv" / "watch_later"
IPC_DIR = HOME / ".cache" / "mpv-ipc"

YEAR = re.compile(r"(?<!\d)(19\d\d|20\d\d)(?!\d)")
JUNK = re.compile(r"\b(2160p|1080p|720p|576p|480p|4k|uhd|blu-?ray|brrip|bdrip|web-?dl|webrip|hdrip|dvdrip|hdtv|"
                  r"x26[45]|h ?26[45]|hevc|avc|remux|10bit|hdr10?|dv)\b", re.I)
SIDECARS = ("fanart.jpg", "fanart.png", "backdrop.jpg", "backdrop.png")
FINISHED_MARGIN = 120  # seconds before the end that count as "watched"


def _split(name: str) -> tuple[str, str]:
    s = re.sub(r"\s+", " ", name.replace(".", " ").replace("_", " ")).strip()
    year = ""
    m = [y for y in YEAR.finditer(s) if y.start() > 0]  # a year at position 0 is the title ("1917")
    if m:
        year, s = m[-1].group(1), s[:m[-1].start()]
    j = JUNK.search(s)
    if j:
        s = s[:j.start()]
    return s.strip(" -([{"), year


def clean_title(path: str) -> tuple[str, str]:
    p = Path(path)
    title, year = _split(p.stem)
    if not year:
        ptitle, year = _split(p.parent.name)
        title = title or ptitle
    return title, year


def badges(probe: dict) -> list[str]:
    streams = probe.get("streams", [])
    out = []
    v = next((s for s in streams if s.get("codec_type") == "video"
              and not s.get("disposition", {}).get("attached_pic")), None)
    if v:
        w, h = v.get("width", 0), v.get("height", 0)
        out.append("4K" if w >= 3200 or h >= 2000 else "1080p" if w >= 1800 or h >= 1000
                   else "720p" if w >= 1200 or h >= 700 else f"{h}p")
        if any("DOVI" in d.get("side_data_type", "") for d in v.get("side_data_list", [])):
            out.append("Dolby Vision")
        elif v.get("color_transfer") == "smpte2084":
            out.append("HDR10")
        elif v.get("color_transfer") == "arib-std-b67":
            out.append("HLG")
    audio = [s for s in streams if s.get("codec_type") == "audio"]
    a = next((s for s in audio if s.get("disposition", {}).get("default")), audio[0] if audio else None)
    if a:
        n = a.get("channels", 0)
        out.append({1: "Mono", 2: "2.0", 6: "5.1", 8: "7.1"}.get(n, f"{n}ch"))
    return out


def _key(path: str) -> str:
    return hashlib.md5(path.encode()).hexdigest()


def _fresh(cached: Path, src: Path) -> bool:
    return cached.exists() and cached.stat().st_mtime >= src.stat().st_mtime


def probe(path: str) -> dict:
    src = Path(path)
    if not src.is_file():
        return {}
    CACHE.mkdir(parents=True, exist_ok=True)
    cached = CACHE / f"{_key(path)}.json"
    if _fresh(cached, src):
        return json.loads(cached.read_text())
    r = subprocess.run(["ffprobe", "-v", "error", "-print_format", "json", "-show_streams", "-show_format", path],
                       capture_output=True, text=True, timeout=60)
    if r.returncode:
        return {}
    data = json.loads(r.stdout)
    cached.write_text(json.dumps(data))
    return data


def info(path: str) -> dict:
    p = probe(path)
    if not p:
        return {}
    title, year = clean_title(path)
    return {"title": title, "year": year, "badges": badges(p),
            "duration": float(p.get("format", {}).get("duration") or 0)}


def picture(path: str) -> str:
    src = Path(path)
    if not src.is_file():
        return ""
    names = {f.name.lower(): f for f in src.parent.iterdir()}
    for side in SIDECARS:
        if side in names:
            return str(names[side])
    out = CACHE / f"{_key(path)}.jpg"
    if _fresh(out, src):
        return str(out)
    p = probe(path)
    dur = float(p.get("format", {}).get("duration") or 0)
    v = next((s for s in p.get("streams", []) if s.get("codec_type") == "video"
              and not s.get("disposition", {}).get("attached_pic")), {})
    base = "thumbnail=48,scale=960:-2"  # thumbnail picks a representative frame, so no black fades
    hdr = ("zscale=t=linear:npl=100,format=gbrpf32le,zscale=p=bt709,tonemap=hable:desat=0,"
           "zscale=t=bt709:m=bt709:r=tv,format=yuv420p,")
    filters = [hdr + base, base] if v.get("color_transfer") in ("smpte2084", "arib-std-b67") else [base]
    part = out.with_suffix(".part.jpg")
    for vf in filters:
        r = subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-ss", f"{dur * 0.2:.1f}", "-i", path,
                            "-frames:v", "1", "-vf", vf, "-q:v", "4", str(part)], capture_output=True, timeout=60)
        if r.returncode == 0 and part.exists() and part.stat().st_size:
            os.replace(part, out)  # never serve a half-written jpg
            return str(out)
    part.unlink(missing_ok=True)
    return ""


def find_resume(watch_dir: Path, movies_root: Path, durations: dict | None = None, with_picture: bool = True) -> dict:
    root = str(movies_root.resolve()) + os.sep
    best = None
    for f in watch_dir.iterdir() if watch_dir.is_dir() else []:
        try:
            lines = f.read_text(errors="replace").splitlines()
        except OSError:
            continue
        if not lines or not lines[0].startswith("# "):
            continue  # saved before write-filename-in-watch-later-config was on
        path = lines[0][2:].strip()
        start = next((float(x[6:]) for x in lines if x.startswith("start=")), None)
        if start is None or not path.startswith(root) or not Path(path).is_file():
            continue
        dur = durations.get(path) if durations is not None else info(path).get("duration")
        if not dur or start > dur - FINISHED_MARGIN:
            continue
        mtime = f.stat().st_mtime
        if best is None or mtime > best[0]:
            best = (mtime, path, start, dur)
    if not best:
        return {}
    mtime, path, start, dur = best
    title, year = clean_title(path)
    return {"path": path, "start": start, "duration": dur, "title": title, "year": year,
            "picture": picture(path) if with_picture else "", "stopped": int(mtime)}


def find_socket(path: str, ipc_dir: Path) -> str:
    want = os.path.realpath(path)
    for sock in sorted(ipc_dir.glob("*.sock")) if ipc_dir.is_dir() else []:
        try:
            with socket.socket(socket.AF_UNIX) as c:
                c.settimeout(0.5)
                c.connect(str(sock))
                c.sendall(b'{"command":["get_property","path"]}\n')
                reply = json.loads(c.makefile().readline())
        except (ConnectionRefusedError, FileNotFoundError):
            sock.unlink(missing_ok=True)  # mpv died without cleaning up
            continue
        except (OSError, ValueError):
            continue
        playing = reply.get("data") or ""
        if playing and os.path.realpath(playing) == want:
            return str(sock)
    return ""


def main(argv: list[str]) -> dict:
    cmd = argv[0] if argv else ""
    if cmd == "info" and len(argv) == 2:
        return info(argv[1])
    if cmd == "picture" and len(argv) == 2:
        return {"picture": picture(argv[1])}
    if cmd == "socket" and len(argv) == 2:
        return {"socket": find_socket(argv[1], IPC_DIR)}
    if cmd == "resume":
        return find_resume(WATCH_LATER, MOVIES)
    return {}


if __name__ == "__main__":
    try:
        result = main(sys.argv[1:])
    except Exception:
        result = {"picture": ""} if sys.argv[1:2] == ["picture"] else {}
    print(json.dumps(result))
