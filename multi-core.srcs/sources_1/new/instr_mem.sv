`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: Cal Poly SLO
// Module Name: instr_mem
//////////////////////////////////////////////////////////////////////////////////
module instr_mem #(
    parameter MEM_DEPTH = 4096
)(
    input  logic [31:0] addr,
    output logic [31:0] dout
);
    logic [31:0] mem [0:MEM_DEPTH-1];

    initial $readmemh("parallel_sum.mem", mem);

    assign dout = mem[addr[31:2]];

endmodule