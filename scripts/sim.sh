#!/usr/bin/env bash
# Closed-loop simulation with Icarus Verilog (>= 11), then render the dumped OLED frames.
#   scripts/sim.sh          # both scenarios
#   scripts/sim.sh disp     # OLED frames only
#   scripts/sim.sh audio    # volume-level checks only
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/sim

# Icarus rejects the course driver's use of 'state' before its declaration.
# Build a simulation-only copy with the declaration moved up; src/ is not touched.
python3 - <<'PY'
src = open("src/drivers/Oled_Display.v", newline="").read().replace("\r\n", "\n")
decl = "reg [StateWidth-1:0] state;\n"
anchor = "assign sending_pixels = state == SendPixel;"
assert src.count(decl) == 1 and src.count(anchor) == 1
open("build/sim/Oled_Display_sim.v", "w").write(src.replace(decl, "").replace(anchor, decl + anchor))
PY

iverilog -g2005 -o build/sim/tb.vvp -s tb_top \
    sim/tb_top.v src/Top_Student.v src/drivers/Audio_Capture.v build/sim/Oled_Display_sim.v

scenario="${1:-all}"
if [[ "$scenario" == all || "$scenario" == disp ]]; then
    vvp -n build/sim/tb.vvp +disp | tee build/sim/disp.log
    python3 scripts/render_frames.py build/sim docs/img
fi
if [[ "$scenario" == all || "$scenario" == audio ]]; then
    vvp -n build/sim/tb.vvp +audio | tee build/sim/audio.log
fi
