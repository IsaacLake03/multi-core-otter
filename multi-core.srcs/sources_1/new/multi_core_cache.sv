`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Module Name: multi_core_cache
//////////////////////////////////////////////////////////////////////////////////

module multi_core_cache #(
    parameter L1_LINES = 32,
    parameter L2_LINES = 1024,
    parameter ADDR_WIDTH = 32
)(
    input i_clk,
    input i_rst,

    input  [31:0] C0_data_addr,  input  [31:0] C0_data_in,
    input         C0_mem_read,   input         C0_mem_write,  input  [1:0] C0_mem_size,
    output [31:0] C0_data_out,   output        C0_stall,      output       C0_data_valid,

    input  [31:0] C1_data_addr,  input  [31:0] C1_data_in,
    input         C1_mem_read,   input         C1_mem_write,  input  [1:0] C1_mem_size,
    output [31:0] C1_data_out,   output        C1_stall,      output       C1_data_valid,

    input  [31:0] C2_data_addr,  input  [31:0] C2_data_in,
    input         C2_mem_read,   input         C2_mem_write,  input  [1:0] C2_mem_size,
    output [31:0] C2_data_out,   output        C2_stall,      output       C2_data_valid,

    input  [31:0] C3_data_addr,  input  [31:0] C3_data_in,
    input         C3_mem_read,   input         C3_mem_write,  input  [1:0] C3_mem_size,
    output [31:0] C3_data_out,   output        C3_stall,      output       C3_data_valid
);

    //------------------L1/L2 WIRES----------------//
    wire        L2_req   [0:3];
    wire        L2_write [0:3];
    wire [31:0] L2_addr0;
    wire [31:0] L2_addr1;
    wire [31:0] L2_addr2;
    wire [31:0] L2_addr3;
    wire [255:0] L2_data_to0;
    wire [255:0] L2_data_to1;
    wire [255:0] L2_data_to2;
    wire [255:0] L2_data_to3;
    wire [255:0] L2_data_from0;
    wire [255:0] L2_data_from1;
    wire [255:0] L2_data_from2;
    wire [255:0] L2_data_from3;
    wire        L2_ready     [0:3];

    //------------------COHERENCE BROADCAST----------------//
    wire [31:0] inv_addr;
    wire [1:0]  inv_id;
    wire        inv_valid;

    //------------------L1 CACHES----------------//
    otter_cache #(.CACHE_LINES(L1_LINES),.ADDR_WIDTH(ADDR_WIDTH)) L1_0 (
        .i_clk(i_clk),.i_rst(i_rst),.usr_id(2'd0),
        .data_addr(C0_data_addr),.data_in_otter(C0_data_in),
        .mem_read(C0_mem_read),.mem_write(C0_mem_write),.mem_size(C0_mem_size),
        .data_out_otter(C0_data_out),.stall(C0_stall),.data_valid(C0_data_valid),
        .data_in_L2(L2_data_from0),.L2_ready(L2_ready[0]),.L2_response(2'b01),
        .data_out_L2(L2_data_to0),.L2_addr(L2_addr0),
        .L2_req(L2_req[0]),.L2_write(L2_write[0]),
        .snoop_inv_addr(inv_addr),.snoop_inv_valid(inv_valid),.snoop_id(inv_id));

    otter_cache #(.CACHE_LINES(L1_LINES),.ADDR_WIDTH(ADDR_WIDTH)) L1_1 (
        .i_clk(i_clk),.i_rst(i_rst),.usr_id(2'd1),
        .data_addr(C1_data_addr),.data_in_otter(C1_data_in),
        .mem_read(C1_mem_read),.mem_write(C1_mem_write),.mem_size(C1_mem_size),
        .data_out_otter(C1_data_out),.stall(C1_stall),.data_valid(C1_data_valid),
        .data_in_L2(L2_data_from1),.L2_ready(L2_ready[1]),.L2_response(2'b01),
        .data_out_L2(L2_data_to1),.L2_addr(L2_addr1),
        .L2_req(L2_req[1]),.L2_write(L2_write[1]),
        .snoop_inv_addr(inv_addr),.snoop_inv_valid(inv_valid),.snoop_id(inv_id));

    otter_cache #(.CACHE_LINES(L1_LINES),.ADDR_WIDTH(ADDR_WIDTH)) L1_2 (
        .i_clk(i_clk),.i_rst(i_rst),.usr_id(2'd2),
        .data_addr(C2_data_addr),.data_in_otter(C2_data_in),
        .mem_read(C2_mem_read),.mem_write(C2_mem_write),.mem_size(C2_mem_size),
        .data_out_otter(C2_data_out),.stall(C2_stall),.data_valid(C2_data_valid),
        .data_in_L2(L2_data_from2),.L2_ready(L2_ready[2]),.L2_response(2'b01),
        .data_out_L2(L2_data_to2),.L2_addr(L2_addr2),
        .L2_req(L2_req[2]),.L2_write(L2_write[2]),
        .snoop_inv_addr(inv_addr),.snoop_inv_valid(inv_valid),.snoop_id(inv_id));

    otter_cache #(.CACHE_LINES(L1_LINES),.ADDR_WIDTH(ADDR_WIDTH)) L1_3 (
        .i_clk(i_clk),.i_rst(i_rst),.usr_id(2'd3),
        .data_addr(C3_data_addr),.data_in_otter(C3_data_in),
        .mem_read(C3_mem_read),.mem_write(C3_mem_write),.mem_size(C3_mem_size),
        .data_out_otter(C3_data_out),.stall(C3_stall),.data_valid(C3_data_valid),
        .data_in_L2(L2_data_from3),.L2_ready(L2_ready[3]),.L2_response(2'b01),
        .data_out_L2(L2_data_to3),.L2_addr(L2_addr3),
        .L2_req(L2_req[3]),.L2_write(L2_write[3]),
        .snoop_inv_addr(inv_addr),.snoop_inv_valid(inv_valid),.snoop_id(inv_id));

    //------------------L2 CACHE----------------//
    otter_l2_cache #(.CACHE_LINES(L2_LINES),.NUM_CORES(4)) L2 (
        .i_clk(i_clk),.i_rst(i_rst),
        .L1_0_req(L2_req[0]),.L1_0_write(L2_write[0]),
        .L1_0_addr(L2_addr0),.L1_0_data_in(L2_data_to0),
        .L1_0_ready(L2_ready[0]),.L1_0_data_out(L2_data_from0),
        .L1_1_req(L2_req[1]),.L1_1_write(L2_write[1]),
        .L1_1_addr(L2_addr1),.L1_1_data_in(L2_data_to1),
        .L1_1_ready(L2_ready[1]),.L1_1_data_out(L2_data_from1),
        .L1_2_req(L2_req[2]),.L1_2_write(L2_write[2]),
        .L1_2_addr(L2_addr2),.L1_2_data_in(L2_data_to2),
        .L1_2_ready(L2_ready[2]),.L1_2_data_out(L2_data_from2),
        .L1_3_req(L2_req[3]),.L1_3_write(L2_write[3]),
        .L1_3_addr(L2_addr3),.L1_3_data_in(L2_data_to3),
        .L1_3_ready(L2_ready[3]),.L1_3_data_out(L2_data_from3),
        .Inv_addr(inv_addr),.Inv_id(inv_id),.Inv_ready(inv_valid));

endmodule