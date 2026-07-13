#!/usr/bin/env python3

import csv
import math
import os
import re
import shutil
import subprocess
import sys


def print_usage():
    print(f"Usage: python {sys.argv[0]} <research-progress.csv> <events.csv>")
    print()
    print("Make research status movie files from research-progress.csv")


if len(sys.argv) < 3:
    print_usage()
    sys.exit(0)

FRAME_RATE = '30'
FRAMES_FILE = sys.argv[1]
EVENTS_FILE = sys.argv[2]
RESEARCH_IMG_DIR = os.path.join("research-timelapse-img", "technology")
PROGRESS_IMG_DIR = os.path.join("research-timelapse-img", "progress-bar")
LONG_TECH_NAMES = set(['low-density-structure-productivity'])
SHORT_NAME_HEIGHT = 80
LONG_NAME_HEIGHT = 112

if FRAMES_FILE == "" or EVENTS_FILE == "":
    print_usage()
    sys.exit(0)


OUTPUT_BASEDIR = os.path.join("..", "output")
OUTPUT_FRAMES_DIR = os.path.join(OUTPUT_BASEDIR, "research-frames")
OUTPUT_VIDEO_FILENAME = os.path.join(OUTPUT_BASEDIR, "research-timelapse.webm")
COMPLETED_IMG_PATTERN = 'completed-%s.png'
COMPLETED_RECENT_IMG_PATTERN = 'completed-recent-%s.png'
OUTPUT_IMG_PATTERN = '%08d-research.png'
OUTPUT_STACK_IMG_PATTERN = '%08d-research-stack.png'
NONE_TECH_FILENAME = os.path.join(RESEARCH_IMG_DIR, 'none.png')
RECENTLY_COMPLETED_KEEP_NUM = 4
RECENTLY_COMPLETED_THRESHOLD_FRAMES = 5 * int(FRAME_RATE)

os.makedirs(OUTPUT_BASEDIR, exist_ok=True)
os.makedirs(OUTPUT_FRAMES_DIR, exist_ok=True)


def magick_find_font_args():
    '''Workaround for https://github.com/ImageMagick/ImageMagick/issues/8667'''
    p = subprocess.run(['magick', '-list', 'font'], capture_output=True, encoding='utf8')
    p.check_returncode()
    m = re.search('^  Font: (.*)$', p.stdout, flags=re.MULTILINE)
    if m:
        return ['-font', m.group(1)]
    else:
        return []


MAGICK_FONT_ARGS = magick_find_font_args()


def make_tech_frame(tech, progress, output_filename):
    y_offset = (LONG_NAME_HEIGHT - SHORT_NAME_HEIGHT) if tech in LONG_TECH_NAMES else 0
    progress_patch = (
        [
            '-fill', '#313031',
            '-draw', f'rectangle 86,{51+y_offset},472,{72+y_offset}'
        ]
        if progress is None
        else [
            '(',
            os.path.join(PROGRESS_IMG_DIR, f"progress-{progress:04d}.png"),
            '-geometry', f'+83+{49+y_offset}',
            ')',
            '-composite',
        ]
    )
    subprocess.run([
        'magick',
        os.path.join(RESEARCH_IMG_DIR, tech + '.png'),
        *progress_patch,
        output_filename,
    ]).check_returncode()


def make_stack_frame(input_files, output_filename, output_height):
    subprocess.run([
        'magick',
        *input_files,
        '-append',
        '-background', 'transparent',
        '-extent', f'480x{output_height}',
        *MAGICK_FONT_ARGS,
        output_filename,
    ]).check_returncode()


def get_idx(l, i):
    return l[i] if i < len(l) else None


research_complete_events = []
with open(EVENTS_FILE, 'r') as f:
    rows = csv.DictReader(f)
    for row in rows:
        if row['event'] == 'research-finished':
            print(row)

            frame = int(row['frame'])
            tech = row['...info']
            completed_filename = os.path.join(
                OUTPUT_FRAMES_DIR,
                COMPLETED_IMG_PATTERN % (tech),
            )
            completed_recent_filename = os.path.join(
                OUTPUT_FRAMES_DIR,
                COMPLETED_RECENT_IMG_PATTERN % (tech),
            )

            make_tech_frame(tech, 1000, completed_filename)
            make_tech_frame(tech, None, completed_recent_filename)
            research_complete_events.append({
                'frame': frame,
                'tech': tech,
                'filename': completed_filename,
                'filename_recent': completed_recent_filename,
            })


output_height = 1
frames = []
in_progress_researches = {}
recently_completed = []

with open(FRAMES_FILE, 'r') as f:
    rows = csv.DictReader(f)

    for row in rows:
        print(row)
        print(in_progress_researches)

        frame_num = int(row['frame'])
        frame_filename = os.path.join(
            OUTPUT_FRAMES_DIR,
            OUTPUT_IMG_PATTERN % (frame_num),
        )
        frame_stack_filename = os.path.join(
            OUTPUT_FRAMES_DIR,
            OUTPUT_STACK_IMG_PATTERN % (frame_num),
        )

        if row['state'] == 'current':
            in_progress_researches[row['research_name']] = row['research_progress']

        while len(research_complete_events) > 0 and research_complete_events[0]['frame'] <= frame_num:
            complete_event = research_complete_events.pop(0)
            recently_completed.append(complete_event)
            if complete_event['tech'] in in_progress_researches:
                in_progress_researches.pop(complete_event['tech'])

        while len(recently_completed) > RECENTLY_COMPLETED_KEEP_NUM and frame_num - recently_completed[0]['frame'] > RECENTLY_COMPLETED_THRESHOLD_FRAMES:
            del recently_completed[0]

        output_height = max(output_height, sum(
            LONG_NAME_HEIGHT if name in LONG_TECH_NAMES
            else SHORT_NAME_HEIGHT
            for name in [
                    *(p for p in in_progress_researches.keys()),
                    *(r['tech'] for r in recently_completed),
            ]
        ))

        row['frame_filename'] = frame_filename
        row['frame_stack_filename'] = frame_stack_filename
        row['recently_completed'] = list(reversed(recently_completed))
        row['in_progress'] = list(in_progress_researches.items())
        frames.append(row)


in_progress_researches = None
for row in frames:
    print(row)

    frame_num = int(row['frame'])
    frame_filename = row['frame_filename']
    frame_stack_filename = row['frame_stack_filename']

    for i, (p_tech, p_prog) in enumerate(row['in_progress']):
        p = math.floor(float(p_prog or '1') * 1000)
        make_tech_frame(p_tech, p, f'{frame_filename}.in-progress-{i}.png')

    current = [f'{frame_filename}.in-progress-{i}.png' for i, p in enumerate(row['in_progress'])]
    make_stack_frame(
        [
            *([NONE_TECH_FILENAME] if len(current) == 0 else current),
            *[e['filename_recent'] for e in row['recently_completed']],
        ],
        frame_stack_filename,
        output_height,
    )

subprocess.run([
    'ffmpeg', '-y',
    '-f', 'image2',
    '-framerate', FRAME_RATE,
    '-i', os.path.join(OUTPUT_FRAMES_DIR, OUTPUT_STACK_IMG_PATTERN),
    '-c:v', 'libvpx-vp9', '-pix_fmt', 'yuva420p',  # Encoder with transparency support
    OUTPUT_VIDEO_FILENAME
])
