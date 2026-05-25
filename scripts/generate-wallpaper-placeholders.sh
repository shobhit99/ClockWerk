#!/usr/bin/env bash
set -euo pipefail

DEST="ClockWerk/App/Assets.xcassets"

declare -a NAMES=("cosmic" "ocean" "sunset" "forest" "aurora" "midnight" "peach" "mono" "terracotta" "lilac")
declare -a HEX=("4F2D8F" "0E76C0" "EE6038" "2F8059" "37C794" "0D0D26" "FFC79E" "292930" "C6694C" "DAB8F3")

for i in "${!NAMES[@]}"; do
    NAME="${NAMES[$i]}"
    COLOR="${HEX[$i]}"
    IMGSET="$DEST/wallpaper-$NAME.imageset"
    mkdir -p "$IMGSET"

    # Convert hex to decimal RGB
    R=$((16#${COLOR:0:2}))
    G=$((16#${COLOR:2:2}))
    B=$((16#${COLOR:4:2}))

    # Use Python to generate PNG (more reliable than swift heredoc)
    python3 - <<PYTHON
import struct
import zlib
import math

width, height = 1920, 1080
r, g, b = $R, $G, $B

# Create raw PNG data
def make_png(width, height, r, g, b):
    # PNG signature
    png_sig = b'\x89PNG\r\n\x1a\n'

    # IHDR chunk
    ihdr_data = struct.pack('>IIBBBBB', width, height, 8, 2, 0, 0, 0)
    ihdr_crc = zlib.crc32(b'IHDR' + ihdr_data) & 0xffffffff
    ihdr_chunk = struct.pack('>I', 13) + b'IHDR' + ihdr_data + struct.pack('>I', ihdr_crc)

    # IDAT chunk - create uncompressed image data
    scanlines = b''
    pixel_data = bytes([r, g, b]) * width
    for _ in range(height):
        scanlines += b'\x00' + pixel_data  # 0x00 = no filter

    idat_data = zlib.compress(scanlines, 9)
    idat_crc = zlib.crc32(b'IDAT' + idat_data) & 0xffffffff
    idat_chunk = struct.pack('>I', len(idat_data)) + b'IDAT' + idat_data + struct.pack('>I', idat_crc)

    # IEND chunk
    iend_crc = zlib.crc32(b'IEND') & 0xffffffff
    iend_chunk = struct.pack('>I', 0) + b'IEND' + struct.pack('>I', iend_crc)

    return png_sig + ihdr_chunk + idat_chunk + iend_chunk

png_data = make_png(width, height, r, g, b)
with open('$IMGSET/wallpaper.png', 'wb') as f:
    f.write(png_data)
PYTHON

    # Create Contents.json
    cat > "$IMGSET/Contents.json" <<EOF
{
  "images" : [
    {
      "filename" : "wallpaper.png",
      "idiom" : "universal"
    }
  ],
  "info" : {
    "author" : "xcode",
    "version" : 1
  }
}
EOF

    echo "Generated wallpaper-$NAME.imageset (RGB: $R, $G, $B)"
done

echo "Generated ${#NAMES[@]} wallpaper placeholders in $DEST."
