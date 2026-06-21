#!/bin/sh

# Exit on error
set -e

FRAME_RATE=60
IMG_PATTERN="%10d.png"

IMG_DIR="${1%%/}"
OUTPUT_DIR="${2:-output}"
OUTPUT_DIR="${OUTPUT_DIR%%/}"

IMG_DIR_NAME=$(basename "${IMG_DIR}")
OUTPUT_FILENAME="${OUTPUT_DIR}/timelapse-${IMG_DIR_NAME}.mkv"

CODEC=libx265

print_usage() {
  cat << EOF
Usage: $0 <INPUT_DIR> [OUTPUT_DIR]

Assemble screenshot files in <INPUT_DIR> into video files.

*.png files in INPUT_DIR will be assembled into OUTPUT_DIR/timelapse-<basename IMG_DIR>.mkv .
Frame rate can be configured by modifying the script source.

OUTPUT_DIR defaults to "output/".
EOF
  exit 1
}

if [[ -z "${IMG_DIR}" ]]; then
  print_usage
fi

FRAME_OFFSET=$(ls -1 "${IMG_DIR}" | head -n1 | cut -d '.' -f 1)

mkdir -p "${OUTPUT_DIR}"

ffmpeg -f image2 \
       -framerate "${FRAME_RATE}" \
       -start_number "${FRAME_OFFSET}" \
       -i "${IMG_DIR}/${IMG_PATTERN}" \
       -c:v "${CODEC}" "${OUTPUT_FILENAME}"
