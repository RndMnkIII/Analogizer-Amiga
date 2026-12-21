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

set dram_chip_clk "ic|pll|pll_inst|altera_pll_i|counter[0].gpll~PLL_OUTPUT_COUNTER|divclk"
set dram_cont_clk "ic|pll|pll_inst|altera_pll_i|counter[1].gpll~PLL_OUTPUT_COUNTER|divclk"

set_input_delay -clock $dram_chip_clk -reference_pin [get_ports {dram_clk}] -max 5.9 [get_ports dram_dq[*]]
set_input_delay -clock $dram_chip_clk -reference_pin [get_ports {dram_clk}] -min 0.9 [get_ports dram_dq[*]] 

set_output_delay -clock $dram_chip_clk -reference_pin [get_ports {dram_clk}] -max 2.0 [get_ports {dram_cke dram_a* dram_ba* dram_cas_n dram_ras_n dram_we_n}]
set_output_delay -clock $dram_chip_clk -reference_pin [get_ports {dram_clk}] -min -1.0 [get_ports {dram_cke dram_a* dram_ba* dram_cas_n dram_ras_n dram_we_n}]
set_multicycle_path -from $dram_chip_clk -to $dram_cont_clk -setup -end 2
