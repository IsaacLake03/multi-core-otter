`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: Cal Poly SLO
// Module Name: otter_l2_cache
//////////////////////////////////////////////////////////////////////////////////

module otter_l2_cache #(
    parameter CACHE_LINES     = 1024,
    parameter LINE_SIZE_BYTES = 32,
    parameter ADDR_WIDTH      = 32,
    parameter NUM_CORES       = 4
)(
    input         i_clk,
    input         i_rst,

    input         L1_0_req,
    input         L1_0_write,
    input  [31:0] L1_0_addr,
    input [255:0] L1_0_data_in,
    output logic          L1_0_ready,
    output logic  [255:0] L1_0_data_out,

    input         L1_1_req,
    input         L1_1_write,
    input  [31:0] L1_1_addr,
    input [255:0] L1_1_data_in,
    output logic          L1_1_ready,
    output logic  [255:0] L1_1_data_out,

    input         L1_2_req,
    input         L1_2_write,
    input  [31:0] L1_2_addr,
    input [255:0] L1_2_data_in,
    output logic          L1_2_ready,
    output logic  [255:0] L1_2_data_out,

    input         L1_3_req,
    input         L1_3_write,
    input  [31:0] L1_3_addr,
    input [255:0] L1_3_data_in,
    output logic          L1_3_ready,
    output logic  [255:0] L1_3_data_out,

    output logic [31:0] Inv_addr,
    output logic [1:0]  Inv_id,
    output logic        Inv_ready
);

    //------------------MEMORY BLOCK----------------//
    (* ram_style = "block" *)
    reg [(LINE_SIZE_BYTES*8 - 1):0] memory [0:(CACHE_LINES-1)];

    integer init_i;
    initial begin
        for (init_i = 0; init_i < CACHE_LINES; init_i = init_i + 1) begin
            memory[init_i] = 0;
        end
    end

    //------------------INVALIDATION BROADCAST QUEUE----------------//
    reg [31:0] invalidates0;
    reg [31:0] invalidates1;
    reg [31:0] invalidates2;
    reg [31:0] invalidates3;
    reg        BroadcastReady [3:0];
    reg [1:0]  InvReadPtr;

    always_ff @(posedge i_clk) begin
        if (i_rst) begin
            invalidates0    <= 32'b0;
            invalidates1    <= 32'b0;
            invalidates2    <= 32'b0;
            invalidates3    <= 32'b0;
            BroadcastReady[0] <= 1'b0;
            BroadcastReady[1] <= 1'b0;
            BroadcastReady[2] <= 1'b0;
            BroadcastReady[3] <= 1'b0;
            InvReadPtr        <= 2'b0;
            Inv_ready         <= 1'b0;
            Inv_addr          <= 32'b0;
            Inv_id            <= 2'b0;
        end else if (BroadcastReady[InvReadPtr]) begin
        case (InvReadPtr)
            2'b00: Inv_addr <= invalidates0;
            2'b01: Inv_addr <= invalidates1;
            2'b10: Inv_addr <= invalidates2;
            2'b11: Inv_addr <= invalidates3;
        endcase
            Inv_id                     <= InvReadPtr;
            Inv_ready                  <= 1'b1;
            BroadcastReady[InvReadPtr] <= 1'b0;
            InvReadPtr                 <= InvReadPtr + 1'b1;
        end else begin
            Inv_ready  <= 1'b0;
            InvReadPtr <= InvReadPtr + 1'b1;
        end

        //------------------CACHE MEMORY HANDLER----------------//
        if (i_rst) begin
            L1_0_data_out <= 0;  L1_0_ready <= 0;
            L1_1_data_out <= 0;  L1_1_ready <= 0;
            L1_2_data_out <= 0;  L1_2_ready <= 0;
            L1_3_data_out <= 0;  L1_3_ready <= 0;
        end else begin

            if (L1_0_req) begin
                L1_0_data_out <= memory[L1_0_addr[14:5]];
                L1_0_ready    <= 1;
            end else if (L1_0_write) begin
                L1_0_ready    <= 1;
            end else begin
                L1_0_ready    <= 0;
            end
            if (L1_0_write) begin
                memory[L1_0_addr[14:5]] <= L1_0_data_in;
                invalidates0    <= L1_0_addr;
                BroadcastReady[0] <= 1'b1;
            end

            if (L1_1_req) begin
                L1_1_data_out <= memory[L1_1_addr[14:5]];
                L1_1_ready    <= 1;
            end else if (L1_1_write) begin
                L1_1_ready    <= 1;
            end else begin
                L1_1_ready    <= 0;
            end
            if (L1_1_write) begin
                memory[L1_1_addr[14:5]] <= L1_1_data_in;
                invalidates1    <= L1_1_addr;
                BroadcastReady[1] <= 1'b1;
            end

            if (L1_2_req) begin
                L1_2_data_out <= memory[L1_2_addr[14:5]];
                L1_2_ready    <= 1;
            end else if (L1_2_write) begin
                L1_2_ready    <= 1;
            end else begin
                L1_2_ready    <= 0;
            end
            if (L1_2_write) begin
                memory[L1_2_addr[14:5]] <= L1_2_data_in;
                invalidates2    <= L1_2_addr;
                BroadcastReady[2] <= 1'b1;
            end

            if (L1_3_req) begin
                L1_3_data_out <= memory[L1_3_addr[14:5]];
                L1_3_ready    <= 1;
            end else if (L1_3_write) begin
                L1_3_ready    <= 1;
            end else begin
                L1_3_ready    <= 0;
            end
            if (L1_3_write) begin
                memory[L1_3_addr[14:5]] <= L1_3_data_in;
                invalidates3    <= L1_3_addr;
                BroadcastReady[3] <= 1'b1;
            end

        end
    end

endmodule