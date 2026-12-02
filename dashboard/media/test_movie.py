"""Tests for movie.py. Run: python3 -m unittest test_movie -v (from this folder)."""
import json
import os
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import movie  # noqa: E402


def run_cli(home, *args):
    env = dict(os.environ, HOME=str(home), XDG_CACHE_HOME=str(home / ".cache"))
    out = subprocess.run([sys.executable, "-I", str(HERE / "movie.py"), *args],
                         capture_output=True, text=True, env=env, timeout=120)
    return json.loads(out.stdout)


class MovieHelperTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        cls.home = Path(cls.tmp.name)
        cls.movies = cls.home / "Videos" / "Movies"
        cls.movies.mkdir(parents=True)
        cls.mkv = cls.movies / "Small.Test.2021.mkv"
        subprocess.run(["ffmpeg", "-loglevel", "error", "-f", "lavfi", "-i", "testsrc2=size=640x360:duration=6",
                        "-f", "lavfi", "-i", "sine=duration=6", "-ac", "2", "-shortest", str(cls.mkv)], check=True)

    @classmethod
    def tearDownClass(cls):
        cls.tmp.cleanup()

    def test_title_cases(self):
        cases = {
            "/m/The.Long.Night.2019.1080p.BluRay.x264.mkv": ("The Long Night", "2019"),
            "/m/Interstellar (2014) [2160p].mkv": ("Interstellar", "2014"),
            "/m/2001.A.Space.Odyssey.1968.mkv": ("2001 A Space Odyssey", "1968"),
            "/m/1917.2019.mkv": ("1917", "2019"),
            "/m/my_movie.mp4": ("my movie", ""),
            "/m/Amélie (2001)/Amélie.mkv": ("Amélie", "2001"),
            "/m/Dune.Part.Two.2160p.WEB-DL.mkv": ("Dune Part Two", ""),
        }
        for path, want in cases.items():
            self.assertEqual(movie.clean_title(path), want, path)

    def test_badges(self):
        p = {"streams": [
            {"codec_type": "video", "width": 1920, "height": 800, "color_transfer": "smpte2084", "disposition": {"attached_pic": 0}},
            {"codec_type": "audio", "channels": 6, "disposition": {"default": 1}}]}
        self.assertEqual(movie.badges(p), ["1080p", "HDR10", "5.1"])
        p["streams"][0].update(width=3840, height=1600, color_transfer="arib-std-b67")
        p["streams"][1]["channels"] = 2
        self.assertEqual(movie.badges(p), ["4K", "HLG", "2.0"])
        p["streams"][0]["side_data_list"] = [{"side_data_type": "DOVI configuration record"}]
        self.assertEqual(movie.badges(p)[1], "Dolby Vision")
        self.assertEqual(movie.badges({"streams": []}), [])
        cover = {"streams": [{"codec_type": "video", "width": 600, "height": 600, "disposition": {"attached_pic": 1}},
                             {"codec_type": "audio", "channels": 2, "disposition": {}}]}
        self.assertEqual(movie.badges(cover), ["2.0"])

    def test_info_and_picture_on_real_file(self):
        info = run_cli(self.home, "info", str(self.mkv))
        self.assertEqual(info["title"], "Small Test")
        self.assertEqual(info["year"], "2021")
        self.assertEqual(info["badges"], ["360p", "2.0"])
        self.assertAlmostEqual(info["duration"], 6, delta=0.5)
        pic = run_cli(self.home, "picture", str(self.mkv))["picture"]
        self.assertTrue(pic.endswith(".jpg") and os.path.getsize(pic) > 0)
        mtime = os.path.getmtime(pic)
        self.assertEqual(run_cli(self.home, "picture", str(self.mkv))["picture"], pic)
        self.assertEqual(os.path.getmtime(pic), mtime)  # cache hit, not regenerated

    def test_bad_input_gives_empty_json(self):
        self.assertEqual(run_cli(self.home, "info", str(self.home / "nope.mkv")), {})
        self.assertEqual(run_cli(self.home, "picture", str(self.home / "nope.mkv")), {"picture": ""})
        self.assertEqual(run_cli(self.home, "bogus"), {})

    def test_picture_prefers_fanart(self):
        d = self.movies / "Fan Art (2010)"
        d.mkdir()
        f = d / "Fan.Art.2010.mkv"
        f.write_bytes(b"")
        (d / "fanart.jpg").write_bytes(b"\xff\xd8 fake")
        self.assertEqual(run_cli(self.home, "picture", str(f))["picture"], str(d / "fanart.jpg"))

    def _watch(self, d, path, start, age):
        name = d / f"{abs(hash((str(path), start))):X}"
        name.write_text(f"# {path}\nstart={start}\n")
        t = time.time() - age
        os.utime(name, (t, t))

    def _resume(self, entries, durations):
        with tempfile.TemporaryDirectory() as w:
            w = Path(w)
            for path, start, age in entries:
                self._watch(w, path, start, age)
            return movie.find_resume(w, self.movies, durations=durations, with_picture=False)

    def test_resume_picks_newest_unfinished(self):
        a, b = self.movies / "A.2001.mkv", self.movies / "B.2002.mkv"
        a.write_bytes(b""); b.write_bytes(b"")
        r = self._resume([(a, 600.5, 7200), (b, 1200.0, 60)], {str(a): 6000, str(b): 6000})
        self.assertEqual(r["path"], str(b))
        self.assertEqual(r["start"], 1200.0)
        self.assertEqual(r["duration"], 6000)
        self.assertEqual((r["title"], r["year"]), ("B", "2002"))

    def test_resume_skips_finished(self):
        a = self.movies / "Done.2003.mkv"; a.write_bytes(b"")
        self.assertEqual(self._resume([(a, 5950, 10)], {str(a): 6000}), {})

    def test_resume_skips_missing(self):
        self.assertEqual(self._resume([(self.movies / "Gone.2004.mkv", 100, 10)], {}), {})

    def test_resume_ignores_outside_movies(self):
        song = self.home / "Music" / "x.flac"
        song.parent.mkdir(exist_ok=True); song.write_bytes(b"")
        self.assertEqual(self._resume([(song, 100, 10)], {str(song): 300}), {})

    def test_resume_ignores_entries_without_filename(self):
        with tempfile.TemporaryDirectory() as w:
            (Path(w) / "E86A6FD4").write_text("start=100.0\n")
            self.assertEqual(movie.find_resume(Path(w), self.movies, durations={}, with_picture=False), {})


