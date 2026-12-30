`timescale 1ns/1ps
// Self-checking testbench for snac_ps2_minimig (iverilog -g2005)
module tb;
    reg clk_in = 0, clk_sys = 0;
    always #4.4 clk_in = ~clk_in;                        // ~113.5 MHz
    reg [1:0] dv = 0;
    always @(posedge clk_in) begin dv <= dv + 1; if (dv == 2'd3) clk_sys <= ~clk_sys; end // /8 toggle -> /... fine, sync
    // (clk_sys period = 8 clk_in periods here; the real core has 4; the logic does not care)

    reg        rst = 1;
    reg  [4:0] snac_type = 5'h00;
    // ps2_keyboard.vhd flag: a LEVEL, low while a byte is received, high after it
    reg        kbd_flag = 1; reg [7:0] kbd_code = 0;
    // same edge detector as openFPGA_Pocket_Analogizer_SNAC.sv
    reg        kbd_flag_d = 1;
    always @(posedge clk_in) kbd_flag_d <= kbd_flag;
    wire       kbd_new = kbd_flag & ~kbd_flag_d;
    reg        mouse_valid = 0; reg [2:0] mouse_btn = 0;
    reg signed [8:0] mouse_dx = 0, mouse_dy = 0;
    reg signed [4:0] mouse_dz = 0;
    reg        mouse_ready = 0;
    reg        hps_level = 0; reg [1:0] hps_type = 0; reg [7:0] hps_data = 0; reg [2:0] hps_btn = 0;
    wire       mm_level; wire [1:0] mm_type; wire [7:0] mm_data; wire [2:0] mm_btn;
    wire       km_on, mouse_on;

    wire kbd_caps;
    snac_ps2_minimig #(.TICK(400), .MAXSTEP(12), .CLAMP(64), .GAP(8)) dut (
        .clk_sys(clk_sys), .rst(rst), .clk_in(clk_in), .snac_type(snac_type),
        .kbd_new(kbd_new), .kbd_code(kbd_code),
        .mouse_valid(mouse_valid), .mouse_btn(mouse_btn), .mouse_dx(mouse_dx),
        .mouse_dy(mouse_dy), .mouse_dz(mouse_dz), .mouse_ready(mouse_ready),
        .hps_level(hps_level), .hps_type(hps_type), .hps_data(hps_data), .hps_btn(hps_btn),
        .mm_level(mm_level), .mm_type(mm_type), .mm_data(mm_data), .mm_btn(mm_btn),
        .kbd_caps(kbd_caps), .snac_km_on(km_on), .snac_mouse_on(mouse_on));

    //---------------------------------------------------------- Minimig model
    // exactly the counter logic of userio.v (type 0/1/wheel) + key capture
    reg [7:0] xcount = 0, ycount = 0, mouse0scr = 0; reg wheel = 0;
    reg old_level = 0;
    reg [9:0] evq [0:1023]; integer evn = 0; integer evt [0:1023];
    integer last_toggle = -1000; integer min_gap = 1000;
    integer cyc = 0;
    always @(posedge clk_sys) begin
        cyc <= cyc + 1;
        old_level <= mm_level;
        if (old_level ^ mm_level) begin
            if (last_toggle >= 0 && (cyc - last_toggle) < min_gap) min_gap = cyc - last_toggle;
            last_toggle = cyc;
            evq[evn] = {mm_type, mm_data}; evt[evn] = cyc; evn = evn + 1;
            if (mm_type == 0) begin wheel <= 0; xcount <= mm_data; end
            if (mm_type == 1) begin
                wheel <= 1;
                if (wheel) mouse0scr <= mouse0scr + mm_data; else ycount <= mm_data;
            end
        end
    end

    integer errors = 0;
    task fail(input [255:0] msg); begin errors = errors + 1; $display("FAIL: %0s (t=%0t)", msg, $time); end endtask

    task wait_sys(input integer n); begin repeat (n) @(posedge clk_sys); end endtask

    task ps2(input [7:0] c); begin
        @(posedge clk_in); kbd_flag <= 0;              // byte being received
        repeat (20) @(posedge clk_in);
        kbd_code <= c; kbd_flag <= 1;                  // stays high until the next byte
        wait_sys(60);
    end endtask

    task pkt(input [2:0] b, input signed [8:0] dx, input signed [8:0] dy, input signed [4:0] dz); begin
        @(posedge clk_in); mouse_btn <= b; mouse_dx <= dx; mouse_dy <= dy; mouse_dz <= dz; mouse_valid <= 1;
        @(posedge clk_in); mouse_valid <= 0;
    end endtask

    task hps(input [1:0] t, input [7:0] d); begin
        @(posedge clk_sys); hps_type <= t; hps_data <= d; hps_level <= ~hps_level;
        wait_sys(40);
    end endtask

    // expect event index i == {type,data}
    task expect_ev(input integer i, input [1:0] t, input [7:0] d); begin
        if (i >= evn) begin errors = errors + 1; $display("FAIL: event %0d missing (have %0d)", i, evn); end
        else if (evq[i] !== {t,d}) begin errors = errors + 1;
            $display("FAIL: event %0d = type %0d data %02x, expected type %0d data %02x", i, evq[i][9:8], evq[i][7:0], t, d); end
    end endtask

    integer base, i;
    initial begin
        wait_sys(10); rst = 0; wait_sys(10);

        //======================= 1. keyboard =============================
        $display("--- keyboard");
        snac_type = 5'h0E; wait_sys(10);
        base = evn;
        ps2(8'h1C); ps2(8'h1C); ps2(8'h1C);              // A + typematic repeats
        ps2(8'hF0); ps2(8'h1C);                          // A up
        ps2(8'hE0); ps2(8'h75);                          // Up arrow down
        ps2(8'hE0); ps2(8'hF0); ps2(8'h75);              // Up arrow up
        ps2(8'h12); ps2(8'h29); ps2(8'hF0); ps2(8'h29); ps2(8'hF0); ps2(8'h12);  // LShift, Space down/up, LShift up
        ps2(8'hE1); ps2(8'h14); ps2(8'h77); ps2(8'hE1); ps2(8'hF0); ps2(8'h14); ps2(8'hF0); ps2(8'h77); // Pause
        ps2(8'hAA); ps2(8'hFA);                          // BAT / ACK noise
        ps2(8'hE0); ps2(8'h14); ps2(8'hE0); ps2(8'hF0); ps2(8'h14);  // RCtrl
        ps2(8'h76);                                      // Esc
        ps2(8'h61);                                      // ISO <> key
        ps2(8'hE0); ps2(8'h12); ps2(8'hE0); ps2(8'h7C);  // PrtScr fake-shift + code: nothing
        ps2(8'hE0); ps2(8'h1F);                          // Left GUI -> Left Amiga
        wait_sys(200);
        expect_ev(base+0,2,8'h20); expect_ev(base+1,2,8'hA0);
        expect_ev(base+2,2,8'h4C); expect_ev(base+3,2,8'hCC);
        expect_ev(base+4,2,8'h60); expect_ev(base+5,2,8'h40); expect_ev(base+6,2,8'hC0); expect_ev(base+7,2,8'hE0);
        expect_ev(base+8,2,8'h63); expect_ev(base+9,2,8'hE3);
        expect_ev(base+10,2,8'h45); expect_ev(base+11,2,8'h2B);
        expect_ev(base+12,2,8'h66);
        if (evn != base+13) begin errors = errors + 1; $display("FAIL: keyboard produced %0d events, expected 13", evn-base); end
        $display("    %0d keyboard events", evn-base);

        // Caps Lock: toggles on each press (typematic and releases ignored)
        // press: on -> 62; release: nothing; typematic: nothing; press: off -> E2
        base = evn;
        if (kbd_caps !== 1'b0) fail("caps should start off");
        ps2(8'h58); ps2(8'h58); ps2(8'h58); ps2(8'hF0); ps2(8'h58);  // press, 2 typematic, release
        wait_sys(100);
        if (kbd_caps !== 1'b1) fail("caps should be on after the first press");
        ps2(8'h58); ps2(8'hF0); ps2(8'h58);                          // press, release
        wait_sys(100);
        if (kbd_caps !== 1'b0) fail("caps should be off after the second press");
        expect_ev(base+0,2,8'h62); expect_ev(base+1,2,8'hE2);
        if (evn != base+2) begin errors = errors + 1; $display("FAIL: caps lock produced %0d events, expected 2", evn-base); end
        $display("    caps lock: %0d events", evn-base);

        // keyboard ignored when SNAC type is not K&M
        snac_type = 5'h02; wait_sys(10); base = evn;
        ps2(8'h1C); ps2(8'hF0); ps2(8'h1C); wait_sys(100);
        if (evn != base) fail("keyboard bytes must be ignored for non-K&M SNAC type");
        // key held while disabled does not leave state behind
        snac_type = 5'h0C; wait_sys(10); base = evn;
        ps2(8'h1C); wait_sys(100);
        if (evn != base+1) fail("first make after re-enable lost");
        ps2(8'hF0); ps2(8'h1C); wait_sys(100);

        //======================= 2. hps passthrough ======================
        $display("--- hps passthrough");
        snac_type = 5'h00; base = evn;
        hps(2,8'h21); hps(2,8'hA1); hps(3,8'h4C); hps(0,8'h10); hps(1,8'h20); hps(0,8'h11); hps(1,8'h22);
        wait_sys(200);
        expect_ev(base+0,2,8'h21); expect_ev(base+1,2,8'hA1); expect_ev(base+2,3,8'h4C);
        expect_ev(base+3,0,8'h10); expect_ev(base+4,1,8'h20); expect_ev(base+5,0,8'h11); expect_ev(base+6,1,8'h22);
        if (xcount !== 8'h11 || ycount !== 8'h22) fail("dock mouse counters not forwarded");
        hps_btn = 3'b001; wait_sys(5);
        if (mm_btn !== 3'b001) fail("dock buttons not forwarded");

        //======================= 3. PS/2 mouse ===========================
        $display("--- mouse");
        snac_type = 5'h0E; mouse_ready = 1; wait_sys(20); base = evn;
        if (!mouse_on) fail("mouse should be active");
        // first packet: +5 right, 3 up  -> X=0x16, Y=0x22-3=0x1F
        pkt(3'b100, 9'sd5, 9'sd3, 5'sd0);
        wait_sys(1500);
        if (xcount !== 8'h16 || ycount !== 8'h1F) begin errors=errors+1; $display("FAIL: counters %02x %02x expected 16 1F", xcount, ycount); end
        expect_ev(base+0,0,8'h16); expect_ev(base+1,1,8'h1F);
        if (evn != base+2) fail("unexpected extra events after first packet");
        if (mm_btn !== 3'b101) begin errors=errors+1; $display("FAIL: buttons %b expected 101", mm_btn); end

        // big move: dx=+200 (clamped to 64) -> 12 per tick
        base = evn; pkt(3'b000, 9'sd200, 9'sd0, 5'sd0);
        wait_sys(400*8);
        begin : bigmove
            integer k; reg [7:0] prev; prev = 8'h16;
            for (k = base; k < evn; k = k + 1) if (evq[k][9:8] == 0) begin
                if ((evq[k][7:0] - prev) > 12) begin errors=errors+1; $display("FAIL: step %0d > 12", evq[k][7:0]-prev); end
                prev = evq[k][7:0];
            end
            if (prev !== 8'h16 + 8'd64) begin errors=errors+1; $display("FAIL: total X move %0d, expected 64 (clamp)", prev-8'h16); end
        end
        // negative move with wrap: dx=-30 -> X = 0x56-30 = 0x38; dy=-20 (down) -> +20
        base = evn; pkt(3'b000, -9'sd30, -9'sd20, 5'sd0);
        wait_sys(400*8);
        if (xcount !== 8'h38) begin errors=errors+1; $display("FAIL: X=%02x expected 38", xcount); end
        if (ycount !== 8'h1F+8'd20) begin errors=errors+1; $display("FAIL: Y=%02x expected %02x", ycount, 8'h1F+8'd20); end
        // wheel
        base = evn; pkt(3'b000, 9'sd0, 9'sd0, 5'sd2);
        wait_sys(1500);
        if (mouse0scr !== 8'd2) begin errors=errors+1; $display("FAIL: wheel=%0d expected 2", mouse0scr); end
        // X and Y sequences stay paired: every type-1 following a type-1 must be the wheel
        // dock mouse events dropped while PS/2 mouse is active
        base = evn; hps(0,8'h77); hps(1,8'h88); wait_sys(300);
        if (evn != base) fail("dock mouse events must be dropped while PS/2 mouse active");
        // dock keys still pass
        hps(2,8'h45); wait_sys(100);
        expect_ev(evn-1,2,8'h45);
        // mouse removed
        mouse_ready = 0; wait_sys(20);
        if (mouse_on) fail("mouse should be inactive");
        base = evn; pkt(3'b000, 9'sd9, 9'sd9, 5'sd0); wait_sys(1500);
        if (evn != base) fail("packets while mouse not ready must be ignored");
        hps(0,8'h90); hps(1,8'h91); wait_sys(100);
        if (xcount !== 8'h90 || ycount !== 8'h91) fail("dock mouse must resume");

        //======================= 4. spacing =============================
        $display("--- spacing: min gap between level toggles = %0d clk_sys cycles", min_gap);
        if (min_gap < 8) fail("toggles closer than GAP");

        if (errors == 0) $display("ALL TESTS PASSED (%0d events)", evn);
        else             $display("%0d FAILURES", errors);
        $finish;
    end
    initial begin #50_000_000; $display("TIMEOUT"); $finish; end
endmodule
