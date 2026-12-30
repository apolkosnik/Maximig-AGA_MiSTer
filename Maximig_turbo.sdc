# The turbo build (Maximig_Turbo revision, MAXIMIG_CPU_PLL): the 68040 and
# the A3640 converter run on a4k_cpupll's PLL, unrelated to the machine's
# PLL.  TimeQuest analyses the CPU at the compiled C0 (57.14 MHz); the
# faster OSD settings are untimed overclocks.
#
# The crossings are toggle handshakes whose payload is held stable around
# them (a4k_lb_cdc) or synchronised levels: only the first flip-flop of
# each synchroniser may go metastable; the payload's paths are bounded so
# they settle well inside the synchronisers' two clocks even at 133 MHz.

set cpu_clk [get_clocks -nowarn {*cpupll*divclk}]
set m_clk   [get_clocks -nowarn {emu|pll|pll_inst|altera_pll_i|cyclonev_pll|counter[2].output_counter|divclk}]
set ref_clk [get_clocks -nowarn {FPGA_CLK1_50 FPGA_CLK2_50 FPGA_CLK3_50}]

# the synchronisers' first stages
set_false_path -to [get_registers -nowarn {*lb_cdc|req_meta *lb_cdc|ack_meta}]
set_false_path -to [get_registers -nowarn {*machine|rsti_meta *machine|cpuo_meta*}]
set_false_path -to [get_registers -nowarn {*cpupll|p_meta *cpupll|lk_meta *cpupll|en_meta *cpupll|sp_meta*}]
# IPL: the core takes it through two flip-flops and a stability check
set_false_path -to [get_registers -nowarn {*machine|cpu|ipl_s1*}]

# the payload: card -> motherboard settles within a clk_57 period, the
# answer within a 133 MHz CPU clock (the synchronisers give two of each)
set_max_delay -from $cpu_clk -to $m_clk 12.000
set_min_delay -from $cpu_clk -to $m_clk -5.000
set_max_delay -from $m_clk -to $cpu_clk 6.000
set_min_delay -from $m_clk -to $cpu_clk -5.000

# the reconfiguration controller (clk_50) and the gate (the PLL's clock)
set_max_delay -from $ref_clk -to $cpu_clk 10.000
set_min_delay -from $ref_clk -to $cpu_clk -5.000
set_max_delay -from $cpu_clk -to $ref_clk 10.000
set_min_delay -from $cpu_clk -to $ref_clk -5.000

# the debug ring (MAXIMIG_PCSAMPLE builds) is read on clk_57 after it froze
set_false_path -from [get_registers -nowarn {*machine|rtr_*}] -to $m_clk
