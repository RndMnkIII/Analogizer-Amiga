//------------------------------------------------------------------------------
// ps2_kbd_leds.sv - Sets the LEDs of the PS/2 keyboard on the Analogizer SNAC
//   KCLK = pin30, KDAT = bank0[7]. Emulated open collector: *_oe = 1 pulls the
//   line to 0, *_oe = 0 releases it (the adapter pull-up raises it).
//
//   Sends "ED <leds>" (Set/Reset LEDs) and waits for the FA acknowledge after
//   each byte. It sends when:
//     * the LED state changes,
//     * the keyboard reports BAT (AA: plugged in or reset),
//     * 0.5 s after reset (keyboard already connected at power-up).
//   With no keyboard (no clock or no FA) it gives up until the next AA or the
//   next change.
//
//   bank0 has one direction for KDAT, MDAT and the chained pad data, so while
//   this module drives the lines (o_drive) the caller must inhibit the mouse
//   (hold MCLK low) and pause the pad reader; and it must not start while the
//   mouse host is transmitting (i_hold). o_busy also covers the waits for the
//   keyboard replies: the caller must not pass keyboard bytes on while it is
//   set (they are our own frames and the FA replies).
//------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

module ps2_kbd_leds #(
    parameter integer CLK_HZ        = 48_000_000,
    parameter integer INHIBIT_TICKS = CLK_HZ / 10_000,     // 100 us request to send
    parameter integer FILTER_TICKS  = CLK_HZ / 1_000_000,  // 1 us glitch filter
    parameter integer CLOCK_TICKS   = CLK_HZ / 50,         // 20 ms: keyboard clock
    parameter integer REPLY_TICKS   = CLK_HZ / 40,         // 25 ms: FA reply
    parameter integer QUIET_TICKS   = CLK_HZ / 500,        // 2 ms with no keyboard byte
    parameter integer BOOT_TICKS    = CLK_HZ / 2           // 0.5 s after reset
)(
    input  wire       clk,
    input  wire       rst,

    input  wire [2:0] i_leds,       // {caps, num, scroll} = PS/2 LED bits [2:0]
    input  wire       i_rx_new,     // one-clk pulse per byte from the keyboard decoder
    input  wire [7:0] i_rx_code,
    input  wire       i_hold,       // mouse host transmitting: do not start

    input  wire       ps2_clk_i,    // KCLK level read on the pin
    output reg        ps2_clk_oe,   // 1 = pull KCLK low
    output reg        ps2_dat_oe,   // 1 = pull KDAT low
    output wire       o_drive,      // host driving the keyboard lines / frame in progress
    output wire       o_busy        // command in progress (includes waiting for FA)
);
    //------------------------------------------------------------- KCLK input
    reg [1:0]  clk_sync = 2'b11;
    reg        clk_f = 1'b1, clk_d = 1'b1;
    reg [15:0] filt = 16'd0;

    always @(posedge clk) begin
        clk_sync <= {clk_sync[0], ps2_clk_i};
        if (clk_sync[1] == clk_f)            filt <= 16'd0;
        else if (filt >= FILTER_TICKS[15:0]) begin clk_f <= clk_sync[1]; filt <= 16'd0; end
        else                                 filt <= filt + 16'd1;
        clk_d <= clk_f;
    end
    wire clk_fall = clk_d & ~clk_f;

    //------------------------------------------------------------- host -> keyboard
    // same frame engine as ps2_mouse.sv
    localparam [1:0] TX_IDLE = 2'd0, TX_REQUEST = 2'd1, TX_BITS = 2'd2;

    reg [1:0]  tx_state = TX_IDLE;
    reg [8:0]  tx_bits;                  // {odd parity, data}
    reg [3:0]  tx_n;
    reg [26:0] tx_t;
    reg        tx_start;                 // pulse: send tx_byte
    reg [7:0]  tx_byte;
    reg        tx_ok, tx_fail;           // end pulses

    always @(posedge clk) begin
        tx_ok   <= 1'b0;
        tx_fail <= 1'b0;
        if (rst) begin
            tx_state   <= TX_IDLE;
            ps2_clk_oe <= 1'b0;
            ps2_dat_oe <= 1'b0;
        end else begin
            case (tx_state)
                TX_IDLE: if (tx_start) begin
                    tx_bits    <= {~(^tx_byte), tx_byte};
                    tx_t       <= 27'd0;
                    ps2_clk_oe <= 1'b1;              // inhibit: request to send
                    tx_state   <= TX_REQUEST;
                end
                TX_REQUEST: begin
                    tx_t <= tx_t + 27'd1;
                    if (tx_t >= INHIBIT_TICKS[26:0]) begin
                        ps2_dat_oe <= 1'b1;          // start bit
                        ps2_clk_oe <= 1'b0;          // the keyboard generates the clock
                        tx_n       <= 4'd0;
                        tx_t       <= 27'd0;
                        tx_state   <= TX_BITS;
                    end
                end
                default: begin                       // TX_BITS
                    tx_t <= tx_t + 27'd1;
                    if (clk_fall) begin
                        tx_t <= 27'd0;
                        if (tx_n <= 4'd8) begin      // data and parity
                            ps2_dat_oe <= ~tx_bits[tx_n];
                            tx_n       <= tx_n + 4'd1;
                        end else if (tx_n == 4'd9) begin
                            ps2_dat_oe <= 1'b0;      // stop bit
                            tx_n       <= 4'd10;
                        end else begin               // ACK clock edge
                            tx_ok    <= 1'b1;
                            tx_state <= TX_IDLE;
                        end
                    end else if (tx_t >= CLOCK_TICKS[26:0]) begin
                        ps2_dat_oe <= 1'b0;          // no keyboard
                        tx_fail    <= 1'b1;
                        tx_state   <= TX_IDLE;
                    end
                end
            endcase
        end
    end

    assign o_drive = (tx_state != TX_IDLE) | ps2_clk_oe | ps2_dat_oe;

    //------------------------------------------------------------- command
    localparam [2:0] C_IDLE = 3'd0, C_TX_ED = 3'd1, C_ACK_ED = 3'd2,
                     C_TX_LED = 3'd3, C_ACK_LED = 3'd4;

    reg [2:0]  st = C_IDLE;
    reg [26:0] t = 27'd0;                // timer of the current step
    reg [26:0] quiet = 27'd0;            // time since the last keyboard byte
    reg        pending = 1'b0;           // LEDs must be (re)sent
    reg        booted = 1'b0;
    reg [2:0]  sent = 3'b000;            // LED state being sent / last sent
    reg [1:0]  retry = 2'd0;             // resends after FE

    always @(posedge clk) begin
        tx_start <= 1'b0;
        if (rst) begin
            st <= C_IDLE; t <= 27'd0; quiet <= 27'd0;
            pending <= 1'b0; booted <= 1'b0; sent <= 3'b000; retry <= 2'd0;
        end else begin
            t <= t + 27'd1;
            if (i_rx_new) quiet <= 27'd0;
            else if (quiet != {27{1'b1}}) quiet <= quiet + 27'd1;

            if (!booted && t >= BOOT_TICKS[26:0]) begin booted <= 1'b1; pending <= 1'b1; end
            if (i_leds != sent && st == C_IDLE) pending <= 1'b1;
            if (i_rx_new && i_rx_code == 8'hAA)  pending <= 1'b1;   // BAT: keyboard (re)started

            case (st)
                C_IDLE: if (pending && booted && !i_hold && quiet >= QUIET_TICKS[26:0]) begin
                    pending  <= 1'b0;
                    sent     <= i_leds;
                    retry    <= 2'd0;
                    tx_byte  <= 8'hED; tx_start <= 1'b1;
                    st <= C_TX_ED; t <= 27'd0;
                end
                C_TX_ED, C_TX_LED: begin
                    t <= 27'd0;
                    if (tx_ok)        st <= (st == C_TX_ED) ? C_ACK_ED : C_ACK_LED;
                    else if (tx_fail) st <= C_IDLE;                 // no keyboard: give up
                end
                C_ACK_ED, C_ACK_LED: begin
                    if (i_rx_new && i_rx_code == 8'hFA) begin
                        if (st == C_ACK_ED) begin
                            tx_byte <= {5'b00000, sent}; tx_start <= 1'b1;
                            st <= C_TX_LED; t <= 27'd0;
                        end else begin
                            st <= C_IDLE;                           // done
                        end
                    end else if (i_rx_new && i_rx_code == 8'hFE && retry != 2'd3) begin
                        retry    <= retry + 2'd1;                   // resend the same byte
                        tx_start <= 1'b1;
                        st <= (st == C_ACK_ED) ? C_TX_ED : C_TX_LED; t <= 27'd0;
                    end else if (t >= REPLY_TICKS[26:0]) begin
                        st <= C_IDLE;                               // no reply: give up
                    end
                end
                default: st <= C_IDLE;
            endcase
        end
    end

    assign o_busy = (st != C_IDLE) | o_drive;
endmodule
`default_nettype wire
