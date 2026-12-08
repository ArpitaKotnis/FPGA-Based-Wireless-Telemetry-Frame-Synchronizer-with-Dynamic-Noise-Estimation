# 1. Main 50 MHz clock (20.000 ns period)
create_clock -name {clk} -period 20.000 -waveform { 0.000 10.000 } [get_ports {clk}]

# 2. Clock jitter and routing uncertainty
derive_clock_uncertainty