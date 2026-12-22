// Equivalence test: original cpu_cache_new (one-step read hit) and the
// cache-fix version (READ + READ2), each driven by the same operation list and
// each checked against a reference memory. Also measures read latencies.
`timescale 1ns/1ps

module harness #(parameter NEW = 0, parameter NOPS = 1) (input clk, input rst, output reg done = 0);
    // operation list (filled by tb)
    reg [3:0]  op_t  [0:NOPS-1];   // 0 read, 1 write, 2 snoop, 3 clear
    reg [7:0]  op_a  [0:NOPS-1];   // word index {tag[2:0], idx[2:0], blk[1:0]}
    reg [15:0] op_d  [0:NOPS-1];
    reg [1:0]  op_bs [0:NOPS-1];
    reg        op_ir [0:NOPS-1];
    reg        op_inh[0:NOPS-1];
    reg [7:0]  op_sa [0:NOPS-1];   // concurrent snoop address (other row) during a read, 0 = none
    reg [15:0] op_sd [0:NOPS-1];

    reg [15:0] rmem [0:255];        // reference memory (also the SDRAM contents)
    integer i;
    initial for (i = 0; i < 256; i = i + 1) rmem[i] = 16'h0000;

    // cache ports
    reg        cs = 0, we = 0, ir = 0, inh = 0;
    reg [7:0]  a = 0;
    reg [15:0] dw = 0;
    reg [1:0]  bs = 2'b11;
    reg [3:0]  ctrl = 4'b0001;
    reg        snp = 0; reg [7:0] sa = 0; reg [15:0] sd = 0; reg [1:0] sbs = 2'b11;
    wire [28:1] adr  = {15'd0, a[7:5], 5'd0, a[4:2], a[1:0]};   // tag 0..7, idx 0..7
    wire [28:1] sadr = {15'd0, sa[7:5], 5'd0, sa[4:2], sa[1:0]};
    wire [15:0] dr; wire ack, wb_en, rreq;
    reg  [15:0] sdr_d = 0; reg sdr_ack = 0;

    generate if (NEW) begin : g
        cpu_cache_new c (.clk(clk), .rst(rst), .cpu_cache_ctrl(ctrl), .cache_inhibit(inh),
            .cpu_cs(cs), .cpu_adr(adr), .cpu_bs(bs), .cpu_we(we), .cpu_ir(ir), .cpu_dr(~ir & ~we),
            .cpu_dat_w(dw), .cpu_dat_r(dr), .cpu_ack(ack), .wb_en(wb_en),
            .sdr_dat_r(sdr_d), .sdr_read_req(rreq), .sdr_read_ack(sdr_ack),
            .snoop_act(snp), .snoop_adr(sadr), .snoop_dat_w(sd), .snoop_bs(sbs));
    end else begin : g
        cpu_cache_orig c (.clk(clk), .rst(rst), .cpu_cache_ctrl(ctrl), .cache_inhibit(inh),
            .cpu_cs(cs), .cpu_adr(adr), .cpu_bs(bs), .cpu_we(we), .cpu_ir(ir), .cpu_dr(~ir & ~we),
            .cpu_dat_w(dw), .cpu_dat_r(dr), .cpu_ack(ack), .wb_en(wb_en),
            .sdr_dat_r(sdr_d), .sdr_read_req(rreq), .sdr_read_ack(sdr_ack),
            .snoop_act(snp), .snoop_adr(sadr), .snoop_dat_w(sd), .snoop_bs(sbs));
    end endgenerate

    // SDRAM: line fill of 4 words, requested word first, wrapping; 1 word every 2 clocks
    integer k;
    always @(posedge clk) begin
        if (rreq && !rst) begin : fill
            reg [7:0] base; base = a;
            repeat (5) @(posedge clk);
            for (k = 0; k < 4; k = k + 1) begin
                sdr_d   <= rmem[{base[7:2], base[1:0] + k[1:0]}];
                sdr_ack <= 1;
                @(posedge clk); sdr_ack <= 0;
                @(posedge clk);
            end
        end
    end

    task wmerge(input [7:0] w, input [15:0] d, input [1:0] b); begin
        if (b[1]) rmem[w][15:8] = d[15:8];
        if (b[0]) rmem[w][7:0]  = d[7:0];
    end endtask

    integer errors = 0, nrd = 0, rd_cycles = 0, nfast = 0, fast_cycles = 0, t, n;
    reg [15:0] exp; reg missed;
    always @(posedge clk) ;
    initial begin
        @(negedge rst); repeat (600) @(posedge clk);
        for (n = 0; n < NOPS; n = n + 1) begin
            case (op_t[n])
            0: begin // read
                a <= op_a[n]; ir <= op_ir[n]; inh <= op_inh[n]; we <= 0; exp = rmem[op_a[n]];
                @(posedge clk); cs <= 1; t = 0; missed = 0;
                fork
                    begin : waitack
                        while (!ack) begin @(posedge clk); t = t + 1; if (rreq) missed = 1; end
                    end
                    begin : snoop_during
                        if (op_sa[n] != 0) begin
                            @(posedge clk);
                            sa <= op_sa[n]; sd <= op_sd[n]; sbs <= 2'b11; snp <= 1;
                            wmerge(op_sa[n], op_sd[n], 2'b11);
                            repeat (4) @(posedge clk); snp <= 0;
                            repeat (8) @(posedge clk);      // chipAddr held (see below)
                        end
                    end
                join
                if (dr !== exp) begin
                    errors = errors + 1;
                    if (errors < 10) $display("%s FAIL op %0d: read %02x got %04x expected %04x", NEW ? "new " : "orig", n, op_a[n], dr, exp);
                end
                nrd = nrd + 1; rd_cycles = rd_cycles + t;
                if (!missed) begin nfast = nfast + 1; fast_cycles = fast_cycles + t; end
                @(posedge clk); cs <= 0; inh <= 0;
                repeat (1 + (n % 3)) @(posedge clk);
            end
            1: begin // write (write-through: memory updated by the write buffer)
                a <= op_a[n]; dw <= op_d[n]; bs <= op_bs[n]; we <= 1; ir <= 0;
                @(posedge clk); cs <= 1; wmerge(op_a[n], op_d[n], op_bs[n]);
                // the CPU holds the write until the write buffer takes it (wb_en)
                @(posedge clk); while (!wb_en) @(posedge clk);
                repeat (1 + (n % 3)) @(posedge clk);
                cs <= 0; we <= 0; bs <= 2'b11;
                repeat (2) @(posedge clk);
            end
            2: begin // chipset write seen by the snoop port
                sa <= op_a[n]; sd <= op_d[n]; sbs <= op_bs[n]; snp <= 1;
                wmerge(op_a[n], op_d[n], op_bs[n]);
                repeat (4) @(posedge clk); snp <= 0;
                // the chipset keeps chipAddr/chipWR until its next bus cycle
                // (~16 clk_114); the snoop machine finishes inside that time
                repeat (8) @(posedge clk);
            end
            3: begin // cache clear (CACR bit 3)
                ctrl[3] <= 1; repeat (3) @(posedge clk); ctrl[3] <= 0;
                repeat (600) @(posedge clk);
            end
            endcase
        end
        $display("%s: %0d reads, %0d errors, mean read %0.2f clk, mean hit %0.2f clk (%0d hits)",
                 NEW ? "cache-fix" : "original ", nrd, errors, rd_cycles*1.0/nrd,
                 nfast ? fast_cycles*1.0/nfast : 0.0, nfast);
        done <= 1;
    end
endmodule

module tb;
    localparam NOPS = 20000;
    reg clk = 0; always #4.4 clk = ~clk;
    reg rst = 1;
    wire d0, d1;
    harness #(.NEW(0), .NOPS(NOPS)) h0 (.clk(clk), .rst(rst), .done(d0));
    harness #(.NEW(1), .NOPS(NOPS)) h1 (.clk(clk), .rst(rst), .done(d1));
    integer n, seed = 12345, r; reg [7:0] w, s;
    initial if ($value$plusargs("seed=%d", seed)) ;
    initial begin
        for (n = 0; n < NOPS; n = n + 1) begin
            r = $unsigned($random(seed)) % 100;
            w = $random(seed);
            s = $random(seed);
            if (s[4:2] == w[4:2]) s[4:2] = s[4:2] + 3'd1;          // concurrent snoop: other row
            h0.op_t[n] = (r < 60) ? 0 : (r < 80) ? 1 : (r < 99) ? 2 : 3;
            h0.op_a[n] = w; h0.op_d[n] = $random(seed); h0.op_bs[n] = 1 + ($unsigned($random(seed)) % 3);
            h0.op_ir[n] = $random(seed); h0.op_inh[n] = ($unsigned($random(seed)) % 10) == 0;
            h0.op_sa[n] = (($unsigned($random(seed)) % 4) == 0) ? (s | 8'h01) : 8'h00;
            h0.op_sd[n] = $random(seed);
            h1.op_t[n] = h0.op_t[n]; h1.op_a[n] = h0.op_a[n]; h1.op_d[n] = h0.op_d[n]; h1.op_bs[n] = h0.op_bs[n];
            h1.op_ir[n] = h0.op_ir[n]; h1.op_inh[n] = h0.op_inh[n]; h1.op_sa[n] = h0.op_sa[n]; h1.op_sd[n] = h0.op_sd[n];
        end
        repeat (5) @(posedge clk); rst = 0;
        wait (d0 && d1);
        if (h0.errors == 0 && h1.errors == 0) $display("CACHE EQUIVALENCE PASSED");
        else $display("CACHE EQUIVALENCE FAILED");
        $finish;
    end
endmodule
