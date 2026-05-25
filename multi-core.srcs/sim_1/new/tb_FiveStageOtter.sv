`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Module Name: tb_FiveStageOtter
// Description: Minimal testbench - clocks the core and services cache misses
//              with a simple word-addressed backing memory loaded from
//              "data.mem" via $readmemh.  Instruction memory is loaded
//              separately inside instr_mem from "program.mem".
//////////////////////////////////////////////////////////////////////////////////
module tb_FiveStageOtter;

    // ----------------------------------------------------------------
    // Parameters
    // ----------------------------------------------------------------
    parameter CLK_PERIOD  = 10;         // ns
    parameter SIM_CYCLES  = 10000;

    // ----------------------------------------------------------------
    // DUT signals
    // ----------------------------------------------------------------
    logic        CLK, RST;
    logic [31:0] IOBUS_IN;
    logic        IOBUS_WR;
    logic [31:0] IOBUS_OUT, IOBUS_ADDR;

    logic [255:0] L2_data_in;
    logic         L2_ready;
    logic [1:0]   L2_response;
    logic [255:0] L2_data_out;
    logic [31:0]  L2_addr;
    logic         L2_req;
    logic         L2_write;

    // ----------------------------------------------------------------
    // DUT
    // ----------------------------------------------------------------
    FiveStageOtter DUT (
        .CLK            (CLK),
        .RST            (RST),
        .IOBUS_IN       (IOBUS_IN),
        .IOBUS_WR       (IOBUS_WR),
        .IOBUS_OUT      (IOBUS_OUT),
        .IOBUS_ADDR     (IOBUS_ADDR),
        .L2_data_in     (L2_data_in),
        .L2_ready       (L2_ready),
        .L2_response    (L2_response),
        .L2_data_out    (L2_data_out),
        .L2_addr        (L2_addr),
        .L2_req         (L2_req),
        .L2_write       (L2_write),
        // single-core: disable snoops
        .snoop_inv_addr (32'h0),
        .snoop_inv_valid(1'b0),
        .snoop_id       (2'b11)
    );

    // ----------------------------------------------------------------
    // Clock
    // ----------------------------------------------------------------
    initial CLK = 0;
    always #(CLK_PERIOD/2) CLK = ~CLK;

    // ----------------------------------------------------------------
    // L2 stub - combinatorial, zero latency.
    // Always returns 0 (covers SWITCHES at 0x11000000 and all read
    // misses).  sw/lw tests write then immediately read back so data
    // lives in cache and never needs real backing storage.
    // ----------------------------------------------------------------
    assign L2_ready    = L2_req | L2_write;
    assign L2_data_in  = 256'h0;
    assign L2_response = 2'b00;

    // ----------------------------------------------------------------
    // IOBUS - print writes to console so you can observe test output
    // ----------------------------------------------------------------
    always @(posedge CLK) begin
        if (IOBUS_WR)
            $display("[IOBUS] t=%0t  addr=%08h  data=%08h", $time, IOBUS_ADDR, IOBUS_OUT);
    end

    // ----------------------------------------------------------------
    // Reset and run
    // ----------------------------------------------------------------
    initial begin
        IOBUS_IN = 32'h0;
        RST      = 1'b1;
        repeat(4) @(posedge CLK);
        RST = 1'b0;

        repeat(SIM_CYCLES) @(posedge CLK);

        $display("Simulation complete at t=%0t", $time);
        $finish;
    end

endmodule