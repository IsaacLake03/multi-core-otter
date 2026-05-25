`timescale 1ns / 1ps

module otter_l2_cache #(
    parameter CACHE_LINES     = 8,
    parameter LINE_SIZE_BYTES = 8,
    parameter ADDR_WIDTH      = 12,
    parameter NUM_CORES       = 4
)(
    input         i_clk,
    input         i_rst,

    // Core 0
    input         L1_0_req,
    input         L1_0_write,
    input  [ADDR_WIDTH-1:0] L1_0_addr,
    input [LINE_SIZE_BYTES*8-1:0] L1_0_data_in,
    output logic          L1_0_ready,
    output logic  [LINE_SIZE_BYTES*8-1:0] L1_0_data_out,

    // Core 1
    input         L1_1_req,
    input         L1_1_write,
    input  [ADDR_WIDTH-1:0] L1_1_addr,
    input [LINE_SIZE_BYTES*8-1:0] L1_1_data_in,
    output logic          L1_1_ready,
    output logic  [LINE_SIZE_BYTES*8-1:0] L1_1_data_out,

    // Core 2
    input         L1_2_req,
    input         L1_2_write,
    input  [ADDR_WIDTH-1:0] L1_2_addr,
    input [LINE_SIZE_BYTES*8-1:0] L1_2_data_in,
    output logic          L1_2_ready,
    output logic  [LINE_SIZE_BYTES*8-1:0] L1_2_data_out,

    // Core 3
    input         L1_3_req,
    input         L1_3_write,
    input  [ADDR_WIDTH-1:0] L1_3_addr,
    input [LINE_SIZE_BYTES*8-1:0] L1_3_data_in,
    output logic          L1_3_ready,
    output logic  [LINE_SIZE_BYTES*8-1:0] L1_3_data_out,

    // Broadcast Invalidates
    output logic [ADDR_WIDTH-1:0] Inv_addr,
    output logic [1:0]  Inv_id,
    output logic        Inv_ready
);

    // ========================================
    // Memory Block
    // ========================================
    (* ram_style = "logic" *)
    reg [(LINE_SIZE_BYTES*8 - 1):0] memory [0:(CACHE_LINES-1)];

    // ========================================
    // Invalidation Broadcast Queue
    // ========================================
    reg [ADDR_WIDTH-1:0] invalidates0;
    reg [ADDR_WIDTH-1:0] invalidates1;
    reg [ADDR_WIDTH-1:0] invalidates2;
    reg [ADDR_WIDTH-1:0] invalidates3;
    reg        BroadcastReady [3:0];
    reg [1:0]  InvReadPtr;

    always_ff @(posedge i_clk) begin
        if (i_rst) begin
            //invalidates0    <= (ADDR_WIDTH-1)'b0;
            //invalidates1    <= (ADDR_WIDTH-1)'b0;
            //invalidates2    <= (ADDR_WIDTH-1)'b0;
            //invalidates3    <= (ADDR_WIDTH-1)'b0;
            BroadcastReady[0] <= 1'b0;
            BroadcastReady[1] <= 1'b0;
            BroadcastReady[2] <= 1'b0;
            BroadcastReady[3] <= 1'b0;
            InvReadPtr        <= 2'b0;
            Inv_ready         <= 1'b0;
            Inv_addr          <= '0;   // FIX: was 31'b0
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
    //end

    // ========================================
    // Cache Memory Handler
    // ========================================
    //always_ff @(posedge i_clk) begin
        if (i_rst) begin
            L1_0_data_out <= 0;  L1_0_ready <= 0;
            L1_1_data_out <= 0;  L1_1_ready <= 0;
            L1_2_data_out <= 0;  L1_2_ready <= 0;
            L1_3_data_out <= 0;  L1_3_ready <= 0;
        end else begin

            // ------ Core 0 ------
            if (L1_0_req) begin
                L1_0_data_out <= memory[L1_0_addr[ADDR_WIDTH-1:3]];
                L1_0_ready    <= 1;
            end else if (L1_0_write) begin
                L1_0_ready    <= 1;   // FIX: ack writeback so L1 STATE_WRITEBACK advances
            end else begin
                L1_0_ready    <= 0;
            end
            if (L1_0_write) begin
                memory[L1_0_addr[ADDR_WIDTH-1:3]] <= L1_0_data_in;
                invalidates0    <= L1_0_addr;
                BroadcastReady[0] <= 1'b1;
            end

            // ------ Core 1 ------
            if (L1_1_req) begin
                L1_1_data_out <= memory[L1_1_addr[ADDR_WIDTH-1:3]];
                L1_1_ready    <= 1;
            end else if (L1_1_write) begin
                L1_1_ready    <= 1;   // FIX: ack writeback
            end else begin
                L1_1_ready    <= 0;
            end
            if (L1_1_write) begin
                memory[L1_1_addr[ADDR_WIDTH-1:3]] <= L1_1_data_in;
                invalidates1    <= L1_1_addr;
                BroadcastReady[1] <= 1'b1;
            end

            // ------ Core 2 ------
            if (L1_2_req) begin
                L1_2_data_out <= memory[L1_2_addr[ADDR_WIDTH-1:3]];
                L1_2_ready    <= 1;
            end else if (L1_2_write) begin
                L1_2_ready    <= 1;   // FIX: ack writeback
            end else begin
                L1_2_ready    <= 0;
            end
            if (L1_2_write) begin
                memory[L1_2_addr[ADDR_WIDTH-1:3]] <= L1_2_data_in;
                invalidates2    <= L1_2_addr;
                BroadcastReady[2] <= 1'b1;
            end

            // ------ Core 3 ------
            if (L1_3_req) begin
                L1_3_data_out <= memory[L1_3_addr[ADDR_WIDTH-1:3]];
                L1_3_ready    <= 1;
            end else if (L1_3_write) begin
                L1_3_ready    <= 1;   // FIX: ack writeback
            end else begin
                L1_3_ready    <= 0;
            end
            if (L1_3_write) begin
                memory[L1_3_addr[ADDR_WIDTH-1:3]] <= L1_3_data_in;
                invalidates3    <= L1_3_addr;
                BroadcastReady[3] <= 1'b1;
            end

        end
    end

endmodule