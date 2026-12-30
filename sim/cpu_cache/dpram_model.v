// Behavioural model of the cache's dpram (bram.vhd, altsyncram BIDIR_DUAL_PORT):
// registered address and write, unregistered output, read-during-write on the
// same port returns the new data, mixed ports return the old data.
module dpram #(parameter addr_width = 8, parameter data_width = 8) (
    input                       clock,
    input  [addr_width-1:0]     address_a,
    input  [data_width-1:0]     data_a,
    input                       wren_a,
    output [data_width-1:0]     q_a,
    input  [addr_width-1:0]     address_b,
    input  [data_width-1:0]     data_b,
    input                       wren_b,
    output [data_width-1:0]     q_b
);
    reg [data_width-1:0] mem [0:(1<<addr_width)-1];
    reg [data_width-1:0] ra, rb;
    integer i;
    initial for (i = 0; i < (1<<addr_width); i = i + 1) mem[i] = {data_width{1'b0}};
    always @(posedge clock) begin
        ra <= wren_a ? data_a : mem[address_a];
        rb <= wren_b ? data_b : mem[address_b];
        if (wren_a) mem[address_a] <= data_a;
        if (wren_b) mem[address_b] <= data_b;
    end
    assign q_a = ra;
    assign q_b = rb;
endmodule
