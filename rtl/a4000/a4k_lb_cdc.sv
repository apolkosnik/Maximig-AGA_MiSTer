//============================================================================
//  a4k_lb_cdc: the A3640's local-bus beat across two unrelated clocks
//
//  The turbo build (MAXIMIG_CPU_PLL) runs the 68040 and the A3640 bus
//  converter on their own reconfigurable PLL (a4k_cpupll), as the BeBox
//  core runs its CPUs: the CPU's clock no longer has any relation to the
//  motherboard's clk_57.  The card and the local bus already talk through
//  a toggle handshake (a4k_a3640 toggles lb_req with the beat's address,
//  lanes and data stable, a4k_lbus toggles lb_ack back with the read data,
//  the bus error and TCI), so the handshake is the crossing:
//
//  * lb_req goes through two flip-flops into clk_57; the beat's fields,
//    stable on the card's side since before the toggle and until the
//    acknowledgement returns, are registered at the same clk_57 edge that
//    passes the synchronised toggle on, so a4k_lbus sees a clean beat.
//  * lb_ack's toggle is registered on clk_57 together with the read data
//    (the first clk_57 cycle it differs), then goes through two flip-flops
//    into the CPU's clock, where the data is registered with it again.
//
//  Neither side's payload changes while the other side may sample it, so
//  only the toggles' first flip-flops can go metastable (Maximig_turbo.sdc:
//  false paths to *_meta, bounded max delays for the payload).
//  The card's clock can stop at any time (a PLL reconfiguration pauses it):
//  the synchronisers on its side simply hold.
//============================================================================

module a4k_lb_cdc
(
	// the card's side (a4k_a3640), on the CPU's clock
	input             clk_c,
	input             c_req,
	output reg        c_ack = 1'b0,
	input      [31:2] c_addr,
	input       [3:0] c_be,
	input             c_we,
	input      [31:0] c_wdata,
	input             c_line,
	input       [1:0] c_beat,
	input       [1:0] c_tt,
	input       [2:0] c_tm,
	output reg [31:0] c_rdata,
	output reg        c_berr,
	output reg        c_ci,

	// the motherboard's side (a4k_lbus), on clk_57
	input             clk_m,
	output reg        m_req = 1'b0,
	input             m_ack,
	output reg [31:2] m_addr,
	output reg  [3:0] m_be,
	output reg        m_we,
	output reg [31:0] m_wdata,
	output reg        m_line,
	output reg  [1:0] m_beat,
	output reg  [1:0] m_tt,
	output reg  [2:0] m_tm,
	input      [31:0] m_rdata,
	input             m_berr,
	input             m_ci
);

// the request: card -> motherboard
(* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
reg req_meta = 1'b0;
(* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
reg req_sync = 1'b0;

always @(posedge clk_m) begin
	req_meta <= c_req;
	req_sync <= req_meta;
	if (req_sync != m_req) begin
		m_addr  <= c_addr;
		m_be    <= c_be;
		m_we    <= c_we;
		m_wdata <= c_wdata;
		m_line  <= c_line;
		m_beat  <= c_beat;
		m_tt    <= c_tt;
		m_tm    <= c_tm;
		m_req   <= req_sync;
	end
end

// the acknowledgement: motherboard -> card
reg        ack_m = 1'b0;
reg [31:0] rdata_m;
reg        berr_m, ci_m;

always @(posedge clk_m) begin
	if (m_ack != ack_m) begin
		rdata_m <= m_rdata;
		berr_m  <= m_berr;
		ci_m    <= m_ci;
		ack_m   <= m_ack;
	end
end

(* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
reg ack_meta = 1'b0;
(* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
reg ack_sync = 1'b0;

always @(posedge clk_c) begin
	ack_meta <= ack_m;
	ack_sync <= ack_meta;
	if (ack_sync != c_ack) begin
		c_rdata <= rdata_m;
		c_berr  <= berr_m;
		c_ci    <= ci_m;
		c_ack   <= ack_sync;
	end
end

endmodule
