#!/bin/sh

# Exit on error
set -e

IMG_DIR="${1:-${HOME}/.factorio/script-output/research-timelapse}"
IMG_DIR="${IMG_DIR%%/}"

OUTPUT_DIR="research-timelapse-img"

crop_technologies() {
  mkdir -p "${OUTPUT_DIR}/technology"
  for f in "${IMG_DIR}/technology"/*.png; do
    fn=$(basename "$f")
    techname="${fn%.png}"
    height="80"
    case "$techname" in
      low-density-structure-productivity* \
      | artillery-shell-speed-1-level-??? \
      | processing-unit-productivity-level-??? \
      )
        height="112"
      ;;
    esac
    output_file="${OUTPUT_DIR}/technology/${techname}.png"
    echo "$output_file"
    magick "$f" -crop "480x${height}+3344+16" "${output_file}"
  done
}

crop_progress() {
  mkdir -p "${OUTPUT_DIR}/progress-bar"
  for f in "${IMG_DIR}/progress-bar"/progress-????.png; do
    fn=$(basename "$f")
    output_file="${OUTPUT_DIR}/progress-bar/${fn%.png}.png"
    echo "$output_file"
    magick "$f" -crop 374x17+3432+68 "${output_file}"
  done
}

make_none_technology() {
  f="${IMG_DIR}/progress-bar/progress-0000.png"
  fn=$(basename "$f")
  output_file="${OUTPUT_DIR}/technology/none.png"
  echo "$output_file"
  magick \( "$f" -crop 480x80+3344+16 \) \
         -fill '#313031' \
         -draw 'rectangle 7,7,76,72' \
         -draw 'rectangle 76,7,472,50' \
         "${output_file}"
}

crop_space_locations() {
  mkdir -p "${OUTPUT_DIR}/platform-location"
  for f in "${IMG_DIR}/platform-location"/*.png; do
    fn=$(basename "$f")
    output_file="${OUTPUT_DIR}/platform-location/${fn%.png}.png"
    echo "$output_file"
    magick "$f" -crop 480x74+3320+1006 "${output_file}"
  done
}

crop_space_connections() {
  mkdir -p "${OUTPUT_DIR}/platform-connection"
  for f in "${IMG_DIR}/platform-connection"/*/*.png; do
    toname=$(basename "${f%.png}")
    fromname=$(basename $(dirname "$f"))
    fromto_output_file="${OUTPUT_DIR}/platform-connection/${fromname}-${toname}.png"
    tofrom_output_file="${OUTPUT_DIR}/platform-connection/${toname}-${fromname}.png"
    echo "$fromto_output_file"
    magick "${f}[480x74+3320+1006]" +repage "${fromto_output_file}"
    echo "$tofrom_output_file"
    magick \( "${fromto_output_file}" "${fromto_output_file}[56x56+8+8]" -geometry +416+8 -composite \) "${fromto_output_file}[56x56+416+8]" -geometry +8+8 -composite "${tofrom_output_file}"
  done
}

crop_space_progress() {
  for len in 15000km 30000km 100000km ; do
    mkdir -p "${OUTPUT_DIR}/platform-progress/${len}"
    for f in "${IMG_DIR}/platform-progress/${len}"/*.png; do
      fn=$(basename "${f}")
      output_file="${OUTPUT_DIR}/platform-progress/${len}/${fn%.png}.png"
      echo "$output_file"
      magick "${f}[336x56+3392+1014]" "${output_file}"
    done
  done
}

crop_technologies
crop_progress
make_none_technology
crop_space_locations
crop_space_connections
crop_space_progress