class SocketLookupTest(unittest.TestCase):
    """movie.find_socket: which mpv window (one socket each) is playing <path>."""

    def _server(self, sock_path, playing):
        import socket, threading
        srv = socket.socket(socket.AF_UNIX)
        srv.bind(str(sock_path)); srv.listen(1)

        def serve():
            c, _ = srv.accept()
            c.recv(4096)
            c.sendall((json.dumps({"data": playing, "request_id": 0, "error": "success"}) + "\n").encode())
            c.close(); srv.close()
        threading.Thread(target=serve, daemon=True).start()

    def test_finds_matching_socket_and_skips_dead(self):
        with tempfile.TemporaryDirectory() as d:
            d = Path(d)
            movie_file = d / "Film.2020.mkv"; movie_file.write_bytes(b"")
            self._server(d / "100.sock", "/home/x/Music/song.flac")
            self._server(d / "200.sock", str(movie_file))
            dead = d / "050.sock"  # sorts first, so the lookup meets it before the match
            import socket
            s = socket.socket(socket.AF_UNIX); s.bind(str(dead)); s.close()  # file left, nobody listening
            self.assertEqual(movie.find_socket(str(movie_file), d), str(d / "200.sock"))
            self.assertFalse(dead.exists())  # stale socket cleaned up

    def test_no_match(self):
        with tempfile.TemporaryDirectory() as d:
            self.assertEqual(movie.find_socket("/nope.mkv", Path(d)), "")
            self.assertEqual(movie.find_socket("/nope.mkv", Path(d) / "missing"), "")


if __name__ == "__main__":
    unittest.main()
