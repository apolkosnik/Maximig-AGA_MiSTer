//============================================================================
//  a4k_cpupll: the turbo CPU card's own clock (MAXIMIG_CPU_PLL)
//
//  The BeBox core's clocking (BeBox_MiSTer rtl/pll_cpu.v, pll_cpu_ctrl.sv,
//  GPL-3.0-or-later, (c) 2026 bender) applied to the A3640: the 68040 runs
//  from a PLL of its own, a 1200 MHz VCO (50 MHz x 24) divided by C0, and a
//  speed change rewrites only C0 through the PLL's reconfiguration port
//  (Intel AN-661) while the CPU's clock is stopped.  The motherboard, the
//  chipset and the timers keep their clocks; the card talks to the local
//  bus across a4k_lb_cdc.
//
//  The clock is stopped and started with a clock-control block on the
//  PLL's output (enable registered on the falling edge, so the CPU sees
//  only whole clock periods).  A change of speed:
//    1. pause: the enable drops (synchronised to the PLL's own clock); the
//       CPU stops between two of its clock edges, wherever it is.  Nothing
//       needs to drain: every signal the CPU shares with the motherboard is
//       a toggle handshake or a synchronised level, and those hold while
//       its clock is stopped.
//    2. the new VCO fraction K and C0 go into the PLL (mode, K, start, C
//       counter, start), then the controller waits for lock and settling;
//    3. the enable rises again.
//  The PLL is compiled at C0 = 21 (57.14 MHz, the timing analysis's clock);
//  the controller programs the OSD's speed after the first lock.
//
//  speed (the OSD's CPU setting, {cpu[7:6], cpu[1:0]}):
//    0000 25.00 MHz  (C0 48, A3640 stock)
//    0001 33.33 MHz  (C0 36)
//    0010 50.00 MHz  (C0 24)
//    0011 57.14 MHz  (C0 21)   timing-analysed clock
//    0100 40.00 MHz  (C0 30)
//    0101 66.67 MHz  (C0 18)   Turbo: beyond the timing analysis
//    0110 80.00 MHz  (C0 15)   Turbo
//    0111 100.0 MHz  (C0 12)   Turbo
//    1000 85.71 MHz  (C0 14)   Turbo
//    1001 92.31 MHz  (C0 13)   Turbo
//    1010 88.00 MHz  (C0 14, VCO 1232 MHz: K = .64)   Turbo
//    1011 54.00 MHz  (C0 23, VCO 1242 MHz: K = .84)   inside the timing analysis
//    other: 57.14 MHz
//  The VCO is 50 MHz x (24 + K/2^32): K = 1 (1200 MHz) except where shown.
//  (120 and 133 MHz, C0 10 and 9, were dropped: a DE10-Nano gave a yellow
//  screen at 100 MHz and a grey one at 92.3 MHz, so the finer steps below
//  them are the useful ones)
//  Above 57 MHz nothing is guaranteed: TimeQuest's worst-case model passes
//  the CPU at about 52 MHz.  An unlucky chip or a warm board computes wrong
//  results or crashes rather than refusing to run.
//============================================================================

module a4k_cpupll
(
	input            clk_50,       // the reference and the reconfiguration clock
	input            rst,
	input      [3:0] speed,        // any clock: synchronised and debounced here
	output           clk_cpu,      // the CPU's (gated) clock
	output reg       run = 1'b0,   // clk_50: the CPU's clock is running
	output reg [3:0] active = 4'd3 // clk_50: the speed the PLL is set to
);

// C0 for each setting: the divider of the 1200 MHz VCO
function automatic [8:0] c0_div(input [3:0] s);
	case (s)
		4'b0000: c0_div = 9'd48;
		4'b0001: c0_div = 9'd36;
		4'b0010: c0_div = 9'd24;
		4'b0100: c0_div = 9'd30;
		4'b0101: c0_div = 9'd18;
		4'b0110: c0_div = 9'd15;
		4'b0111: c0_div = 9'd12;
		4'b1000: c0_div = 9'd14;
		4'b1001: c0_div = 9'd13;
		4'b1010: c0_div = 9'd14;
		4'b1011: c0_div = 9'd23;
		default: c0_div = 9'd21;
	endcase
