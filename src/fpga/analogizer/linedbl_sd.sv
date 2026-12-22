//------------------------------------------------------------------------------
// linedbl_sd.sv - Minimal line doubler (15 kHz -> 31 kHz) with scanlines
//   for the Analogizer SVGA output. No filters: each input line is stored once
//   and output twice at double rate during the next input line.
//
//   * One buffer of 2 x 2048 words: {hblank, vblank, rgb[23:0]}, written at the
//     input pixel enable from the start of each input HSYNC, read twice at
//     twice the input pixel rate (output line period = input line period / 2).
//   * The input pixel period and line length are measured in clocks, so the
//     7/14/28 MHz Amiga pixel rates all work (the period must be even).
//   * Output HSYNC is half as wide as the input one; VSYNC is delayed by one
//     input line together with the picture.
//   * Interlaced input: each field is doubled on its own (bob).
//   * Scanlines on the second copy of each line: 0, 25 or 50 %.
//   * Native 31 kHz input (Amiga productivity / multiscan / DblPAL / DblNTSC
//     modes): detected from the measured line length (shorter than
//     NATIVE_CLKS for 4 lines in a row) and passed through without doubling
//     and without scanlines; back to doubling after 4 longer lines.
//------------------------------------------------------------------------------
`default_nettype none

module linedbl_sd #(
    parameter integer AW = 11,             // 2^AW pixels per line (2048)
    parameter integer NATIVE_CLKS = 5400   // line shorter than this: native 31 kHz
                                           // (113.5 MHz: 15 kHz = 7264, 31 kHz = 3632)
)(
    input  wire        clk,
    input  wire        ce_in,              // one-clock input pixel enable
    input  wire [23:0] din,
    input  wire        hs_in,              // active high
    input  wire        vs_in,              // active high
    input  wire        hbl_in,             // active high
    input  wire        vbl_in,             // active high
    input  wire  [1:0] scanlines,          // 0 none, 1 25 %, 2 50 %

    output reg  [23:0] dout = 24'd0,
    output reg         hs_out = 1'b0,      // active high
    output reg         vs_out = 1'b0,      // active high
    output reg         de_out = 1'b0,
    output reg         native31 = 1'b0     // input is already 31 kHz (passed through)
);
    //------------------------------------------------------------- input side
    reg          hs_d = 1'b0;
    reg          wbank = 1'b0;
    reg [AW-1:0] waddr = {AW{1'b0}};
    reg  [15:0]  hcnt = 16'd0;             // clocks since the line start
    reg  [15:0]  hlen = 16'd0;             // clocks per input line
    reg  [15:0]  hsw  = 16'd0;             // input HSYNC width in clocks
    reg  [15:0]  hsw_cnt = 16'd0;
    reg   [5:0]  pcnt = 6'd0;              // clocks since the last pixel enable
    reg   [5:0]  pper = 6'd4;              // input pixel period in clocks
    reg          vs_line = 1'b0;           // VSYNC of the line being written
    reg          line_start = 1'b0;
    reg   [1:0]  nat_cnt = 2'd0;

    wire hs_rise = hs_in & ~hs_d;

    always @(posedge clk) begin
        hs_d       <= hs_in;
        line_start <= 1'b0;
        hcnt       <= hcnt + 16'd1;
        pcnt       <= (pcnt == 6'h3F) ? pcnt : pcnt + 6'd1;
        if (ce_in) begin
            pcnt <= 6'd1;
            if (pcnt > 6'd1 && pcnt < 6'd40) pper <= pcnt;
        end
        if (hs_in) hsw_cnt <= hsw_cnt + 16'd1;

        if (hs_rise) begin
            hlen       <= hcnt;
            hcnt       <= 16'd1;
            hsw_cnt    <= 16'd1;
            wbank      <= ~wbank;
            waddr      <= {AW{1'b0}};
            vs_line    <= vs_in;
            line_start <= 1'b1;
        end else if (ce_in && waddr != {AW{1'b1}}) begin
            waddr <= waddr + 1'd1;
        end
        if (~hs_in & hs_d) hsw <= hsw_cnt;
        // native 31 kHz detection with hysteresis (4 lines)
        if (hs_rise) begin
            if ((hcnt < NATIVE_CLKS[15:0]) != native31) begin
                if (nat_cnt == 2'd3) begin native31 <= ~native31; nat_cnt <= 2'd0; end
                else nat_cnt <= nat_cnt + 2'd1;
            end else nat_cnt <= 2'd0;
        end
    end

    // line buffer (inferred block RAM, one write and one read port)
    reg [25:0] buffer [0:(2<<AW)-1];
    reg [AW:0] wa;
    reg [25:0] wd;
    reg        we = 1'b0;
    always @(posedge clk) begin
        we <= ce_in;
        wa <= {wbank, waddr};
        wd <= {hbl_in, vbl_in, din};
        if (we) buffer[wa] <= wd;
    end

    //------------------------------------------------------------- output side
    reg  [15:0]  ocnt = 16'd0;             // clocks since the output line start
    reg  [15:0]  half = 16'd0;             // output line period
    reg  [15:0]  ohsw = 16'd0;
    reg   [4:0]  ophase = 5'd0;
    reg   [4:0]  operiod = 5'd1;           // output pixel period - 1
    reg [AW-1:0] raddr = {AW{1'b0}};
    reg          rbank = 1'b0;
    reg          second = 1'b0;            // second copy of the line
    reg          vs_o = 1'b0;
    reg          rd_en = 1'b0;
    reg          rd_second = 1'b0;
    reg  [25:0]  q;

    always @(posedge clk) begin
        rd_en  <= 1'b0;
        ocnt   <= ocnt + 16'd1;
        ophase <= (ophase == operiod) ? 5'd0 : ophase + 5'd1;
        if (ophase == 5'd0) begin
            rd_en <= 1'b1;
            if (raddr != {AW{1'b1}}) raddr <= raddr + 1'd1;
        end

        if (line_start || (!second && ocnt == half)) begin
            // first copy at the input line start (bank just completed),
            // second copy half a line later
            second  <= ~line_start;
            if (line_start) begin
                rbank   <= ~wbank;     // wbank has already toggled
                half    <= hlen >> 1;
                ohsw    <= hsw >> 1;
                operiod <= pper[5:1] - 5'd1;
                vs_o    <= vs_line;
            end
            ocnt   <= 16'd1;
            ophase <= 5'd1;
            raddr  <= {{AW-1{1'b0}}, 1'b1};
            rd_en  <= 1'b1;
        end
    end

    reg [AW:0] ra_q;
    always @(posedge clk) begin
        ra_q <= {rbank, (line_start || (!second && ocnt == half)) ? {AW{1'b0}} : raddr};
        q    <= buffer[ra_q];
    end

    // output: q is valid two clocks after the address; syncs follow ocnt.
    // native 31 kHz: the input is passed through (same 2-clock latency)
    reg  [1:0] sec_d;
    reg [15:0] ocnt_d1, ocnt_d2;
    reg [23:0] bp_d;
    reg        bp_hs, bp_vs, bp_de;
    always @(posedge clk) begin
        sec_d   <= {sec_d[0], second};
        ocnt_d1 <= ocnt; ocnt_d2 <= ocnt_d1;
        bp_d    <= din; bp_hs <= hs_in; bp_vs <= vs_in; bp_de <= ~(hbl_in | vbl_in);
        if (native31) begin
            hs_out <= bp_hs;
            vs_out <= bp_vs;
            de_out <= bp_de;
            dout   <= bp_de ? bp_d : 24'd0;
        end else begin
            hs_out <= (ocnt_d2 <= ohsw) && (ohsw != 16'd0);
            vs_out <= vs_o;
            de_out <= ~(q[25] | q[24]);
            if (q[25] | q[24])
                dout <= 24'd0;
            else if (sec_d[1] && scanlines == 2'd1)       // 75 %
                dout <= {q[23:16] - {2'b00, q[23:18]}, q[15:8] - {2'b00, q[15:10]}, q[7:0] - {2'b00, q[7:2]}};
            else if (sec_d[1] && scanlines[1])            // 50 %
                dout <= {1'b0, q[23:17], 1'b0, q[15:9], 1'b0, q[7:1]};
            else
                dout <= q[23:0];
        end
    end
endmodule
`default_nettype wire
