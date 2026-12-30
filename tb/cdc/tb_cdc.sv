//============================================================================
//  tb_cdc: the turbo build's clock crossing (MAXIMIG_CPU_PLL)
//
//  The AP68040 and the A3640 converter (a4k_a3640) on a CPU clock of their
//  own, a4k_lb_cdc, and a local-bus memory on a 56.75 MHz clock: the
//  AP68040's self-checking test programs (rtl/AP68040/tb/asm, the $F102
//  mailbox) run through the crossing.  The CPU's clock changes period at
//  random among the turbo build's settings (25 .. 133.3 MHz) and stops for
//  a random time between them, as a4k_cpupll's gate does around a PLL
//  reconfiguration; the memory adds random wait states.
//
//  Plusargs: +prog=<hex> (one 16-bit word per line), +timeout=<clk_57
//  cycles>, +nowaits, +fixed=<ns> (one CPU period, no changes), +seed=<n>.
//============================================================================

`timescale 1ns/1ps

module tb_cdc;

//////////////////////////////  clocks  ////////////////////////////////////

// the motherboard: 56.75 MHz
logic clk_m = 1'b0;
always #8.8105 clk_m = ~clk_m;

// the CPU: a PLL output gated like cyclonev_clkena (enable taken while the
// clock is low), its period changed while the gate is closed
real  per = 17.5;
logic raw = 1'b0, gate = 1'b1, gate_l = 1'b1;
wire  clk_c = raw & gate_l;
real  pers [10] = '{40.0, 30.0, 25.0, 20.0, 17.5, 15.0, 12.5, 10.0, 8.333, 7.5};
real  fixed;
int   changes = 0;

initial forever begin
	#(per / 2.0) raw = 1'b1;
	#(per / 2.0) raw = 1'b0;
	gate_l = gate;
end

initial begin
	int seed;
	if ($value$plusargs("seed=%d", seed)) void'($urandom(seed));
	if ($value$plusargs("fixed=%f", fixed)) per = fixed;
	else forever begin
		#($urandom_range(2000, 40000));          // 2 .. 40 us at a speed
		gate = 1'b0;                             // pause
		#($urandom_range(50, 3000));
		per = pers[$urandom_range(0, 9)];        // reconfigure
		#($urandom_range(50, 3000));
		gate = 1'b1;                             // resume
		changes++;
	end
end

//////////////////////////////  the card  //////////////////////////////////

logic rsti_n = 1'b0;
int   rst_cnt = 0;
always @(posedge clk_c) begin
	if (rst_cnt < 64) rst_cnt <= rst_cnt + 1;
	rsti_n <= (rst_cnt >= 63);
end

logic [31:0] c_a, c_do, c_di;
logic        c_rw_n, c_ts_n, c_ta_n, c_tea_n, c_tci_n, c_tbi_n, c_avec_n, rsto_n;
logic  [1:0] c_siz, c_tt;
logic  [2:0] c_tm;
logic  [2:0] pins_c, pins_m1, pins_m2;   // $F2C0: CDIS, MDIS, IC_SELF
logic [31:0] dbg_pc;
logic        dbg_halted;

always @(posedge clk_c) begin
	pins_m2 <= pins_m1;
	pins_c  <= pins_m2;
end

ap68040 #(.DEBUG(1)) cpu
(
	.clk(clk_c), .bclk_en(1'b1), .rsti_n(rsti_n),
	.a_o(c_a), .a_oe(),
	.a_i(32'd0), .ts_n_i(1'b1), .rw_n_i(1'b1), .siz_i(2'd0), .tt_i(2'd0), .sc(2'd0),
	.mi_n(), .ta_n_o(), .ta_oe(),
	.d_i(c_di), .d_o(c_do), .d_oe(),
	.rw_n(c_rw_n), .siz(c_siz), .tt(c_tt), .tm(c_tm), .tln(), .upa(),
	.ciout_n(), .lock_n(), .locke_n(), .ts_n(c_ts_n), .tip_n(),
	.ta_n(c_ta_n), .tea_n(c_tea_n), .tci_n(c_tci_n), .tbi_n(c_tbi_n),
	.ipl_n(3'b111), .avec_n(c_avec_n),
	.br_n(), .bg_n(1'b0), .bb_n_i(1'b1), .bb_n_o(), .bb_oe(),
	.rsto_n(rsto_n), .cdis_n(!pins_c[0]), .mdis_n(!pins_c[1]), .ic_self(pins_c[2]), .ipend_n(), .pst(),
	.dbg_pc(dbg_pc), .dbg_retire(), .dbg_rinfo(), .dbg_xgo(), .dbg_xvec(), .dbg_xpc(),
	.dbg_hfgo(), .dbg_hfld(), .dbg_hfa(), .dbg_hff(), .dbg_hfpc(),
	.dbg_ev(), .dbg_evpc(),
	.dbg_halted(dbg_halted)
);

wire        c_lb_req, c_lb_we, c_lb_line, c_lb_ack, c_lb_berr, c_lb_ci;
wire [31:2] c_lb_addr;
wire  [3:0] c_lb_be;
wire [31:0] c_lb_wdata, c_lb_rdata;
wire  [1:0] c_lb_beat, c_lb_tt;
wire  [2:0] c_lb_tm;

a4k_a3640 a3640
(
	.clk(clk_c), .ce(1'b1), .reset(~rsti_n),
	.a(c_a), .ts_n(c_ts_n), .rw_n(c_rw_n), .siz(c_siz), .tt(c_tt), .tm(c_tm), .d_cpu(c_do),
	.d_mem(c_di), .ta_n(c_ta_n), .tea_n(c_tea_n), .tci_n(c_tci_n), .tbi_n(c_tbi_n), .avec_n(c_avec_n),
	.iack7_t(),
	.pre(3'd0), .post(3'd0),
	.lb_req(c_lb_req), .lb_ack(c_lb_ack), .lb_addr(c_lb_addr), .lb_be(c_lb_be), .lb_we(c_lb_we),
	.lb_wdata(c_lb_wdata), .lb_line(c_lb_line), .lb_beat(c_lb_beat), .lb_tt(c_lb_tt), .lb_tm(c_lb_tm),
	.lb_rdata(c_lb_rdata), .lb_berr(c_lb_berr), .lb_ci(c_lb_ci),
	.dbg_state()
);

wire        lb_req, lb_we, lb_line;
logic       lb_ack = 1'b0;
wire [31:2] lb_addr;
wire  [3:0] lb_be;
wire [31:0] lb_wdata;
logic[31:0] lb_rdata = 32'd0;
wire  [1:0] lb_beat, lb_tt;
wire  [2:0] lb_tm;

a4k_lb_cdc cdc
(
	.clk_c(clk_c),
	.c_req(c_lb_req), .c_ack(c_lb_ack), .c_addr(c_lb_addr), .c_be(c_lb_be), .c_we(c_lb_we),
	.c_wdata(c_lb_wdata), .c_line(c_lb_line), .c_beat(c_lb_beat), .c_tt(c_lb_tt), .c_tm(c_lb_tm),
	.c_rdata(c_lb_rdata), .c_berr(c_lb_berr), .c_ci(c_lb_ci),
	.clk_m(clk_m),
	.m_req(lb_req), .m_ack(lb_ack), .m_addr(lb_addr), .m_be(lb_be), .m_we(lb_we),
	.m_wdata(lb_wdata), .m_line(lb_line), .m_beat(lb_beat), .m_tt(lb_tt), .m_tm(lb_tm),
	.m_rdata(lb_rdata), .m_berr(1'b0), .m_ci(1'b0)
);

//////////////////////////////  the local bus: memory  /////////////////////

logic [31:0] mem [1 << 18];
logic [15:0] img [65536];
string       prog;
int          timeout, result = 0, mcyc = 0, beats = 0, wcnt = 0;
logic        busy = 1'b0, waits;
logic [31:0] last_pc = 32'd0;

initial begin
	if (!$value$plusargs("prog=%s", prog)) begin $display("usage: +prog=<hex>"); $finish; end
	if (!$value$plusargs("timeout=%d", timeout)) timeout = 4000000;
	waits = !$test$plusargs("nowaits");
	for (int i = 0; i < 65536; i++) img[i] = 16'h0000;
	$readmemh(prog, img);
	for (int i = 0; i < (1 << 18); i++) mem[i] = 32'd0;
	for (int i = 0; i < 32768; i++) mem[i] = {img[2 * i], img[2 * i + 1]};
	mem[16'hF160 >> 2] = {16'd7, 16'h0000};     // the bench's capability word
	mem[16'hF2E8 >> 2] = 32'd1;                 // the core's loop exit predictor
	pins_m1 = 3'd0;
end

wire [17:0] idx = lb_addr[19:2];

always @(posedge clk_m) begin
	mcyc <= mcyc + 1;
	if (!busy && lb_req != lb_ack) begin
		busy <= 1'b1;
		wcnt <= waits ? $urandom_range(0, 6) : 0;
	end
	else if (busy && wcnt != 0) wcnt <= wcnt - 1;
	else if (busy) begin
		busy  <= 1'b0;
		beats <= beats + 1;
		if (lb_we) begin
			for (int i = 0; i < 4; i++)
				if (lb_be[3 - i]) mem[idx][31 - 8 * i -: 8] <= lb_wdata[31 - 8 * i -: 8];
			// the mailbox (decoded on A15-A0, as the AP68040 bench does)
			if ({lb_addr[15:2], 2'b00} == 16'hF100 && lb_be[1:0] == 2'b11) begin
				if (lb_wdata[15:0] == 16'h600D) result <= 1;
				else begin
					result <= 2;
					$display("FAIL: program reports failure, test %0d (%04h)",
					         lb_be[3:2] == 2'b11 ? lb_wdata[31:16] : mem[idx][31:16], lb_wdata[15:0]);
				end
			end
			if ({lb_addr[15:2], 2'b00} == 16'hF2C0 && lb_be[3:2] == 2'b11) pins_m1 <= lb_wdata[18:16];
			// $F130: a DMA-style poke, memory $3500 = data, $3502 = 0
			if ({lb_addr[15:2], 2'b00} == 16'hF130 && lb_be[3:2] == 2'b11) mem[16'h3500 >> 2] <= {lb_wdata[31:16], 16'h0000};
		end
		else lb_rdata <= mem[idx];
		lb_ack <= lb_req;
	end

	if (result == 1) begin
		$display("PASS %s mcycles=%0d beats=%0d clock-changes=%0d", prog, mcyc, beats, changes);
		$finish;
	end
	if (result == 2 || mcyc >= timeout || (dbg_halted && rsti_n)) begin
		if (result != 2) $display("FAIL %s: %s at mcycle %0d, pc %08h, beats %0d, clock-changes %0d", prog,
		                          dbg_halted ? "halted" : "timeout", mcyc, dbg_pc, beats, changes);
		else $display("FAIL %s", prog);
		$finish;
	end
end

endmodule
