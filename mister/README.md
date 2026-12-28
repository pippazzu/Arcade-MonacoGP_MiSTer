# Monaco GP on Template_MiSTer

This folder builds Monaco GP and Pro Monaco GP for MiSTer on MiSTer-devel's
Template_MiSTer framework. The framework code is MiSTer-devel's, unchanged:
Template_MiSTer's `sys/` and the MCR cores' `spinner.sv`
(`rtl/mister-devel/`). The boards' sheet modules are in
`cores/monacogp/hdl/`; `rtl/monacogp_game.v` connects them.

## Files

| File | What it is |
|---|---|
| `Arcade-MonacoGP.sv` | `emu`: hps_io and the OSD, the PLL, `arcade_video`, `screen_rotate`, audio |
| `rtl/monacogp_top.v` | Between hps_io and the outputs: clock enables, downloads (PROMs, core_mod, DIP switches, NVRAM) and the NVRAM upload, reset, controls, the wheel, the game |
| `rtl/monacogp_game.v` | The boards: the sheet modules connected, and their memories |
| `rtl/monacogp_sound.v` | The sound board on its own 48 MHz clock, and the crossings into it |
| `rtl/monacogp_mem.v` | The 20 PROMs, the three flip frame buffers, the score memory and the NVRAM file |
| `rtl/monacogp_cen.v` | `pxl_cen`, `pxl2_cen` and `board_cen` |
| `rtl/monacogp_wheel.v` | The steering wheel from a spinner, the mouse or the joystick, on MiSTer-devel's `spinner.sv` |
| `rtl/mister-devel/` | `spinner.sv`, copied unchanged from the MCR cores; see its README |
| `rtl/pll*` | Template's PLL set to 42.954545 MHz (the game) |
| `rtl/pll_snd*` | A second copy of Template's PLL, set to 48 MHz (the sound board) |
| `sys/` | Template_MiSTer's `sys/`, unchanged; the revision is in `TEMPLATE_REVISION` |
| `files.qip` | The file list Quartus compiles |

## Behaviour

- **Clock:** 42.954545 MHz for the game. `pxl_cen` is clk/6 and `pxl2_cen`
  clk/3, with the same power-up phase. `board_cen` is clk/3, two clocks after
  `pxl2_cen`.
- **Memories:** the same widths, one clock of read latency, and
  read-before-write on the same port.
- **PROM download:** index 0, 8800 bytes in the MRA's part order.
- **NVRAM file:** index 2, 514 bytes (the MRA's `<nvram>`). Score first (byte
  2n is word n's low byte), then scoreptr.
- **DIP switches:** index 254. **core_mod:** index 1, the low seven bits of
  the first byte.
- **Controls:** MiSTer's joystick bits 4 Accelerate, 5 Gear, 6 Start,
  7 Coin, 8 Scoreboard. The analog pedal is the right stick's Y axis or the right
  trigger. The left stick's X axis steers.
- **OSD bit numbers:** 1 Flip screen, 2 Rotate screen, 13 Show Score & Time,
  14 Show Gear, 18 Back speaker, 19 Passing car R109, 34:32 Wheel speed.
- **Flip screen:** the game's own frame buffer turns the picture by 180
  degrees (`monacogp_flip.v`, this project's code). MiSTer-devel's
  vertical cores flip in the game's video hardware (Galaga, Centipede, MCR3);
  Monaco GP's board has no flip, so that is not possible here. For HDMI,
  `screen_rotate` turns the other way while Flip screen is On, as Galaga
  does, so the HDMI picture stays upright.
- **Sound clock:** the sound board runs on its own
  48.000 MHz clock (`rtl/pll_snd`), the clock its modules are designed for:
  one model step every 100 clocks, 480,000 a second
  (`docs/SOUND_LOGIC.md`, "The model step"). A 480 kHz enable from the game
  clock is not possible: a step needs 97 clocks, the game clock gives 89.5.
  The crossings (`rtl/monacogp_sound.v`): every pad registered on the game
  clock, then two registers on the sound clock; S-ACCE and R109 taken only
  when two samples agree; the reset released on the sound clock; D-5's
  PROM read on the sound clock; the samples into `sys/audio_out`, which
  takes them into the audio clock itself. `tests/tb_mister_sound.v` checks
  them.
- **Wheel:** MiSTer-devel's `spinner.sv` (two copies: spinner and joystick,
  mouse) and a follower that gives the sensors one Gray step per picture line
  at most. **Wheel speed** has eight
  levels, one setting for the joystick, the
  mouse and the spinner together: Normal is 12 joystick steps a frame and 4 steps per mouse or spinner
  count; +1, +2, +3 give 14, 16, 20 steps a frame and 5, 6, 8 per count; -4
  to -1 give 4, 6, 8, 10 steps a frame and 1, 2, 2, 3 per count
  (`monacogp_wheel.v` has the table). A mouse or
  spinner movement is limited to 64 steps, and the sensors drop steps beyond
  64 behind.
- **Left stick:** steers at 25, 50, 75 or 100 % of the joystick's speed, from
  16, 32, 48 and 64 of its 127. While it is that far to a side, left and right
  on the same controller are ignored, because MiSTer can also map the stick to
  them, at full speed.
- **Analog pedal and the Accelerate button:** while the right trigger is past
  8 of 255 or the right stick is pushed up past a quarter, the Accelerate
  button is ignored. Main_MiSTer keeps button maps per game name, so a map
  that also puts the trigger on Accelerate would
  otherwise make the trigger floor the pedal.
- **Passing car R109:** 3.3K is the first and default choice (OSD bit 19
  at 0); .33K, as drawn, is the second.
- **Rotate screen:** "No" turns HDMI rotation off whatever the Display page
  says.
- **Reset:** the reset button, OSD Reset, the PLL lock and the PROM download
  hold the game in reset for four pixels after the cause ends, then eight
  more clocks.

## Building

Quartus 17.0 Lite, as for any MiSTer core. Do not edit files in this folder
while Quartus is compiling here: it rereads `files.qip` and rewrites the
`.qsf`. Build from a copy instead:

```
mkdir -p build/mister_shell/cores/monacogp
cp -r mister build/mister_shell/
cp -r cores/monacogp/hdl build/mister_shell/cores/monacogp/
cd build/mister_shell/mister
quartus_sh --flow compile Arcade-MonacoGP
```

The RBF is `output_files/Arcade-MonacoGP.rbf`.

## Checks

- `tests/tb_mister_wheel.v`: the wheel's directions, speeds and Gray steps.
- `tests/tb_mister_inputs.v`: buttons, pedal, DIP switches and wheel, from
  hps_io's signals to the game's inputs.
- `tests/tb_mister_sound.v` (Verilator): the sound board on its 48 MHz clock
  beside the game clock against the board alone, sample for sample over
  1.4 s; 480,000 steps a second; the siren's tone and timing within 0.5 % of
  the design; and the crossings (each pad, a one-pixel pulse, S-ACCE and R109
  never half old and half new, the reset, D-5's PROM).
