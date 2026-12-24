# basys3-sound-display-lab

An introductory sound-display lab on the Basys 3 with PmodMIC3 and Pmod OLEDrgb. It completes every task in sections 3.2–3.3 of the course manual, and ships with closed-loop simulation and rendered OLED frames. Written for teaching.

![FPGA](https://img.shields.io/badge/FPGA-Artix--7%20XC7A35T-blue)
![HDL](https://img.shields.io/badge/HDL-Verilog--2001-blue)
![Vivado](https://img.shields.io/badge/Vivado-2024.2-orange)
![Simulation](https://img.shields.io/badge/Simulation-Icarus%20Verilog-green)
![License](https://img.shields.io/badge/License-MIT-yellow)

The full project (FFT spectrum, oscilloscope, two games, and more) lives in the sister repository [basys3-audio-system](https://github.com/GuoJiacheng0402/basys3-audio-system).

## Rendered output

All eight images below are simulation renders. A microphone model feeds a 440 Hz sine wave into the RTL, an OLED model reconstructs frames from the SPI data stream, and each frame is scaled 6× and saved.

<table>
<tr>
<td valign="top"><img src="docs/img/mode00_green.png" width="288"><br>Mode 00, all switches down, full-screen green (manual B8)</td>
<td valign="top"><img src="docs/img/mode00_blue.png" width="288"><br>Mode 00, sw[2]=1, full-screen blue</td>
<td valign="top"><img src="docs/img/mode01_mic_green.png" width="288"><br>Mode 01, top 6 bits of mic_in into the green channel; the sine forms horizontal stripes (manual C1/C3)</td>
</tr>
<tr>
<td valign="top"><img src="docs/img/mode01_mic_red_blue.png" width="288"><br>Mode 01, sw[2:1]=11, top 5 bits into red and blue</td>
<td valign="top"><img src="docs/img/mode10_volume.png" width="288"><br>Mode 10, 16-level three-color volume bar; amplitude 600 → level 7</td>
<td valign="top"><img src="docs/img/mode10_volume_border.png" width="288"><br>Mode 10 + sw[4], 1-pixel white border</td>
</tr>
<tr>
<td valign="top"><img src="docs/img/mode11_volume_thick.png" width="288"><br>Mode 11, 3-pixel white border</td>
<td valign="top"><img src="docs/img/after_reboot.png" width="288"><br>First frame after re-initialization by a long btnC press</td>
<td></td>
</tr>
</table>

## Hardware and wiring

Power off the Basys 3 (SW16) before plugging or unplugging Pmods. The microphone goes on the JA top row (pins 1–6); the OLED uses the full 12-pin JB header.

| Device | Port | Signal → FPGA pin |
|---|---|---|
| PmodMIC3 | JA top row | SS → J1 (JA1), MISO → J2 (JA3), SCK → G2 (JA4) |
| Pmod OLEDrgb | JB both rows | cs → A14 (JB1), sdin → A16 (JB2), sclk → B16 (JB4), d_cn → A15 (JB7), resn → A17 (JB8), vccen → C15 (JB9), pmoden → C16 (JB10) |
| Push button | btnC | U18 |

## Controls

| Control | Function |
|---|---|
| sw[15:14] = 00 | Solid color on the OLED; sw[3:1] picks the color: 000 green, 001 red, 010 blue, 011 yellow, 100 cyan, 101 magenta, 110 white, 111 orange |
| sw[15:14] = 01 | High bits of mic_in drive the OLED color; sw[2:1]: 00 green (6 bits), 01 red, 10 blue, 11 red+blue (5 bits each) |
| sw[15:14] = 10 | Volume mode: 16-level bar on the OLED, 16 thermometer-style LEDs, level 0–16 on the 7-segment display |
| sw[15:14] = 11 | Volume mode + 3-pixel border |
| sw[0] | In modes 00/01, 12 LEDs show the raw sample: 0 = 20 kHz refresh, 1 = 10 Hz refresh (manual A7) |
| sw[4] | In mode 10, adds a 1-pixel border |
| sw[5] | Volume gain ×2 |
| Long-press btnC 3 s | Reboot: the OLED runs its initialization sequence again and the audio state is cleared |

Manual C1 assigns the color channel by the last digit of student B's ID. This design implements all four wirings (R / G / B / R+B) on the four values of sw[2:1]; during the demo, set sw[2:1] to the position matching your last digit.

## Design walkthrough

### Clocks

The 100 MHz board clock is divided by counter toggling: HALF_PERIOD=2500 gives 20 kHz (clk20k), HALF_PERIOD=8 gives 6.25 MHz (clk6p25m). Each divider also emits a one-cycle-wide rise_en pulse, which logic in the 100 MHz domain uses as a "sample arrived" flag.

### Reading the microphone

Audio_Capture updates sample on the rising edge of clk20k. The top level waits three 100 MHz cycles before reading it, so the data is stable. The midpoint of sample is about 0x800.

### Volume extraction

A first-order DC tracker removes the offset:

```
dc += (x - dc) / 256
```

This behaves like a high-pass at about 12 Hz. The magnitude |x − dc| is peak-detected over a 2000-sample (100 ms) window, and a 16-entry threshold table maps the peak to levels 0–16. The bar rises immediately and falls at most one level per 100 ms, which looks steadier. The first window after reset is discarded, because it contains the DC tracker's convergence.

### pixel_index → (x, y)

The manual suggests `x = pixel_index % 95` and `y = pixel_index / 63`; the correct constants are `% 96` and `/ 96`, since the screen is 96 pixels wide. The design uses no divider:

```
y = ((idx >> 5) * 683) >> 11   // same as idx/32/3, because 683/2048 ≈ 1/3
x = idx - 96*y
```

Verified exhaustively for every index 0–6143.

### Volume bar

16 cells, each 2 pixels tall with a 1-pixel gap, spanning x 40–55, y 8–54. Cells 0–4 are green, 5–10 yellow, 11–15 red; unlit cells are dark gray. The border has the highest priority.

### 7-segment display

Two-digit dynamic scanning, each digit refreshed at about 763 Hz. The tens digit is blanked below 10.

### Reset

At power-up the design generates a 1 µs reset pulse; holding btnC for 3 seconds generates another one. The pulse drives the reset port of Oled_Display (manual B7 originally asks for a constant 0) and the audio state registers. Two reasons: the screen can be re-initialized by hand, and the registers in the course-provided driver Oled_Display.v have no initial values — with reset tied to 0 they stay X forever in simulation and no picture appears. On the board this works because FPGA registers power up at 0.

### Timing constraints

The divided clocks were originally undeclared. The Vivado report showed 139 flip-flops with "no clock" and only 379 endpoints checked, so "timing met" did not cover the clock-crossing paths. Now three generated clocks are declared, and the clk20k → 100 MHz mic_in path gets a 20 ns max delay:

```tcl
create_generated_clock -name clk6p25m -source [get_pins u_clk6p25m/clk_out_reg/C] -divide_by 16   [get_pins u_clk6p25m/clk_out_reg/Q]
create_generated_clock -name clk20k   -source [get_pins u_clk20k/clk_out_reg/C]   -divide_by 5000 [get_pins u_clk20k/clk_out_reg/Q]
create_generated_clock -name mic_sclk -source [get_pins u_mic/sclk_reg/C]         -divide_by 100  [get_pins u_mic/sclk_reg/Q]
set_max_delay -datapath_only -from [get_clocks clk20k] -to [get_clocks sys_clk_pin] 20.000
```

Measured in Vivado 2024.2: all 883 endpoints constrained, WNS +1.172 ns, WHS +0.022 ns.

## Simulation

Dependencies: Icarus Verilog ≥ 11 and Python 3 + Pillow (`pip install pillow`). Runs on macOS, Linux, and WSL.

```bash
scripts/sim.sh        # run both scenarios
scripts/sim.sh disp   # render OLED frames only, written to docs/img
scripts/sim.sh audio  # run the volume-level checks only
```

What the testbench does: a PmodMIC3 model (ADCS7476-style SPI, 4 leading zeros + 12 bits) feeds a sine wave with adjustable amplitude. An SSD1331 model reconstructs 96×64 frames from the SPI stream. A render script compares every frame against a pixel-exact reference model. The volume scenario checks: silence → 0, amplitude 30 → 0, 600 → 7, 600 with gain → 11, 1500 → 13, decay to 10–11 after 0.3 s of silence, and 0 after a reboot. It prints `ALL CHECKS PASSED` at the end.

The script writes a driver copy into build/sim/ with only the `state` declaration moved to the front, for Icarus to compile. The drivers in src/ are not touched.

## Synthesis and programming

Dependency: Vivado on Windows or Linux (Vivado has no macOS version).

```bash
vivado -mode batch -nojournal -nolog -source scripts/build.tcl
```

This produces `build/Top_Student.bit`. The script exits with an error if any step fails or timing is not met. Resource usage: 444 LUT, 414 FF, 2 DSP, 0 BRAM (Vivado 2024.2).

To program the board: Hardware Manager → Open target → Program device, and select the bit file above.

## Known issues in the course drivers (kept unmodified)

- `Oled_Display.v` uses `state` before declaring it. Vivado synthesis only warns; xsim needs `--relax` (already set in build.tcl); Icarus reports an error (sim.sh works around this with the copy described above).
- The last pixel (95, 63) is never sent: the state machine jumps straight to the next frame at pixel_index = 6143.
- The "turn off scrolling" step in the initialization sequence sends 0x25 (Clear Window) instead of 0x2E (Deactivate Scrolling). The clear-screen command right after it therefore takes misaligned arguments (column start 37, column end 0), so you cannot rely on initialization to clear the screen. Combined with the previous item, the bottom-right pixel may keep whatever was in display RAM at power-up.

## Repository layout

```
src/Top_Student.v           # our design: clocks, reset, volume, OLED pixels, LEDs, 7-segment
src/drivers/                # course drivers, unmodified (Audio_Capture.v, Oled_Display.v)
constraints/basys3_lab.xdc  # Basys 3 pin and clock constraints
sim/tb_top.v                # closed-loop testbench (microphone model + OLED model)
scripts/                    # build.tcl, sim.sh, render_frames.py
docs/img/                   # rendered OLED frames
```

## Author

Built by Guo Jiacheng for EES4725 Digital Circuits and FPGA Design (December 2026) at the National University of Singapore (Suzhou) Research Institute (NUSRI), taught by Dr. Chua Dingjuan.

Course group member: Ou Yang

GitHub: Guo Jiacheng → [@GuoJiacheng0402](https://github.com/GuoJiacheng0402)

## License and academic integrity

Original code in this repository is MIT licensed. `src/drivers/Oled_Display.v` is adapted from jhol/otl-icoboard-pmodoledrgb-demo and keeps its original BSD-3-Clause license (Copyright (c) 2017 Joel Holdsworth). `src/drivers/Audio_Capture.v` is the original file provided by the course.

If you are currently taking this course, use this repository as reference and study material only; the work you submit must be your own. The course's own academic integrity policy takes precedence.
