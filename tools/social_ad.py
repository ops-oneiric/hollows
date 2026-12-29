#!/usr/bin/env python3
"""Makes the Instagram ad: films each shot with tools/social_ad.gd, joins them,
and lays the music and the game's own sounds under them.

    python3 tools/social_ad.py build/ad

leaves reel.mp4 (1080 x 1920, for Reels and Stories), feed.mp4 (1080 x 1350,
the same film cropped for the feed) and cover.png there. Shot names after the
folder film only those again and reuse the rest; `mix` films none. Needs what
tools/store_video.py needs, which it borrows from.
"""
import os, re, shutil, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
import numpy as np
from store_video import BAR, FADE, FPS, ROOT, SR, curve, sound

DOWN = BAR * 3           # the rig touches down; it films one second of falling
bars = lambda k: DOWN + BAR * k
FINALE = bars(7)         # the name, then the credits
END = FINALE + BAR * 5 + 0.4
LAND = DOWN - 1.0
CUTS = [("space", 0.0), ("land", LAND)] + [(name, bars(2 + i) - 0.1) for i, name in enumerate(["ice", "iron", "lava", "hollow", "liftoff"])] + [("cast", FINALE)]
# How loud each shot's own sounds sit under the music, over its seconds: the
# caws are brought up close.
LEVELS = {
    "space": [(0, 0.35), (2.05, 0.35), (2.12, 0.65), (2.75, 0.65), (2.95, 3.0), (3.9, 3.0), (4.15, 0.5)],
    "land": [(0, 0.8), (1.3, 0.8), (1.6, 1.2)],
    "liftoff": [(0, 0.6)], "lava": [(0, 0.75)],
    "cast": [(0, 0.8), (10.6, 0.8), (10.75, 3.2)],
}
# Room above the rock, so that the rig stands below the words.
SKY = {"land": 230, "iron": 230, "liftoff": 230}
FEED = 110               # the first row of the feed's crop


def film(name, count, folder):
    shutil.rmtree(folder, ignore_errors=True)
    os.makedirs(folder)
    cmd = ["godot", "--path", ROOT, "--fixed-fps", str(FPS), "--rendering-driver", "opengl3", "--write-movie", folder + "/sound.png",
           "--script", "res://tools/social_ad.gd", "--", "--fresh", "--safe-area", "%d,0,0,0" % SKY.get(name, 0), "ad", name, "%.4f" % (count / FPS), folder]
    env = dict(os.environ)
    if shutil.which("xvfb-run"):
        cmd = ["xvfb-run", "-a", "-s", "-screen 0 2100x2900x24"] + cmd
        env["GALLIUM_OVERRIDE_CPU_CAPS"] = "avx"  # as in store_video.py
    log = subprocess.run(cmd, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True).stdout
    open(folder + "/log", "w").write(log)
    for f in os.listdir(folder):
        if re.match(r"sound\d+\.png$", f):
            os.remove(os.path.join(folder, f))
    bad = [l for l in log.splitlines() if "SCRIPT ERROR" in l]
    got = len([f for f in os.listdir(folder) if re.match(r"\d{4}\.png$", f)])
    print("filmed %s, %d frames%s" % (name, got, "; " + bad[0] if bad else ""), flush=True)
    if bad or got != count:
        raise SystemExit("%s failed; see %s/log" % (name, folder))


def music(n):
    song = lambda name: sound("%s/audio/music/%s.ogg" % (ROOT, name))
    # Iron's piece, taken up where its walk home to D minor ends on the name.
    skip = int((22 * BAR - FINALE) * SR)
    levels = {
        "base": [(DOWN - 1.0, 0), (DOWN, 1)],
        "color": [(DOWN - 0.3, 0), (DOWN, 1)],
        "groove": [(DOWN - 0.15, 0), (DOWN, 1)],
        "danger": [(bars(2) - 0.15, 0), (bars(2), 0.95), (FINALE - 0.1, 0.95), (FINALE + 0.3, 0.45)],
        "boss": [(bars(5) - 0.4, 0), (bars(5), 0.85), (FINALE - 0.1, 0.85), (FINALE + 0.8, 0)],
    }
    out = np.zeros((n, 2))
    for name, points in levels.items():
        out += song("iron_" + name)[skip:skip + n] * curve(points, n)
    # Home's first chord swells slowly, so it is picked up once it is there.
    out += song("home")[3 * SR:][:n] * curve([(0, 0.0), (0.3, 1.15), (DOWN - 0.9, 1.15), (DOWN + 0.4, 0)], n)
    return out


