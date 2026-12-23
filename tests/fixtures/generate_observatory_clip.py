"""Reproduce the silent Field Atlas clip or check its tracks and decoded pixels.

    python -B tests/fixtures/generate_observatory_clip.py --generate
    python -B tests/fixtures/generate_observatory_clip.py --verify

FFmpeg with libx264 and ffprobe are *authoring/test* tools, not runtime
dependencies of the demo. No fonts, downloaded material or network input.
"""

import argparse
import json
from pathlib import Path
import shutil
import subprocess as sp
import tempfile

OUT = Path(__file__).resolve().parents[2] / "examples/pascal/RuneGuiDemo/assets/observatory-transit.mp4"
WIDTH, HEIGHT, FPS, COUNT = 192, 108, 12, 60
PHASES = (
    ((24, 55, 94), (63, 117, 142), (249, 203, 113)),
    ((122, 60, 42), (227, 140, 80), (255, 227, 115)),
    ((29, 65, 75), (73, 138, 122), (237, 214, 139)),
)


def mix(a, b, t, n):
    return tuple((v * (n - t) + w * t) // n for v, w in zip(a, b))


def frame(i):
    """Three reproducibly distinct observation periods; the reticle stays fixed."""
    top, bottom, sun = PHASES[min(i // 20, 2)]
    pix = bytearray(WIDTH * HEIGHT * 3)
    cx = 18 + i * 153 // (COUNT - 1)
    cy = 24 + abs(i - 29) * 17 // 29
    for y in range(HEIGHT):
        sky = mix(top, bottom, min(y, 78), 78)
        for x in range(WIDTH):
            dx, dy = x - cx, y - cy
            c = sky
            if dx * dx + dy * dy <= 100:
                c = sun
            elif dx * dx + dy * dy <= 169:
                c = mix(sky, sun, 1, 4)
            back = 69 + abs((x + 17) % 70 - 35) // 3
            front = 76 + abs((x + 41) % 96 - 48) // 3
            if y >= back:
                c = (44, 71, 84)
            if y >= front:
                c = (24, 44, 56)
            # Fixed high-contrast frame marks, plus a progressing exposure strip.
            if (12 <= x <= 25 and 11 <= y <= 12) or (12 <= x <= 13 and 11 <= y <= 21):
                c = (228, 238, 230)
            if 96 <= y <= 98 and 14 <= x < 178:
                c = sun if (x - 14) * COUNT <= 164 * (i + 1) else (66, 89, 99)
            k = 3 * (y * WIDTH + x)
            pix[k:k + 3] = bytes(c)
    return bytes(pix)


def executable(name):
    result = shutil.which(name)
    if not result:
        raise SystemExit(f"{name} is needed only for generating or verifying this fixture")
    return result


def generate():
    # Build in a bounded sibling temp directory and replace only after decoding all
    # frames. On a failed encode/verify, keep the previous checked-in clip intact.
    if OUT.is_symlink() or not OUT.parent.is_dir():
        raise SystemExit("Unexpected output path")
    with tempfile.TemporaryDirectory(prefix=".observatory-", dir=OUT.parent) as temp:
        dest = Path(temp, OUT.name)
        args = [executable("ffmpeg"), "-hide_banner", "-loglevel", "error", "-f", "rawvideo",
                "-pix_fmt", "rgb24", "-s", f"{WIDTH}x{HEIGHT}", "-r", str(FPS), "-i", "pipe:0",
                "-map_metadata", "-1", "-an", "-c:v", "libx264", "-pix_fmt", "yuv420p",
                "-profile:v", "baseline", "-level", "3.0", "-preset", "medium", "-threads", "1",
                "-g", str(FPS), "-keyint_min", str(FPS), "-sc_threshold", "0", "-crf", "19",
                "-fflags", "+bitexact", "-flags:v", "+bitexact", "-movflags", "+faststart", str(dest)]
        sp.run(args, input=b"".join(frame(i) for i in range(COUNT)), check=True)
        verify(dest)
        dest.replace(OUT)


def verify(path):
    if not path.is_file() or path.stat().st_size > 128 * 1024:
        raise SystemExit("Missing or unexpectedly large observatory fixture")
    probe = json.loads(sp.check_output([executable("ffprobe"), "-v", "error", "-show_streams",
        "-show_format", "-of", "json", str(path)]))
    streams = probe["streams"]
    if len(streams) != 1:
        raise SystemExit("Expected exactly one video track and no audio or other tracks")
    v = streams[0]
    if (v["codec_type"], v["codec_name"], v["width"], v["height"], v["pix_fmt"], v["avg_frame_rate"],
        int(v["nb_frames"]), float(v["duration"])) != ("video", "h264", WIDTH, HEIGHT, "yuv420p",
                                                        f"{FPS}/1", COUNT, COUNT / FPS):
        raise SystemExit("Unexpected media profile or duration")
    if "baseline" not in v["profile"].lower():
        raise SystemExit("Not a Baseline H.264 stream")
    actual = sp.check_output([executable("ffmpeg"), "-hide_banner", "-loglevel", "error", "-i", str(path),
        "-map", "0:v:0", "-f", "rawvideo", "-pix_fmt", "rgb24", "pipe:1"])
    stride = WIDTH * HEIGHT * 3
    if len(actual) != COUNT * stride:
        raise SystemExit("Wrong number of decoded frames")
    errors = []
    for i in range(COUNT):
        expected = frame(i)
        got = actual[i * stride:(i + 1) * stride]
        error = sum(abs(a - b) for a, b in zip(expected, got)) / stride
        if error > 4:
            raise SystemExit(f"Frame {i} differs materially from the source ({error:.2f} RGB MAE)")
        errors.append(error)
    a, b = [actual[i * stride:(i + 1) * stride] for i in (5, 29)]
    if sum(abs(x - y) for x, y in zip(a, b)) / stride < 30:
        raise SystemExit("The two seek witnesses are not visually distinguishable")
    print(f"PASS: {COUNT} authored and decoded {WIDTH}x{HEIGHT} frames, {FPS} fps; 0 audio tracks; "
          f"max RGB MAE {max(errors):.2f}; {path.stat().st_size} bytes")


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    selection = parser.add_mutually_exclusive_group(required=True)
    selection.add_argument("--generate", action="store_true")
    selection.add_argument("--verify", action="store_true")
    args = parser.parse_args()
    generate() if args.generate else verify(OUT)


if __name__ == "__main__":
    main()
