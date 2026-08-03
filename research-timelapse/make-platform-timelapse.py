#!/usr/bin/env python3

import csv
import math
import os
import re
import shutil
import subprocess
import sys


def print_usage():
    print(f"Usage: python {sys.argv[0]} <platform-progress.csv> <events.csv>")
    print()
    print("Make space platform status movie files from platform-progress.csv and events.csv")


FRAME_RATE = '30'
LOCATION_IMG_PATTERN = os.path.join("research-timelapse-img", "platform-location", "%s.png")
CONNECTION_IMG_PATTERN = os.path.join("research-timelapse-img", "platform-connection", "%s-%s.png")
PROGRESS_IMG_PATTERN = os.path.join("research-timelapse-img", "platform-progress", "%dkm", "%010d.png")


OUTPUT_BASEDIR = os.path.join("..", "output-platform")
OUTPUT_FRAMES_DIR_PATTERN = os.path.join(OUTPUT_BASEDIR, "platform-frames", "%s")
OUTPUT_FRAME_BASENAME_PATTERN = "%010d.png"
OUTPUT_FRAMES_PATTERN = os.path.join(OUTPUT_FRAMES_DIR_PATTERN, OUTPUT_FRAME_BASENAME_PATTERN)
PROGRESS_FRAMES_DIR = os.path.join(OUTPUT_BASEDIR, "platform-progress")
PROGRESS_FRAMES_PATTERN = os.path.join(PROGRESS_FRAMES_DIR, "%s-%s-%010d.png")
OUTPUT_VIDEO_FILENAME_PATTERN = os.path.join(OUTPUT_BASEDIR, "%s.webm")


DISTS = {
    'gleba': { 'aquilo': 30000 },
    'fulgora': { 'aquilo': 30000 },
    'aquilo': { 'solar-system-edge': 100000 },
}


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


def connection_length(fromname, toname):
    return DISTS.get(fromname, {}).get(toname, 15000)


def connection_img_path(lastname, fromname, toname):
    fromname, toname = (fromname, toname) if lastname == fromname else (toname, fromname)
    return CONNECTION_IMG_PATTERN % (fromname, toname)


def progress_img_path(fromname, toname, distance):
    length = connection_length(fromname, toname)
    distance = math.floor(distance * length)
    return PROGRESS_IMG_PATTERN % (length, distance)


def progress_frame_path(lastname, fromname, toname, distance):
    length = connection_length(fromname, toname)
    distance = math.floor(distance * length)
    fromname, toname = (fromname, toname) if lastname == fromname else (toname, fromname)
    return PROGRESS_FRAMES_PATTERN % (fromname, toname, distance)


def make_connection_frame(lastname, fromname, toname, distance):
    distance = distance if lastname == fromname else (1 - distance)
    output_filename = progress_frame_path(lastname, fromname, toname, distance)
    if not os.path.exists(output_filename):
        subprocess.run([
            'magick',
            connection_img_path(lastname, fromname, toname),
            progress_img_path(fromname, toname, distance),
            '-geometry', '+72+8',
            '-composite',
            output_filename,
        ]).check_returncode()
    return output_filename


def make_location_frame(name):
    return LOCATION_IMG_PATTERN % (name)


def make_platform_frame(name, frame, location, last_visited, fromname, toname, distance):
    output_filename = OUTPUT_FRAMES_PATTERN % (name, frame)

    if location is None:
        frame_file = make_connection_frame(last_visited, fromname, toname, distance)
    else:
        frame_file = make_location_frame(location)

    subprocess.run(['cp', frame_file, output_filename]).check_returncode()
    return output_filename


def main():
    if len(sys.argv) < 3:
        print_usage()
        sys.exit(0)

    FRAMES_FILE = sys.argv[1]
    EVENTS_FILE = sys.argv[2]

    if FRAMES_FILE == "" or EVENTS_FILE == "":
        print_usage()
        sys.exit(0)

    os.makedirs(OUTPUT_BASEDIR, exist_ok=True)
    os.makedirs(PROGRESS_FRAMES_DIR, exist_ok=True)


    platforms = {}
    last_frame = 0
    with open(FRAMES_FILE, 'r') as f:
        rows = csv.DictReader(f)
        for row in rows:
            print(row)
            frame = int(row['frame'])
            last_frame = max(frame, last_frame)

            plat = platforms.setdefault(row['surface_name'], { 'frames': {} })
            plat.setdefault('first_frame', frame)
            plat['frames'][frame] = {
                'last_visited': row['last_visited'],
                'from': row['from'],
                'to': row['to'],
                'distance': float(row['distance']),
            }

    for name, plat in platforms.items():
        frame = plat['first_frame']
        location = None
        last_visited = plat['frames'][frame]['last_visited']
        flyfrom = plat['frames'][frame]['from']
        flyto = plat['frames'][frame]['to']
        distance = plat['frames'][frame]['distance']

        os.makedirs(OUTPUT_FRAMES_DIR_PATTERN % name, exist_ok=True)

        for frame in range(frame, last_frame + 1):
            print(name, frame)

            if frame not in plat['frames']:
                if location is None:
                    if distance >= 0.5:
                        location = flyto if flyfrom == last_visited else flyfrom
                    else:
                        location = flyfrom if flyfrom == last_visited else flyto
                last_visited = location
                flyfrom = None
                flyto = None
                distance = None
            else:
                location = None
                fr = plat['frames'][frame]
                last_visited = fr['last_visited']
                flyfrom = fr['from']
                flyto = fr['to']
                distance = fr['distance']
            make_platform_frame(name, frame, location, last_visited, flyfrom, flyto, distance)

        subprocess.run([
            'ffmpeg', '-y',
            '-f', 'image2',
            '-framerate', FRAME_RATE,
            '-start_number', str(plat['first_frame']),
            '-i', os.path.join(OUTPUT_FRAMES_DIR_PATTERN % name, OUTPUT_FRAME_BASENAME_PATTERN),
            '-c:v', 'libvpx-vp9', '-pix_fmt', 'yuva420p',  # Encoder with transparency support
            OUTPUT_VIDEO_FILENAME_PATTERN % (name)
        ])


if __name__ == '__main__':
    main()
