#!/usr/bin/env python3
"""Build gentle, one-time character scenes from the reference film.
Usage: python prepare-weather-motion.py --ffmpeg /path/to/ffmpeg --source film.mp4
Requires numpy. Media source, ownership, and source intervals: Weather/SOURCES.txt.
"""
import argparse
import subprocess
from pathlib import Path
import numpy as np

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--ffmpeg', required=True)
parser.add_argument('--source', required=True)
args = parser.parse_args()
root = Path(__file__).resolve().parents[1] / 'Sources/GeminiLite/Resources/Weather'
clips = [
    ('sunny', 9.45, 1.15, 'crop=1160:342:60:190', 212, 3.5),
    ('rain', 4.10, 3.25, 'crop=1160:342:60:190', 212, 5.0),
    ('cloudy', 47.10, .70, 'crop=1150:398:65:158', 250, 3.0),
    ('snow', 49.10, .70, 'crop=1150:398:65:158', 250, 3.0),
    ('night', 51.10, .70, 'crop=1150:398:65:158', 250, 3.0),
]

def run(*cmd, **kwargs):
    return subprocess.run([args.ffmpeg, '-hide_banner', '-loglevel', 'error', '-y', *cmd], check=True, **kwargs)

for name, start, duration, crop, height, motion_seconds in clips:
    # Motion-compensated interpolation gives slow movement enough intermediate
    # poses; replaying the original frames at a lower rate visibly stutters.
    raw = run('-ss', str(start), '-t', str(duration), '-i', args.source,
              '-an', '-vf', crop + f',scale=720:{height},minterpolate=fps=240:mi_mode=mci:mc_mode=aobmc:me_mode=bidir:vsbmc=1',
              '-pix_fmt', 'rgb24', '-f', 'rawvideo', '-', stdout=subprocess.PIPE).stdout
    frames = np.frombuffer(raw, dtype=np.uint8).reshape((-1, height, 720, 3))
    assert len(frames) > 20, name
    count = round(motion_seconds * 60)
    # Ease forward once, then settle in the last pose. Weather keeps moving in
    # its original direction and playback never jumps to the start or reverses.
    positions = (1 - np.cos(np.linspace(0, np.pi, count))) * .5 * (len(frames) - 1)
    indices = np.rint(positions).astype(int)
    indices = np.concatenate([indices, np.repeat(indices[-1], 30)])
    video = root / f'{name}-motion.mp4'
    process = subprocess.Popen([args.ffmpeg, '-hide_banner', '-loglevel', 'error', '-y',
        '-f', 'rawvideo', '-pix_fmt', 'rgb24', '-s', f'720x{height}', '-r', '60', '-i', '-',
        '-an', '-c:v', 'libx264', '-crf', '20',
        '-preset', 'slow', '-pix_fmt', 'yuv420p',
        '-movflags', '+faststart', str(video)], stdin=subprocess.PIPE)
    for index in indices:
        process.stdin.write(frames[index].tobytes())
    process.stdin.close()
    assert process.wait() == 0, name
    assert indices[0] == 0 and indices[-1] == len(frames) - 1
    assert np.all(np.diff(indices) >= 0)
    run('-i', str(video), '-frames:v', '1', '-q:v', '2', str(root / f'{name}-poster.jpg'))
    print(f'{name}: {len(indices)} frames, {len(indices)/60:.1f}s, forward once then hold, {video.stat().st_size} bytes', flush=True)
