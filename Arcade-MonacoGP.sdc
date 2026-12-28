derive_pll_clocks
derive_clock_uncertainty

# core specific constraints

# The sound board's clock (rtl/pll_snd, 48 MHz) has its own PLL and no fixed
# relation to any other clock. sys/sys_top.sdc groups only the PLL named
# "pll", so this one is declared asynchronous here. Every crossing goes
# through registers made for it: rtl/monacogp_sound.v (the pads, the reset),
# rtl/monacogp_mem.v (D-5's PROM, written only while the game is in reset)
# and sys/audio_out (the samples).
set_clock_groups -asynchronous -group [get_clocks { *|pll_snd|pll_snd_inst|altera_pll_i|*[*].*|divclk }]
