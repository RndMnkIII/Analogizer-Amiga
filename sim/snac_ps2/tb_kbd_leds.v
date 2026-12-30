// Self-checking test of ps2_kbd_leds.sv against a PS/2 keyboard model.
// The model detects the host request to send (clock held low, then data low),
// clocks in the frame (start, 8 data, parity, stop), drives the ACK bit and
// replies FA through a byte stream like the one ps2_keyboard.vhd delivers.
`timescale 1ns/1ps
module tb;
    reg clk = 0; always #10 clk = ~clk;          // 50 MHz
    localparam integer HZ = 50_000_000;
    reg rst = 1;

    // open-collector lines
    wire host_clk_oe, host_dat_oe;
    reg  dev_clk_low = 0, dev_dat_low = 0;
    wire kclk = ~(host_clk_oe | dev_clk_low);
    wire kdat = ~(host_dat_oe | dev_dat_low);

    reg  [2:0] leds = 3'b010;
    reg        rx_new = 0; reg [7:0] rx_code = 0;
    reg        hold = 0;
    wire       drive, busy;

    ps2_kbd_leds #(.CLK_HZ(HZ), .BOOT_TICKS(HZ/1000)) dut (
        .clk(clk), .rst(rst), .i_leds(leds), .i_rx_new(rx_new), .i_rx_code(rx_code),
        .i_hold(hold), .ps2_clk_i(kclk), .ps2_clk_oe(host_clk_oe), .ps2_dat_oe(host_dat_oe),
        .o_drive(drive), .o_busy(busy));

    integer errors = 0;
    reg [7:0] got [0:31]; integer ngot = 0;
    reg       present = 1;     // keyboard connected
    reg       nack_next = 0;   // reply FE once

    // keyboard -> host byte (only the decoded byte matters for the DUT)
    task kbd_send(input [7:0] b); begin
        #(1100_000);            // ~1.1 ms frame
        @(posedge clk); rx_code <= b; rx_new <= 1; @(posedge clk); rx_new <= 0;
    end endtask

    // device side of host -> device
    integer i; reg [10:0] fr;
    always begin
        @(negedge kclk);
        if (present && host_clk_oe) begin
            wait (!host_clk_oe); #(100);         // clock released (let the lines settle)
            if (!kdat) begin                     // data low: request to send
                #(20_000);
                for (i = 0; i < 10; i = i + 1) begin   // 8 data + parity + stop
                    dev_clk_low = 1; #(40_000); dev_clk_low = 0; #(20_000);
                    fr[i] = kdat; #(20_000);
                end
                dev_dat_low = 1;                      // ACK bit
                dev_clk_low = 1; #(40_000); dev_clk_low = 0; #(40_000);
                dev_dat_low = 0;
                if (^fr[8:0] !== 1'b1) begin errors = errors + 1; $display("FAIL: bad parity in %03x", fr); end
                if (fr[9] !== 1'b1)    begin errors = errors + 1; $display("FAIL: bad stop bit"); end
                got[ngot] = fr[7:0]; ngot = ngot + 1;
                $display("  keyboard got %02x (t=%0t ms)", fr[7:0], $time/1_000_000);
                if (nack_next) begin nack_next = 0; kbd_send(8'hFE); end
                else kbd_send(8'hFA);
            end
        end
    end

    task expect_bytes(input integer from, input [7:0] a, input [7:0] b); begin
        if (ngot < from + 2 || got[from] !== a || got[from+1] !== b) begin
            errors = errors + 1;
            $display("FAIL: expected %02x %02x at %0d, got %0d bytes", a, b, from, ngot);
        end
    end endtask

    initial begin
        #(200); rst = 0;
        // 1. boot: sends ED 02 (Num on)
        #(8_000_000);
        expect_bytes(0, 8'hED, 8'h02);
        if (busy) begin errors = errors + 1; $display("FAIL: still busy after boot"); end
        // 2. Caps on: ED 06
        leds = 3'b110; #(8_000_000);
        expect_bytes(2, 8'hED, 8'h06);
        // 3. keyboard replies FE once: the byte is resent
        nack_next = 1; leds = 3'b010; #(12_000_000);
        if (ngot != 7 || got[4] !== 8'hED || got[5] !== 8'hED || got[6] !== 8'h02) begin
            errors = errors + 1; $display("FAIL: resend after FE (ngot=%0d)", ngot); end
        // 4. BAT from the keyboard: LEDs resent
        kbd_send(8'hAA); #(8_000_000);
        expect_bytes(7, 8'hED, 8'h02);
        // 5. hold (mouse host busy): no start until released
        hold = 1; leds = 3'b110; #(5_000_000);
        if (ngot != 9) begin errors = errors + 1; $display("FAIL: sent while hold"); end
        hold = 0; #(8_000_000);
        expect_bytes(9, 8'hED, 8'h06);
        // 6. keyboard absent: gives up, lines released, not busy
        present = 0; leds = 3'b010; #(60_000_000);
        if (busy || drive || host_clk_oe || host_dat_oe) begin
            errors = errors + 1; $display("FAIL: lines not released with no keyboard"); end
        if (errors == 0) $display("ALL LED TESTS PASSED (%0d bytes)", ngot);
        else             $display("%0d FAILURES", errors);
        $finish;
    end
endmodule
