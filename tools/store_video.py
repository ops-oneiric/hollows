#!/usr/bin/env python3
"""Makes the App Store video: films each shot with tools/store_video.gd, joins
them, and lays the music and the game's own sounds under them.

    python3 tools/store_video.py phone docs/site/video/iphone.mp4
    python3 tools/store_video.py pad docs/site/video/ipad.mp4

Shot names after the file film only those again and reuse the rest; `mix`
films none. Needs godot, ffmpeg, numpy and, without a screen, xvfb-run. Shots
are kept in --work (a folder beside the video by default; delete it after).

The rocks' music all runs at 100 beats to the minute, so the shots change on
its bars. It is one arrangement throughout, built from the game's own layers:
the home piece on the way down, Iron's bass and tune at the touchdown, drums
as the fighting starts, brass for the bosses, and home again at the end.
"""
import os, re, shutil, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FPS, SR = 30, 48000
BAR = 2.4
DOWN = BAR - 14 / FPS  # the rig touches down; the video opens on it falling
FADE = 0.25           # each shot melts into the next
END = round(DOWN + BAR * 9 + 2.7, 1)  # Apple allows 15 to 30 seconds
CUTS = [("land", 0.0)] + [
    (name, DOWN + BAR * (2 + i) - 0.1) for i, name in enumerate(["iron", "ice", "hollow", "lava", "tide", "hive", "liftoff", "home"])]
# How loud each shot's own sounds sit under the music, over its seconds.
LEVELS = {
    "tide": [(0, 0.55)], "liftoff": [(0, 0.55)], "lava": [(0, 0.75)],
    # The touchdown, then the caw brought up close, then the drill.
    "land": [(0, 0.8), (DOWN + 0.32, 0.8), (DOWN + 0.4, 3.2), (DOWN + 1.2, 3.2), (DOWN + 1.4, 1.2)],
    "home": [(0, 2.4)],
}
KINDS = {"phone": ((886, 1920), "55,0,30,0"), "pad": ((1200, 1600), "8,0,7,0")}


def film(kind, name, secs, folder):
    shutil.rmtree(folder, ignore_errors=True)
    os.makedirs(folder)
    cmd = ["godot", "--path", ROOT, "--fixed-fps", str(FPS), "--rendering-driver", "opengl3", "--write-movie", folder + "/sound.png",
           "--script", "res://tools/store_video.gd", "--", "--fresh", "--safe-area", KINDS[kind][1], kind, name, "%.3f" % secs, folder]
    env = dict(os.environ)
    if shutil.which("xvfb-run"):
        cmd = ["xvfb-run", "-a", "-s", "-screen 0 2100x2900x24"] + cmd
        # Mesa's software renderer has been seen to crash on the newer ones.
        env["GALLIUM_OVERRIDE_CPU_CAPS"] = "avx"
    log = subprocess.run(cmd, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True).stdout
    open(folder + "/log", "w").write(log)
    for f in os.listdir(folder):
        if re.match(r"sound\d+\.png$", f):
            os.remove(os.path.join(folder, f))
    bad = [l for l in log.splitlines() if "SCRIPT ERROR" in l]
    got = len([f for f in os.listdir(folder) if re.match(r"\d{4}\.png$", f)])
    print("filmed %s, %d frames%s" % (name, got, "; " + bad[0] if bad else ""), flush=True)
    if bad or got != round(secs * FPS):
        raise SystemExit("%s failed; see %s/log" % (name, folder))


def sound(path):
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-f", "f32le", "-ac", "2", "-ar", str(SR), "-"], check=True, stdout=subprocess.PIPE).stdout
    return np.frombuffer(raw, np.float32).reshape(-1, 2).astype(np.float64)


def curve(points, n):
    """A level over time from (second, level) points, eased between them."""
    t = np.arange(n) / SR
    out = np.full(n, float(points[0][1]))
    for (a, x), (b, y) in zip(points, points[1:]):
        u = np.clip((t - a) / max(b - a, 1e-6), 0, 1)
        out = np.where(t >= a, x + (y - x) * u * u * (3 - 2 * u), out)
    return out[:, None]


def music(n):
    def song(name):
        return sound("%s/audio/music/%s.ogg" % (ROOT, name))
    bars = lambda k: DOWN + BAR * k
    # Iron's eighth chord falls on the touchdown; from there the piece walks up
    # to D minor, home, as the rig lifts off.
    skip = int((7 * 2 * BAR - DOWN) * SR)
    levels = {
        "base": [(DOWN - 1.2, 0), (DOWN, 1), (END, 1)],
        "color": [(DOWN - 0.3, 0), (DOWN, 1), (END, 1)],
        "groove": [(DOWN - 0.15, 0), (DOWN, 1), (bars(9) - 0.2, 1), (bars(9) + 0.9, 0)],
        "danger": [(bars(2) - 0.15, 0), (bars(2), 0.95), (bars(9) - 0.1, 0.95), (bars(9) + 0.35, 0)],
        "boss": [(bars(4) - 0.4, 0), (bars(4), 0.85), (bars(8) - 0.2, 0.85), (bars(8) + 1.0, 0)],
    }
    out = np.zeros((n, 2))
    for name, points in levels.items():
        out += song("iron_" + name)[skip:skip + n] * curve(points, n)
    # Home's first chord swells slowly, so it is picked up once it is there.
    home = song("home")
    out += home[3 * SR:][:n] * curve([(0, 0.0), (0.35, 1.15), (DOWN - 0.7, 1.15), (DOWN + 0.6, 0)], n)
    at = int((bars(9) - 0.3) * SR)
    out[at:] += home[:n - at] * curve([(0, 0), (1.0, 0.9)], n - at)
    return out


