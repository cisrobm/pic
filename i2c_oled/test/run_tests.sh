#!/bin/bash
# Assemble i2c_oled for every display type, run a test program in the simulator and
# compare the resulting screen with the expected text.
# Requires gputils (gpasm) and python3. Works on copies; the sources are not changed.
set -uo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=$(dirname "$HERE")
WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT

EXPECT_TOP='  0: 8.0123456789.........
  1: ....8F.A5............
  2: ..........8X.........
  3: .................ab8.'
EXPECT_BLANK='  4: .....................
  5: .....................
  6: .....................
  7: .....................'

rc=0
for t in "1 0 0 ssd1306_64" "0 1 0 ssd1306_32" "0 0 1 sh1106"; do
    set -- $t; kind=$4; d=$WORK/$kind
    mkdir -p "$d"; cp "$SRC"/*.asm "$SRC"/*.inc "$d/"
    sed -i "s/^SSD1306_OLED_64 = ./SSD1306_OLED_64 = $1/; s/^SSD1306_OLED_32 = ./SSD1306_OLED_32 = $2/; s/^SH1106_OLED_64 = ./SH1106_OLED_64 = $3/" "$d/oled.asm"
    python3 -I "$HERE/test_main.py" "$d/oled.asm" OLEDInit OLEDGoto
    if ! (cd "$d" && gpasm oled.asm > gpasm.txt 2>&1) || grep -qiE 'error|warning' "$d/gpasm.txt"; then
        echo "FAIL $kind: assembler"; cat "$d/gpasm.txt"; rc=1; continue
    fi
    out=$(python3 -I "$HERE/picsim.py" "$d/oled.hex" "$d" "$kind"); simrc=$?
    expect=$EXPECT_TOP; [ "$kind" = ssd1306_32 ] || expect=$EXPECT_TOP$'\n'$EXPECT_BLANK
    screen=$(printf '%s\n' "$out" | grep -E '^  [0-9]: ')
    if [ $simrc = 0 ] && [ "$screen" = "$expect" ]; then
        echo "ok   $kind"
    else
        echo "FAIL $kind"; printf '%s\n' "$out"; rc=1
    fi
done
exit $rc
