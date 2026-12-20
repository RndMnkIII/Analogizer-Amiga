//
// linedbl.sv  --  line doubler for the Analogizer SVGA output (no HQ2x)
//
// Replaces the Hq2x filter of the MiSTer scandoubler. The data path is the
// one the original Hq2x module had with its filter disabled (disable_hq2x=1):
// the current line is written into one line buffer while the previous one is
// read back from the other, every pixel is stored as a 2x2 block and read out
// at twice the pixel rate. The pattern detector, the blender, the rule table
// and the previous-line buffer of the original are gone, and so is the
// half-depth/mono option.
//
// The original design is Copyright (c) 2012-2013 Ludvig Strigeus and
// (c) 2017,2018 Sorgelig, GPL licensed. Only the buffering is kept here.
//
// Port timing is identical to Hq2x with disable_hq2x=1, so scandoubler_2 is
// unchanged apart from the module name. The pixel is always 24 bits.
//

// altera message_off 10030

module Dbl2x #(parameter LENGTH)
(
	input             clk,

	input             ce_in,
	input      [23:0] inputpixel,
	input             reset_frame,
	input             reset_line,

	input             ce_out,
	input       [1:0] read_y,
	input             hblank,
	output     [23:0] outpixel
);

localparam AWIDTH = $clog2(LENGTH)-1;
localparam DWIDTH = 23;
localparam DWIDTH1 = DWIDTH+1;

reg  [23:0] Curr0, Curr1, Curr2;

// Blend() passed the centre pixel through 4 ce_in stages; same latency here
reg  [23:0] e1, e2, e3, e4;
always @(posedge clk) if (ce_in) begin
	e1 <= Curr0; e2 <= e1; e3 <= e2; e4 <= e3;
end

reg [AWIDTH:0] offs;
reg  curbuf;
wire iobuf = !curbuf;

wire [DWIDTH:0] Curr21;

reg  [AWIDTH:0] wrin_addr2;
reg  [DWIDTH:0] wrpix;
reg             wrin_en;

dbl_in #(.LENGTH(LENGTH), .DWIDTH(DWIDTH)) dbl_in
(
	.clk(clk),

	.rdaddr(offs),
	.rdbuf(curbuf),
	.q(Curr21),

	.wraddr(wrin_addr2),
	.wrbuf(iobuf),
	.data(wrpix),
	.wren(wrin_en)
);

reg     [AWIDTH+1:0] read_x;
reg     [AWIDTH+1:0] wrout_addr;
reg                  wrout_en;
reg  [DWIDTH1*4-1:0] wrdata;
wire [DWIDTH1*4-1:0] outpixel_x4;
reg  [DWIDTH1*2-1:0] outpixel_x2;

assign outpixel = read_x[0] ? outpixel_x2[DWIDTH1*2-1:DWIDTH1] : outpixel_x2[DWIDTH:0];

dbl_buf #(.NUMWORDS(LENGTH*2), .AWIDTH(AWIDTH+1), .DWIDTH(DWIDTH1*4-1)) dbl_out
(
	.clock(clk),

	.rdaddress({read_x[AWIDTH+1:1],read_y[1]}),
	.q(outpixel_x4),

	.data(wrdata),
	.wraddress(wrout_addr),
	.wren(wrout_en)
);

always @(posedge clk) begin
	if(ce_out) begin
		if(read_x[0]) outpixel_x2 <= read_y[0] ? outpixel_x4[DWIDTH1*4-1:DWIDTH1*2] : outpixel_x4[DWIDTH1*2-1:0];
		if(~hblank & ~&read_x) read_x <= read_x + 1'd1;
		if(hblank) read_x <= 0;
	end
end

reg  [1:0] cyc;
always @(posedge clk) begin
	reg old_reset_line;
	reg old_reset_frame;
	reg [3:0] wrdata_finished;
	reg [AWIDTH+1:0] waddr;

	wrout_en <= 0;
	wrin_en  <= 0;

	if(ce_in) begin

		case(cyc)
			0: wrdata[DWIDTH:0]                   <= e4;
			1: wrdata[DWIDTH1+DWIDTH:DWIDTH1]     <= e4;
			2: wrdata[DWIDTH1*3+DWIDTH:DWIDTH1*3] <= e4;
			3: wrdata[DWIDTH1*2+DWIDTH:DWIDTH1*2] <= e4;
		endcase

		wrdata_finished <= wrdata_finished << 1;
		if(wrdata_finished[3]) begin
			wrout_en <= 1;
			wrout_addr <= waddr;
		end

		if(~&offs) begin
			if (cyc == 1) begin
				Curr2 <= Curr21;
				wrpix <= inputpixel;
				wrin_addr2 <= offs;
				wrin_en <= 1;
			end

			if(cyc==3) begin
				offs <= offs + 1'd1;
				waddr <= {offs, curbuf};
				wrdata_finished[0] <= 1;
			end
		end

		if(cyc==3) begin
			{Curr0, Curr1} <= {Curr1, Curr2};
		end

		cyc <= cyc + 1'b1;
		if(old_reset_line && ~reset_line) begin
			old_reset_frame <= reset_frame;
			offs <= 0;
			cyc <= 0;
			curbuf <= ~curbuf;
			{Curr0, Curr1, Curr2} <= '0;
			if(old_reset_frame & ~reset_frame) curbuf <= 0;
		end

		old_reset_line  <= reset_line;
	end
end

endmodule

////////////////////////////////////////////////////////////////////////////////////////////////////////

module dbl_in #(parameter LENGTH, parameter DWIDTH)
(
	input            clk,

	input [AWIDTH:0] rdaddr,
	input            rdbuf,
	output[DWIDTH:0] q,

	input [AWIDTH:0] wraddr,
	input            wrbuf,
	input [DWIDTH:0] data,
	input            wren
);

localparam AWIDTH = $clog2(LENGTH)-1;
wire  [DWIDTH:0] out[2];
assign q = out[rdbuf];

dbl_buf #(.NUMWORDS(LENGTH), .AWIDTH(AWIDTH), .DWIDTH(DWIDTH)) buf0(clk,data,rdaddr,wraddr,wren && (wrbuf == 0),out[0]);
dbl_buf #(.NUMWORDS(LENGTH), .AWIDTH(AWIDTH), .DWIDTH(DWIDTH)) buf1(clk,data,rdaddr,wraddr,wren && (wrbuf == 1),out[1]);

endmodule

module dbl_buf #(parameter NUMWORDS, parameter AWIDTH, parameter DWIDTH)
(
	input                 clock,
	input      [DWIDTH:0] data,
	input      [AWIDTH:0] rdaddress,
	input      [AWIDTH:0] wraddress,
	input                 wren,
	output reg [DWIDTH:0] q
);

reg [DWIDTH:0] ram[0:NUMWORDS-1];

always_ff@(posedge clock) begin
	if(wren) ram[wraddress] <= data;
	q <= ram[rdaddress];
end

endmodule
