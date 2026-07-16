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


FRAME_RATE = '30'
TECH_IMG_DIR = os.path.join("research-timelapse-img", "technology")
PROGRESS_IMG_DIR = os.path.join("research-timelapse-img", "progress-bar")
LONG_TECH_NAMES = {
    "low-density-structure-productivity": 1,
    "artillery-shell-speed-1": 100,
    "processing-unit-productivity": 100,
}
SHORT_NAME_HEIGHT = 80
LONG_NAME_HEIGHT = 112
MAX_LEVEL_SEARCH = 20


OUTPUT_BASEDIR = os.path.join("..", "output")
OUTPUT_FRAMES_DIR = os.path.join(OUTPUT_BASEDIR, "research-frames")
COMPLETED_DIR = os.path.join(OUTPUT_BASEDIR, "research-completed")
PROGRESS_DIR = os.path.join(OUTPUT_BASEDIR, "research-progress")
OUTPUT_VIDEO_FILENAME = os.path.join(OUTPUT_BASEDIR, "research-timelapse.webm")
TECH_IMG_PATTERN = os.path.join(TECH_IMG_DIR, "%s-level-%d.png")
COMPLETED_IMG_PATTERN = os.path.join(COMPLETED_DIR, 'completed-%s-level-%d.png')
TECH_PROGRESS_IMG_PATTERN = os.path.join(PROGRESS_DIR, 'progress-%s-level-%d-%04d.png')
OUTPUT_STACK_IMG_PATTERN = '%08d-research-stack.png'
NONE_TECH_FILENAME = os.path.join(TECH_IMG_DIR, 'none.png')
RECENTLY_COMPLETED_KEEP_NUM = 4
RECENTLY_COMPLETED_THRESHOLD_FRAMES = 5 * int(FRAME_RATE)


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


def is_long_tech_name(tech, level):
    return tech in LONG_TECH_NAMES and level >= LONG_TECH_NAMES[tech]


def tech_img_path(tech, level):
    return TECH_IMG_PATTERN % (tech, level)


def find_initial_tech_level(tech):
    for level in range(0, MAX_LEVEL_SEARCH):
        if os.path.exists(tech_img_path(tech, level)):
            return level

    raise Exception("Could not find initial tech level of: " + tech)


def make_tech_frame(tech, level, progress, output_filename):
    if not os.path.exists(output_filename):
        y = 88 if is_long_tech_name(tech, level) else 52
        progress_patch = (
            [
                '-fill', '#313031',
                '-draw', f'rectangle 88,{y},461,{y+16}'
            ]
            if progress is None
            else [
                '(',
                os.path.join(PROGRESS_IMG_DIR, f"progress-{progress:04d}.png"),
                '-geometry', f'+88+{y}',
                ')',
                '-composite',
            ]
        )
        subprocess.run([
            'magick',
            tech_img_path(tech, level),
            *progress_patch,
            output_filename,
        ]).check_returncode()
    return output_filename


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


def main():
    if len(sys.argv) < 3:
        print_usage()
        sys.exit(0)

    FRAMES_FILE = sys.argv[1]
    EVENTS_FILE = sys.argv[2]

    if FRAMES_FILE == "" or EVENTS_FILE == "":
        print_usage()
        sys.exit(0)

    shutil.rmtree(OUTPUT_BASEDIR)
    os.makedirs(OUTPUT_BASEDIR, exist_ok=True)
    os.makedirs(OUTPUT_BASEDIR, exist_ok=True)
    os.makedirs(COMPLETED_DIR, exist_ok=True)
    os.makedirs(PROGRESS_DIR, exist_ok=True)
    os.makedirs(OUTPUT_FRAMES_DIR, exist_ok=True)


    research_complete_events = []
    tech_levels = {}
    with open(EVENTS_FILE, 'r') as f:
        rows = csv.DictReader(f)
        for row in rows:
            if row['event'] == 'research-finished':
                print(row)

                frame = int(row['frame'])
                tech = row['...info']

                tech_level = (tech_levels[tech] + 1) if tech in tech_levels else find_initial_tech_level(tech)
                tech_levels[tech] = tech_level

                completed_filename = COMPLETED_IMG_PATTERN % (tech, tech_level)

                make_tech_frame(tech, tech_level, None, completed_filename)
                research_complete_events.append({
                    'frame': frame,
                    'tech': tech,
                    'level': tech_level,
                    'filename_completed': completed_filename,
                })


    output_height = 1
    frames = []
    in_progress_researches = {}
    recently_completed = []
    tech_levels = {}

    with open(FRAMES_FILE, 'r') as f:
        rows = csv.DictReader(f)

        for row in rows:
            print(row)
            print(in_progress_researches)

            frame_num = int(row['frame'])

            if row['state'] == 'current':
                if row['research_name'] not in tech_levels:
                    tech_levels[row['research_name']] = find_initial_tech_level(row['research_name']) - 1
                in_progress_researches[row['research_name']] = (tech_levels[row['research_name']] + 1, row['research_progress'])

            while len(research_complete_events) > 0 and research_complete_events[0]['frame'] <= frame_num:
                complete_event = research_complete_events.pop(0)
                recently_completed.append(complete_event)
                if complete_event['tech'] in in_progress_researches:
                    in_progress_researches.pop(complete_event['tech'])
                tech_levels[complete_event['tech']] = complete_event['level']

            while len(recently_completed) > RECENTLY_COMPLETED_KEEP_NUM and frame_num - recently_completed[0]['frame'] > RECENTLY_COMPLETED_THRESHOLD_FRAMES:
                del recently_completed[0]

            output_height = max(output_height, sum(
                LONG_NAME_HEIGHT if is_long_tech_name(name, level)
                else SHORT_NAME_HEIGHT
                for name, level in [
                        *((p, tech_levels[p]) for p in in_progress_researches.keys()),
                        *([r['tech'], r['level']] for r in recently_completed),
                ]
            ))

            row['recently_completed'] = list(reversed(recently_completed))
            row['in_progress'] = list(in_progress_researches.items())
            frames.append(row)


    in_progress_researches = None
    for row in frames:
        print(row)

        frame_num = int(row['frame'])
        frame_stack_filename = os.path.join(
            OUTPUT_FRAMES_DIR,
            OUTPUT_STACK_IMG_PATTERN % (frame_num),
        )

        current = []
        for i, (p_tech, (p_level, p_prog)) in enumerate(row['in_progress']):
            p = math.floor(float(p_prog or '1') * 1000)
            current.append(make_tech_frame(p_tech, p_level, p, TECH_PROGRESS_IMG_PATTERN % (p_tech, p_level, p)))

        make_stack_frame(
            [
                *([NONE_TECH_FILENAME] if len(current) == 0 else current),
                *[e['filename_completed'] for e in row['recently_completed']],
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


if __name__ == '__main__':
    main()