def main():
    kind, target, rest = sys.argv[1], os.path.abspath(sys.argv[2]), sys.argv[3:]
    work = os.path.splitext(target)[0] + "-shots"
    if "--work" in rest:
        i = rest.index("--work")
        work = os.path.abspath(rest[i + 1])
        del rest[i:i + 2]
    os.makedirs(os.path.dirname(target), exist_ok=True)
    ends = [at for _, at in CUTS[1:]] + [END - FADE]
    shots = [(name, round(at * FPS), round(end * FPS) - round(at * FPS) + round(FADE * FPS)) for (name, at), end in zip(CUTS, ends)]
    todo = [s for s in shots if not rest or s[0] in rest]
    with ThreadPoolExecutor(4) as pool:
        # The longest first, so they do not trail behind the rest.
        jobs = [pool.submit(film, kind, name, count / FPS, os.path.join(work, name)) for name, _, count in sorted(todo, key=lambda s: -s[2])]
        for job in jobs:
            job.result()

    n = int(END * SR)
    effects = np.zeros((n, 2))
    fade = round(FADE * FPS) / FPS
    for name, at, count in shots:
        folder = os.path.join(work, name)
        begin = int(re.search(r"^start (\d+)", open(folder + "/log").read(), re.M)[1])
        clip = sound(folder + "/sound.wav")[int(begin / FPS * SR):][:int(count / FPS * SR)]
        long = count / FPS
        clip = clip * curve([(0, 0.0 if at else 1.0), (fade, 1.0), (long - fade, 1.0), (long, 0.0)], len(clip))
        clip *= curve(LEVELS.get(name, [(0, 1.0)]), len(clip))
        a = int(at / FPS * SR)
        clip = clip[:n - a]
        effects[a:a + len(clip)] += clip
    tune = music(n)
    rms = lambda x: 20 * np.log10(np.sqrt((x ** 2).mean()) + 1e-9)
    print("music %.1f dB, effects %.1f dB" % (rms(tune), rms(effects)))
    mix = (tune + effects * 0.9) * curve([(0, 0), (0.15, 1), (END - 1.3, 1), (END, 0)], n)
    wav = os.path.join(work, "mix.f32")
    mix.astype(np.float32).tofile(wav)
    # One gain for the whole piece, so it still builds from start to end.
    heard = subprocess.run(["ffmpeg", "-hide_banner", "-f", "f32le", "-ar", str(SR), "-ac", "2", "-i", wav, "-af", "ebur128", "-f", "null", "-"],
        stderr=subprocess.PIPE, text=True).stderr
    gain = -16.0 - float(re.findall(r"I:\s+(-[\d.]+) LUFS", heard)[-1])
    print("gain %.1f dB" % gain)

    cmd = ["ffmpeg", "-y", "-v", "error"]
    for name, _, _ in shots:
        cmd += ["-framerate", str(FPS), "-i", "%s/%s/%%04d.png" % (work, name)]
    cmd += ["-f", "f32le", "-ar", str(SR), "-ac", "2", "-i", wav]
    joins, last = "", "[0:v]"
    for i in range(1, len(shots)):
        joins += "%s[%d:v]xfade=transition=fade:duration=%.4f:offset=%.4f[v%d];" % (last, i, fade, shots[i][1] / FPS, i)
        last = "[v%d]" % i
    joins += "%sfade=t=in:d=0.2,fade=t=out:st=%.3f:d=0.3,scale=out_color_matrix=bt709:out_range=tv,format=yuv420p[v];" % (last, END - 0.3)
    joins += "[%d:a]volume=%.2fdB,alimiter=limit=0.84:level=disabled[a]" % (len(shots), gain)
    cmd += ["-filter_complex", joins, "-map", "[v]", "-map", "[a]", "-r", str(FPS), "-t", "%.3f" % END,
            "-c:v", "libx264", "-profile:v", "high", "-level", "4.0", "-preset", "slow", "-b:v", "11M", "-maxrate", "12M", "-bufsize", "20M",
            "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709", "-color_range", "tv",
            "-c:a", "aac", "-b:a", "256k", "-ac", "2", "-movflags", "+faststart", target]
    subprocess.run(cmd, check=True)
    print("made", target)


if __name__ == "__main__":
    main()
