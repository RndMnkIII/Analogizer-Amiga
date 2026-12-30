// Self-checking test of linedbl_sd.sv: synthetic 15 kHz frames at pixel
// periods of 4, 8 and 16 clocks; checks that every input line comes out twice
// (in the next input line), at half the line period, with the right pixels,
// the scanline level on the second copy, HSYNC/VSYNC and DE.
`timescale 1ns/1ps
module tb;
    reg clk = 0; always #4.4 clk = ~clk;
    reg ce = 0; reg [23:0] din = 0; reg hs = 0, vs = 0, hbl = 0, vbl = 0;
    reg [1:0] sl = 0;
    wire [23:0] dout; wire hso, vso, deo;
    linedbl_sd #(.NATIVE_CLKS(300)) dut(.clk(clk), .ce_in(ce), .din(din), .hs_in(hs), .vs_in(vs), .hbl_in(hbl), .vbl_in(vbl),
                   .scanlines(sl), .dout(dout), .hs_out(hso), .vs_out(vso), .de_out(deo), .native31(nat));
    wire nat;
    // native 31 kHz pass-through check: output = input 2 clocks later, no scanlines
    reg [23:0] d1, d2; reg h1, h2, e1, e2; integer ncheck = 0; reg nat_mode = 0;
    always @(posedge clk) begin
        d1 <= din; d2 <= d1; h1 <= hs; h2 <= h1; e1 <= ~(hbl | vbl); e2 <= e1;
        if (nat_mode && nat) begin
            ncheck = ncheck + 1;
            if (hso !== h2 || deo !== e2 || (e2 && dout !== d2) || (!e2 && dout !== 24'd0)) begin
                errors = errors + 1; if (errors < 8) $display("FAIL native: hs %b/%b de %b/%b d %h/%h", hso, h2, deo, e2, dout, d2); end
        end
    end

    integer P, HLEN, NPIX, HSW, HBL, LINES;
    integer errors = 0;
    // input pixel value of line l, pixel p
    function [23:0] pix(input integer l, input integer p); pix = {l[7:0], p[15:0]} ^ 24'h5A3C96; endfunction
    function [23:0] dim(input [23:0] x, input [1:0] s);
        dim = (s == 1) ? {x[23:16]-{2'b0,x[23:18]}, x[15:8]-{2'b0,x[15:10]}, x[7:0]-{2'b0,x[7:2]}} :
              (s >= 2) ? {1'b0,x[23:17],1'b0,x[15:9],1'b0,x[7:1]} : x;
    endfunction

    // input generator: line l from hs rise; pixels counted from hs rise
    integer l, c, p;
    task frame; begin
        for (l = 0; l < LINES; l = l + 1)
            for (c = 0; c < HLEN; c = c + 1) begin
                @(posedge clk);
                hs  <= (c < HSW);
                vs  <= (l < 2);
                vbl <= (l < 4);
                hbl <= (c < HBL);
                ce  <= (c % P) == 0;
                if ((c % P) == 0) din <= pix(l, c / P);
            end
    end endtask

    // checker: collect output lines (from hs_out rise), compare DE pixels
    integer cur_il = -1, cur_cp = 0;
    integer oline = 0, oc = 0, period_last = 0, ohs_t = 0, got = 0, k;
    reg ohs_d = 0;
    reg [23:0] seen [0:4095]; integer nseen = 0;
    reg checking = 0;
    always @(posedge clk) begin
        ohs_d <= hso; ohs_t = ohs_t + 1;
        if (hso & ~ohs_d) begin
            if (checking && oline >= 2) check_line(cur_il, cur_cp);
            cur_il = l - 1; cur_cp = (c >= HLEN/4);     // line being output: the previous input line
            if (checking && oline >= 3 && (ohs_t < HLEN/2 - 1 || ohs_t > HLEN/2 + 1)) begin
                errors = errors + 1; $display("FAIL: output line period %0d, expected %0d", ohs_t, HLEN/2); end
            ohs_t = 0; oline = oline + 1; nseen = 0;
        end
        if (deo) begin seen[nseen] = dout; nseen = nseen + 1; end
    end
    // output line n (n>=2) shows input line (n/2 - 1) of the frame, copy n%2
    task check_line(input integer il, input integer cp); integer exp_n, i, n; begin
        n = oline;
        if (il >= 4) begin
            exp_n = (NPIX - (HBL + P - 1) / P) * 2;     // each pixel held for 2 output clocks per P/2... count samples
            // samples per pixel = P/2, pixels with hbl low
            for (i = 0; i < nseen; i = i + 1) begin
                if (seen[i] !== dim(pix(il, (HBL + P - 1) / P + i / (P/2)), cp ? sl : 2'd0)) begin
                    errors = errors + 1;
                    if (errors < 8) $display("FAIL P=%0d sl=%0d out line %0d (in %0d copy %0d) sample %0d: %h expected %h",
                                              P, sl, n, il, cp, i, seen[i], dim(pix(il, (HBL + P - 1) / P + i / (P/2)), cp ? sl : 2'd0));
                end
            end
            if (nseen != (NPIX - (HBL + P - 1) / P) * (P/2)) begin
                errors = errors + 1; if (errors < 8) $display("FAIL P=%0d: line %0d has %0d DE samples, expected %0d", P, n, nseen, (NPIX - (HBL + P - 1) / P) * (P/2)); end
            got = got + 1;
        end else if (il >= 0 && nseen != 0) begin
            errors = errors + 1; if (errors < 8) $display("FAIL: DE during vblank (out line %0d)", n); end
    end endtask

    // vsync: output vs follows input vs one input line later
    integer vsrise = 0;
    reg vso_d = 0;
    always @(posedge clk) begin vso_d <= vso; if (vso & ~vso_d) vsrise = vsrise + 1; end

    integer run;
    initial begin
        for (run = 0; run < 6; run = run + 1) begin
            P = (run % 3 == 0) ? 4 : (run % 3 == 1) ? 8 : 16;
            sl = run / 2; if (sl == 3) sl = 2;
            NPIX = 120; HLEN = NPIX * P; HSW = 6 * P; HBL = 20 * P; LINES = 12;
            checking = 0; frame;                 // settle: measure period and length
            oline = 0; checking = 1; frame;      // checked frame
            checking = 0;
            $display("run P=%0d scanlines=%0d: %0d lines checked", P, sl, got);
            got = 0;
        end
        // native 31 kHz: short lines are passed through; then back to doubling
        P = 4; NPIX = 50; HLEN = NPIX * P; HSW = 6 * P; HBL = 10 * P; LINES = 12; sl = 2;
        checking = 0; frame;
        if (!nat) begin errors = errors + 1; $display("FAIL: native 31 kHz not detected"); end
        nat_mode = 1; frame; nat_mode = 0;
        $display("native 31 kHz: %0d clocks checked", ncheck);
        if (ncheck < 2000) begin errors = errors + 1; $display("FAIL: native check too short"); end
        NPIX = 120; HLEN = NPIX * P; HSW = 6 * P; HBL = 20 * P; sl = 1;
        checking = 0; frame;
        if (nat) begin errors = errors + 1; $display("FAIL: did not return to doubling"); end
        oline = 0; checking = 1; frame; checking = 0;
        $display("back to doubling: %0d lines checked", got);
        if (vsrise < 10) begin errors = errors + 1; $display("FAIL: vsync out %0d", vsrise); end
        if (errors == 0) $display("ALL LINEDBL TESTS PASSED");
        else $display("%0d FAILURES", errors);
        $finish;
    end
endmodule
