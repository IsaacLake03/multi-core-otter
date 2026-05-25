`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Module Name: multi_core_top
//////////////////////////////////////////////////////////////////////////////////
module multi_core_top(
    input  logic        CLK,
    input  logic        RST,
    input  logic [31:0] C0_IOBUS_IN, C1_IOBUS_IN, C2_IOBUS_IN, C3_IOBUS_IN,
    output logic        C0_IOBUS_WR, C1_IOBUS_WR, C2_IOBUS_WR, C3_IOBUS_WR,
    output logic [31:0] C0_IOBUS_OUT,  C1_IOBUS_OUT,  C2_IOBUS_OUT,  C3_IOBUS_OUT,
    output logic [31:0] C0_IOBUS_ADDR, C1_IOBUS_ADDR, C2_IOBUS_ADDR, C3_IOBUS_ADDR
);

    //------------------CORE/L2 NETS----------------//
    logic [255:0] c0_L2_data_out, c1_L2_data_out, c2_L2_data_out, c3_L2_data_out;
    logic [31:0]  c0_L2_addr,     c1_L2_addr,     c2_L2_addr,     c3_L2_addr;
    logic         c0_L2_req,      c1_L2_req,      c2_L2_req,      c3_L2_req;
    logic         c0_L2_write,    c1_L2_write,    c2_L2_write,    c3_L2_write;
    logic [255:0] c0_L2_data_in,  c1_L2_data_in,  c2_L2_data_in,  c3_L2_data_in;
    logic         c0_L2_ready,    c1_L2_ready,    c2_L2_ready,    c3_L2_ready;

    logic [1:0]   L2_response_tie = 2'b01;

    //------------------INVALIDATION BROADCAST----------------//
    logic [31:0]  inv_addr;
    logic [1:0]   inv_id;
    logic         inv_ready;

    //------------------INTERRUPT NETS----------------//
    logic [1:0]   c0_intr_out,  c1_intr_out,  c2_intr_out,  c3_intr_out;
    logic [31:0]  c0_intr_addr_out, c1_intr_addr_out, c2_intr_addr_out, c3_intr_addr_out;
    logic         c0_sleeping,  c1_sleeping,  c2_sleeping,  c3_sleeping;
    logic [1:0]   c0_intr_in,   c1_intr_in,   c2_intr_in,   c3_intr_in;
    logic [31:0]  c0_intr_addr_in,  c1_intr_addr_in,  c2_intr_addr_in,  c3_intr_addr_in;

    //------------------L2 CACHE----------------//
    otter_l2_cache L2 (
        .i_clk(CLK), .i_rst(RST),
        .L1_0_req(c0_L2_req), .L1_0_write(c0_L2_write),
        .L1_0_addr(c0_L2_addr), .L1_0_data_in(c0_L2_data_out),
        .L1_0_ready(c0_L2_ready), .L1_0_data_out(c0_L2_data_in),
        .L1_1_req(c1_L2_req), .L1_1_write(c1_L2_write),
        .L1_1_addr(c1_L2_addr), .L1_1_data_in(c1_L2_data_out),
        .L1_1_ready(c1_L2_ready), .L1_1_data_out(c1_L2_data_in),
        .L1_2_req(c2_L2_req), .L1_2_write(c2_L2_write),
        .L1_2_addr(c2_L2_addr), .L1_2_data_in(c2_L2_data_out),
        .L1_2_ready(c2_L2_ready), .L1_2_data_out(c2_L2_data_in),
        .L1_3_req(c3_L2_req), .L1_3_write(c3_L2_write),
        .L1_3_addr(c3_L2_addr), .L1_3_data_in(c3_L2_data_out),
        .L1_3_ready(c3_L2_ready), .L1_3_data_out(c3_L2_data_in),
        .Inv_addr(inv_addr), .Inv_id(inv_id), .Inv_ready(inv_ready)
    );

    //------------------CORES----------------//
    FiveStageOtter #(.BOOT_SLEEPING(1'b0), .USR_ID(2'b00)) core0 (
        .CLK(CLK), .RST(RST),
        .IOBUS_IN(C0_IOBUS_IN), .IOBUS_OUT(C0_IOBUS_OUT),
        .IOBUS_ADDR(C0_IOBUS_ADDR), .IOBUS_WR(C0_IOBUS_WR),
        .L2_data_in(c0_L2_data_in), .L2_ready(c0_L2_ready), .L2_response(L2_response_tie),
        .L2_data_out(c0_L2_data_out), .L2_addr(c0_L2_addr),
        .L2_req(c0_L2_req), .L2_write(c0_L2_write),
        .snoop_inv_addr(inv_addr), .snoop_inv_valid(inv_ready), .snoop_id(inv_id),
        .intr_in(c0_intr_in), .intr_addr_in(c0_intr_addr_in),
        .core_sleeping(c0_sleeping),
        .intr_out(c0_intr_out), .intr_addr_out(c0_intr_addr_out)
    );

    FiveStageOtter #(.BOOT_SLEEPING(1'b1), .USR_ID(2'b01)) core1 (
        .CLK(CLK), .RST(RST),
        .IOBUS_IN(C1_IOBUS_IN), .IOBUS_OUT(C1_IOBUS_OUT),
        .IOBUS_ADDR(C1_IOBUS_ADDR), .IOBUS_WR(C1_IOBUS_WR),
        .L2_data_in(c1_L2_data_in), .L2_ready(c1_L2_ready), .L2_response(L2_response_tie),
        .L2_data_out(c1_L2_data_out), .L2_addr(c1_L2_addr),
        .L2_req(c1_L2_req), .L2_write(c1_L2_write),
        .snoop_inv_addr(inv_addr), .snoop_inv_valid(inv_ready), .snoop_id(inv_id),
        .intr_in(c1_intr_in), .intr_addr_in(c1_intr_addr_in),
        .core_sleeping(c1_sleeping),
        .intr_out(c1_intr_out), .intr_addr_out(c1_intr_addr_out)
    );

    FiveStageOtter #(.BOOT_SLEEPING(1'b1), .USR_ID(2'b10)) core2 (
        .CLK(CLK), .RST(RST),
        .IOBUS_IN(C2_IOBUS_IN), .IOBUS_OUT(C2_IOBUS_OUT),
        .IOBUS_ADDR(C2_IOBUS_ADDR), .IOBUS_WR(C2_IOBUS_WR),
        .L2_data_in(c2_L2_data_in), .L2_ready(c2_L2_ready), .L2_response(L2_response_tie),
        .L2_data_out(c2_L2_data_out), .L2_addr(c2_L2_addr),
        .L2_req(c2_L2_req), .L2_write(c2_L2_write),
        .snoop_inv_addr(inv_addr), .snoop_inv_valid(inv_ready), .snoop_id(inv_id),
        .intr_in(c2_intr_in), .intr_addr_in(c2_intr_addr_in),
        .core_sleeping(c2_sleeping),
        .intr_out(c2_intr_out), .intr_addr_out(c2_intr_addr_out)
    );

    FiveStageOtter #(.BOOT_SLEEPING(1'b1), .USR_ID(2'b11)) core3 (
        .CLK(CLK), .RST(RST),
        .IOBUS_IN(C3_IOBUS_IN), .IOBUS_OUT(C3_IOBUS_OUT),
        .IOBUS_ADDR(C3_IOBUS_ADDR), .IOBUS_WR(C3_IOBUS_WR),
        .L2_data_in(c3_L2_data_in), .L2_ready(c3_L2_ready), .L2_response(L2_response_tie),
        .L2_data_out(c3_L2_data_out), .L2_addr(c3_L2_addr),
        .L2_req(c3_L2_req), .L2_write(c3_L2_write),
        .snoop_inv_addr(inv_addr), .snoop_inv_valid(inv_ready), .snoop_id(inv_id),
        .intr_in(c3_intr_in), .intr_addr_in(c3_intr_addr_in),
        .core_sleeping(c3_sleeping),
        .intr_out(c3_intr_out), .intr_addr_out(c3_intr_addr_out)
    );

    //------------------INTERRUPT ARBITER----------------//
    interrupt_arbiter ArbIntr (
        .c0_intr_out(c0_intr_out), .c1_intr_out(c1_intr_out),
        .c2_intr_out(c2_intr_out), .c3_intr_out(c3_intr_out),
        .c0_intr_addr_out(c0_intr_addr_out), .c1_intr_addr_out(c1_intr_addr_out),
        .c2_intr_addr_out(c2_intr_addr_out), .c3_intr_addr_out(c3_intr_addr_out),
        .c0_sleeping(c0_sleeping), .c1_sleeping(c1_sleeping),
        .c2_sleeping(c2_sleeping), .c3_sleeping(c3_sleeping),
        .c0_intr_in(c0_intr_in), .c1_intr_in(c1_intr_in),
        .c2_intr_in(c2_intr_in), .c3_intr_in(c3_intr_in),
        .c0_intr_addr_in(c0_intr_addr_in), .c1_intr_addr_in(c1_intr_addr_in),
        .c2_intr_addr_in(c2_intr_addr_in), .c3_intr_addr_in(c3_intr_addr_in)
    );

endmodule
