#
# user core constraints
#
# put your clock groups in here as well as any net assignments
#

# Clock groups. The upstream file named the PLL outputs counter[1..4], but the
# Amiga PLL (instance "ic|pll", core/amiga/pll.v) is named general[0..3] by
# Quartus, so none of those groups matched anything and every crossing between
# clk_74a (bridge, MPU) and the core clocks was timed as if synchronous.
# The PLL outputs (clk_114, clk_sys, video and video 90 deg) come from one PLL
# with integer ratios: they stay in ONE group, so their crossings are still timed.
set core_pll_clks [get_clocks {ic|pll|pll_inst|altera_pll_i|general*}]

set_clock_groups -asynchronous \
 -group { bridge_spiclk } \
 -group { clk_74a } \
 -group { clk_74b } \
 -group $core_pll_clks

# CPU / chipset -> SDRAM controller multicycle paths, taken from the original
# MiSTer Minimig-AGA constraints (Minimig.sdc), with the instance names of this
# port (emu -> ic). The CPU (cpu_wrapper) and the chipset run on clk_sys
# (28.375 MHz) and the SDRAM controller (ram1) on clk_114 (113.5 MHz), 4:1 from
# the same PLL. The controller samples those signals with a 2-cycle setup
# window, as in MiSTer; the Pocket port had lost these lines.
set_multicycle_path -from {ic|cpu_wrapper|cpu_inst*} -to {ic|ram*} -setup 2
set_multicycle_path -from {ic|cpu_wrapper|cpu_inst*} -to {ic|ram*} -hold 1
set_multicycle_path -from {ic|amiga_clk|cck*} -to {ic|ram1|*} -setup 2
set_multicycle_path -from {ic|amiga_clk|cck*} -to {ic|ram1|*} -hold 1
set_multicycle_path -from {ic|amiga_clk|c1*}  -to {ic|ram1|*} -setup 2
set_multicycle_path -from {ic|amiga_clk|c1*}  -to {ic|ram1|*} -hold 1
set_multicycle_path -from {ic|amiga_clk|c3*}  -to {ic|ram1|*} -setup 2
set_multicycle_path -from {ic|amiga_clk|c3*}  -to {ic|ram1|*} -hold 1
set_multicycle_path -from {ic|minimig|*}      -to {ic|ram1|*} -setup 2
set_multicycle_path -from {ic|minimig|*}      -to {ic|ram1|*} -hold 1
set_multicycle_path -from {ic|fastchip|akiko|*} -to {ic|ram1|*} -setup 2
set_multicycle_path -from {ic|fastchip|akiko|*} -to {ic|ram1|*} -hold 1

# clk_sys (28 MHz) -> clk_114 (114 MHz), also from Minimig.sdc (there: PLL
# counter[1] -> counter[0]; here Quartus names them general[1] -> general[0])
set clk_28  [get_clocks {ic|pll|pll_inst|altera_pll_i|general\[1\].gpll~PLL_OUTPUT_COUNTER|divclk}]
set clk_114 [get_clocks {ic|pll|pll_inst|altera_pll_i|general\[0\].gpll~PLL_OUTPUT_COUNTER|divclk}]
set_multicycle_path -setup 2 -from $clk_28 -to $clk_114
set_multicycle_path -hold 1  -from $clk_28 -to $clk_114

# Fitter-only margin, as in the original MiSTer Minimig.sdc (0.4 ns of extra
# setup uncertainty on the core PLL clocks while fitting; the timing analysis
# after the fit uses the real constraints above). Pushes the fitter to leave
# room on the cache (clk_114) and CPU (clk_sys) paths of this speed grade 8 part.
if {$::quartus(nameofexecutable) == "quartus_fit"} {
	set_clock_uncertainty -add -setup -from $core_pll_clks -to $core_pll_clks 0.4
	# clk_114 internal paths (CPU cache tag RAM -> read data mux): more margin
	set_clock_uncertainty -add -setup -from $clk_114 -to $clk_114 0.8
}

set dram_chip_clk "ic|pll|pll_inst|altera_pll_i|counter[0].gpll~PLL_OUTPUT_COUNTER|divclk"
set dram_cont_clk "ic|pll|pll_inst|altera_pll_i|counter[1].gpll~PLL_OUTPUT_COUNTER|divclk"

set_input_delay -clock $dram_chip_clk -reference_pin [get_ports {dram_clk}] -max 5.9 [get_ports dram_dq[*]]
set_input_delay -clock $dram_chip_clk -reference_pin [get_ports {dram_clk}] -min 0.9 [get_ports dram_dq[*]] 

set_output_delay -clock $dram_chip_clk -reference_pin [get_ports {dram_clk}] -max 2.0 [get_ports {dram_cke dram_a* dram_ba* dram_cas_n dram_ras_n dram_we_n}]
set_output_delay -clock $dram_chip_clk -reference_pin [get_ports {dram_clk}] -min -1.0 [get_ports {dram_cke dram_a* dram_ba* dram_cas_n dram_ras_n dram_we_n}]
set_multicycle_path -from $dram_chip_clk -to $dram_cont_clk -setup -end 2