def main():
    target, only = os.path.abspath(sys.argv[1]), sys.argv[2:]
    work = os.path.join(target, "shots")
    os.makedirs(work, exist_ok=True)
    ends = [at for _, at in CUTS[1:]] + [END - FADE]
    shots = [(name, round(at * FPS), round(end * FPS) - round(at * FPS) + round(FADE * FPS)) for (name, at), end in zip(CUTS, ends)]
    with ThreadPoolExecutor(4) as pool:
        jobs = [pool.submit(film, name, count, os.path.join(work, name)) for name, _, count in sorted(shots, key=lambda s: -s[2]) if not only or name in only]
        for job in jobs:
            job.result()

    n = int(END * SR)
    effects = np.zeros((n, 2))
    fade = round(FADE * FPS) / FPS
    for name, at, count in shots:
        folder = os.path.join(work, name)
        begin = int(re.search(r"^start (\d+)", open(folder + "/log").read(), re.M)[1])
        long = count / FPS
        clip = sound(folder + "/sound.wav")[int(begin / FPS * SR):][:int(long * SR)]
        clip = clip * curve([(0, 0.0 if at else 1.0), (fade if at else 0.01, 1.0), (long - fade, 1.0), (long, 0.0)], len(clip))
        clip *= curve(LEVELS.get(name, [(0, 1.0)]), len(clip))
        a = int(at / FPS * SR)
        clip = clip[:n - a]
        effects[a:a + len(clip)] += clip
    tune = music(n)
    rms = lambda x: 20 * np.log10(np.sqrt((x ** 2).mean()) + 1e-9)
    print("%.1f seconds; music %.1f dB, effects %.1f dB" % (END, rms(tune), rms(effects)))
    # The music steps back for the caws.
    caws = [(0, 1.0)]
    for at in (3.0, FINALE + 10.8):
        caws += [(at - 0.12, 1.0), (at, 0.6), (at + 0.7, 0.6), (at + 1.0, 1.0)]
    mix = (tune * curve(caws, n) + effects * 0.9) * curve([(0, 0), (0.1, 1), (END - 1.0, 1), (END, 0)], n)
    wav = os.path.join(work, "mix.f32")
    mix.astype(np.float32).tofile(wav)
    raw = ["-f", "f32le", "-ar", str(SR), "-ac", "2", "-i", wav]
    heard = subprocess.run(["ffmpeg", "-hide_banner"] + raw + ["-af", "ebur128", "-f", "null", "-"], stderr=subprocess.PIPE, text=True).stderr
    gain = -14.0 - float(re.findall(r"I:\s+(-[\d.]+) LUFS", heard)[-1])

    cmd = ["ffmpeg", "-y", "-v", "error"]
    for name, _, _ in shots:
        cmd += ["-framerate", str(FPS), "-i", "%s/%s/%%04d.png" % (work, name)]
    joins, last = "", "[0:v]"
    for i in range(1, len(shots)):
        joins += "%s[%d:v]xfade=transition=fade:duration=%.4f:offset=%.4f[v%d];" % (last, i, fade, shots[i][1] / FPS, i)
        last = "[v%d]" % i
    # No fade out: the last picture is the one a paused ad rests on.
    joins += "%sscale=out_color_matrix=bt709:out_range=tv,format=yuv420p,split[tall][b];[b]crop=1080:1350:0:%d[feed];" % (last, FEED)
    joins += "[%d:a]volume=%.2fdB,alimiter=limit=0.84:level=disabled,asplit[a1][a2]" % (len(shots), gain)
    cmd += raw + ["-filter_complex", joins]
    for video, audio, file in (("[tall]", "[a1]", "reel.mp4"), ("[feed]", "[a2]", "feed.mp4")):
        cmd += ["-map", video, "-map", audio, "-r", str(FPS), "-t", "%.3f" % END, "-c:v", "libx264", "-profile:v", "high", "-preset", "medium", "-crf", "17",
                "-maxrate", "14M", "-bufsize", "24M", "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709", "-color_range", "tv",
                "-c:a", "aac", "-b:a", "256k", "-movflags", "+faststart", os.path.join(target, file)]
    subprocess.run(cmd, check=True)
    subprocess.run(["ffmpeg", "-y", "-v", "error", "-ss", "%.2f" % (FINALE + 10.6), "-i", os.path.join(target, "reel.mp4"), "-frames:v", "1", os.path.join(target, "cover.png")], check=True)
    print("made", target)


if __name__ == "__main__":
    main()