endfunction

// the VCO's fraction K (fractional mode: VCO = 50 MHz x (24 + K/2^32))
function automatic [31:0] frac_k(input [3:0] s);
	case (s)
		4'b1010: frac_k = 32'd2748779069;   // .64: 1232 MHz
		4'b1011: frac_k = 32'd3607772529;   // .84: 1242 MHz
		default: frac_k = 32'd1;            // 1200 MHz
	endcase
endfunction

// a setting as the PLL sees it: the unused codes are 57.14 MHz (0011)
function automatic [3:0] norm(input [3:0] s);
	norm = (s <= 4'b1011) ? s : 4'b0011;
endfunction

// the C counter register (AN-661): [22:18] counter, [17] odd-division duty
// correction, [16] bypass, [15:8] high count, [7:0] low count
function automatic [31:0] c0_word(input [3:0] s);
	reg [8:0] n, h, l;
	begin
		n  = c0_div(s);
		h  = (n + 9'd1) >> 1;
		l  = n >> 1;
		c0_word = {9'd0, 5'd0, n[0], 1'b0, h[7:0], l[7:0]};
	end
endfunction

wire        clk_raw, locked;
wire [63:0] reconfig_to_pll, reconfig_from_pll;
wire        cfg_waitrequest;
reg         cfg_write = 1'b0;
reg   [5:0] cfg_address = 6'd0;
reg  [31:0] cfg_data = 32'd0;

pll_cpu pll
(
	.refclk(clk_50),
	.rst(rst),
	.outclk_0(clk_raw),
	.locked(locked),
	.reconfig_to_pll(reconfig_to_pll),
	.reconfig_from_pll(reconfig_from_pll)
);

pll_cfg cfg
(
	.mgmt_clk(clk_50),
	.mgmt_reset(rst),
	.mgmt_waitrequest(cfg_waitrequest),
	.mgmt_read(1'b0),
	.mgmt_readdata(),
	.mgmt_write(cfg_write),
	.mgmt_address(cfg_address),
	.mgmt_writedata(cfg_data),
	.reconfig_to_pll(reconfig_to_pll),
	.reconfig_from_pll(reconfig_from_pll)
);

//////////////////////////////  the clock gate  ////////////////////////////

// on the PLL's own (ungated) clock: the pause request, synchronised; the
// gate's enable and the acknowledgement follow it.  While the PLL settles
// its output may be irregular, but these flip-flops' inputs are then
// constant (the request is held), so they keep their state.
reg pause = 1'b1;                       // clk_50: stop the CPU's clock
(* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
reg p_meta = 1'b1;
(* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
reg p_sync = 1'b1;
reg ena    = 1'b0;
always @(posedge clk_raw) begin
	p_meta <= pause;
	p_sync <= p_meta;
	ena    <= ~p_sync;
end

cyclonev_clkena #(
	.clock_type("Global Clock"),
	.ena_register_mode("falling edge"),
	.lpm_type("cyclonev_clkena")
) clkena (
	.inclk(clk_raw),
	.ena(ena),
	.enaout(),
	.outclk(clk_cpu)
);

//////////////////////////////  the controller  ////////////////////////////

// clk_50: the PLL's lock, the gate's state and the OSD's speed, synchronised
(* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
reg lk_meta = 1'b0;
(* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
reg lk_sync = 1'b0;
(* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
reg en_meta = 1'b0;
(* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
reg en_sync = 1'b0;
reg [3:0] sp_meta = 4'd3, sp_sync = 4'd3, sp_prev = 4'd3, sp_clean = 4'd3;
reg [3:0] sp_cnt = 4'd0;
always @(posedge clk_50) begin
	lk_meta <= locked;
	lk_sync <= lk_meta;
	en_meta <= ena;
	en_sync <= en_meta;
	// the speed word crosses as several bits: take it once it has held
	sp_meta <= speed;
	sp_sync <= sp_meta;
	sp_prev <= sp_sync;
	if (sp_sync != sp_prev) sp_cnt <= 4'd0;
	else if (sp_cnt != 4'd15) sp_cnt <= sp_cnt + 1'd1;
	else sp_clean <= sp_sync;
end

localparam [3:0] S_LOCK = 4'd0, S_IDLE = 4'd1, S_STOP = 4'd2, S_MODE = 4'd3, S_C0 = 4'd4,
                 S_START = 4'd5, S_BUSY = 4'd6, S_RELOCK = 4'd7, S_GO = 4'd8,
                 S_K = 4'd9, S_KSTART = 4'd10, S_KBUSY = 4'd11;
reg  [3:0] st = S_LOCK;
reg  [3:0] want = 4'd3;
reg [11:0] cnt = 12'd0;      // lock settling, 4096 clk_50 cycles (82 us)

always @(posedge clk_50) begin
	if (rst) begin
		st        <= S_LOCK;
		pause     <= 1'b1;
		run       <= 1'b0;
		cfg_write <= 1'b0;
		cnt       <= 12'd0;
		active    <= 4'd3;     // the compiled C0 (a reset reloads it)
	end
	else begin
		if (!cfg_waitrequest) cfg_write <= 1'b0;
		case (st)
			// the first lock (and after a reset): then set the OSD's speed
			S_LOCK: begin
				pause <= 1'b1;
				run   <= 1'b0;
				if (!lk_sync) cnt <= 12'd0;
				else if (cnt != 12'hFFF) cnt <= cnt + 1'd1;
				else begin
					cnt <= 12'd0;
					if (norm(sp_clean) != active) begin
						want <= norm(sp_clean);
						st   <= S_STOP;
					end
					else st <= S_GO;
				end
			end

			S_IDLE: begin
				run <= en_sync;
				if (norm(sp_clean) != active) begin
					want  <= norm(sp_clean);
					pause <= 1'b1;
					st    <= S_STOP;
				end
			end

			// the gate has closed: the CPU's clock is stopped
			S_STOP: if (!en_sync && !cfg_write) begin
				run         <= 1'b0;
				cfg_address <= 6'd0;           // mode: waitrequest
				cfg_data    <= 32'd0;
				cfg_write   <= 1'b1;
				st          <= S_MODE;
			end

			// the VCO first (K, then start), then C0 (then start)
			S_MODE: if (!cfg_write && !cfg_waitrequest) begin
				cfg_address <= 6'd7;           // K
				cfg_data    <= frac_k(want);
				cfg_write   <= 1'b1;
				st          <= S_K;
			end

			S_K: if (!cfg_write && !cfg_waitrequest) begin
				cfg_address <= 6'd2;           // start
				cfg_data    <= 32'd0;
				cfg_write   <= 1'b1;
				st          <= S_KSTART;
			end

			S_KSTART: if (!cfg_write && !cfg_waitrequest) st <= S_KBUSY;

			S_KBUSY: if (!cfg_waitrequest) begin
				cfg_address <= 6'd5;           // C0
				cfg_data    <= c0_word(want);
				cfg_write   <= 1'b1;
				st          <= S_C0;
			end

			S_C0: if (!cfg_write && !cfg_waitrequest) begin
				cfg_address <= 6'd2;           // start
				cfg_data    <= 32'd0;
				cfg_write   <= 1'b1;
				st          <= S_START;
			end

			S_START: if (!cfg_write && !cfg_waitrequest) begin
				cnt <= 12'd0;
				st  <= S_BUSY;
			end

			// the reconfiguration has run (waitrequest held it until done)
			S_BUSY: if (!cfg_waitrequest) begin
				active <= want;
				cnt    <= 12'd0;
				st     <= S_RELOCK;
			end

			S_RELOCK: begin
				if (!lk_sync) cnt <= 12'd0;
				else if (cnt != 12'hFFF) cnt <= cnt + 1'd1;
				else st <= S_GO;
			end

			S_GO: begin
				pause <= 1'b0;
				if (en_sync) begin
					run <= 1'b1;
					st  <= S_IDLE;
				end
			end

			default: st <= S_LOCK;
		endcase
	end
end

endmodule
