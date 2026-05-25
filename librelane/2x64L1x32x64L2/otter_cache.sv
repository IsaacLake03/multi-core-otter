`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: Cal Poly SLO
// Engineer: 
// 
// Create Date: 02/24/2026
// Design Name: 
// Module Name: otter_cache
// Project Name: Multi-Core OTTER
// Target Devices: 
// Tool Versions: 
// Description: Direct-mapped L1 cache with simplified MSI coherence.
//              L2 is responsible for broadcast on writes.
//              Snoop invalidation input left stubbed for future implementation.
// 
// Dependencies: 
// 
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
// 
//////////////////////////////////////////////////////////////////////////////////

module otter_cache #(
    parameter CACHE_LINES     = 4,
    parameter LINE_SIZE_BYTES = 8,
    parameter ADDR_WIDTH      = 12
)(
    input           i_clk,
    input           i_rst,
    input  [1:0]    usr_id,

    // Processor interface
    input  [ADDR_WIDTH-1:0]   data_addr,
    input  [31:0]   data_in_otter,
    input           mem_read,
    input           mem_write,
    input  [1:0]    mem_size,           // 00=byte  01=half  10=word
    output reg [31:0] data_out_otter,
    output reg        stall,
    output reg        data_valid,

    // L2 interface
    input  [LINE_SIZE_BYTES*8-1:0]  data_in_L2,         // data returned by L2 on a read miss
    input           L2_ready,
    input  [1:0]    L2_response,
    output reg [LINE_SIZE_BYTES*8-1:0] data_out_L2,
    output reg [ADDR_WIDTH-1:0]  L2_addr,
    output reg         L2_req,
    output reg         L2_write,

    // TODO: Snoop invalidation input - when another cache broadcasts a write,
    //       check if we hold that line and invalidate it if so.
    //       Signals to connect when implementing:
    input  [ADDR_WIDTH-1:0]   snoop_inv_addr,     // address that was written by another cache
    input           snoop_inv_valid,    // pulse high for one cycle to trigger check
    input  [1:0]    snoop_id            // double-check you're not the one writing
);

    // ----------------------------------------
    // MSI state encoding
    // ----------------------------------------
    localparam [1:0] MSI_I = 2'b00;   // Invalid
    localparam [1:0] MSI_S = 2'b01;   // Shared   (clean, others may have copies)
    localparam [1:0] MSI_M = 2'b11;   // Modified (dirty, we are sole owner)

    // ----------------------------------------
    // Address layout  [12:7]=tag  [6:3]=index  [2:0]=offset
    // ----------------------------------------
    localparam OFFSET_BITS = $clog2(LINE_SIZE_BYTES);
    localparam INDEX_BITS  = $clog2(CACHE_LINES);                    //  8
    localparam TAG_BITS    = ADDR_WIDTH - INDEX_BITS - OFFSET_BITS;  // 19

    // ----------------------------------------
    // Cache storage (one array per field)
    // ----------------------------------------
(* ram_style = "logic" *)
    reg [TAG_BITS-1:0]  tag_array   [0:CACHE_LINES-1];
(* ram_style = "logic" *)    
    reg [1:0]           state_array [0:CACHE_LINES-1];
(* ram_style = "logic" *)    
    reg [LINE_SIZE_BYTES*8-1:0]         data_array  [0:CACHE_LINES-1];
(* ram_style = "logic" *)
    reg                 valid_array [0:CACHE_LINES-1];

    // ----------------------------------------
    // Registered (stable) copies of request fields
    // ----------------------------------------
    reg [TAG_BITS-1:0]    addr_tag_r;
    reg [INDEX_BITS-1:0]  addr_index_r;
    reg [OFFSET_BITS-1:0] addr_offset_r;
    reg [ADDR_WIDTH-1:0]  data_addr_r;
    reg [31:0]  data_in_otter_r;
    reg [1:0]   mem_size_r;
    reg         mem_read_r, mem_write_r;
    reg         pending_write, read_operation;

    // ----------------------------------------
    // Combinatorial address breakdown (live inputs)
    // ----------------------------------------
    wire [TAG_BITS-1:0]    addr_tag    = data_addr[ADDR_WIDTH-1 : ADDR_WIDTH-TAG_BITS];
    wire [INDEX_BITS-1:0]  addr_index  = data_addr[ADDR_WIDTH-1-TAG_BITS : OFFSET_BITS];
    wire [OFFSET_BITS-1:0] addr_offset = data_addr[OFFSET_BITS-1 : 0];

    wire [2:0] byte_offset = addr_offset_r;
    wire word_offset = byte_offset[2];

    // ----------------------------------------
    // Cache lookup (uses registered index so it's stable)
    // ----------------------------------------
    wire [TAG_BITS-1:0] stored_tag   = tag_array  [addr_index_r];
    wire [1:0]          stored_state = state_array [addr_index_r];
    wire [LINE_SIZE_BYTES*8-1:0]        stored_data  = data_array  [addr_index_r];
    wire                stored_valid = valid_array [addr_index_r];

    wire tag_match = (stored_tag == addr_tag_r);
    wire cache_hit = stored_valid && tag_match && (stored_state != MSI_I);

    // ----------------------------------------
    // Snoop address breakdown (for future use)
    // ----------------------------------------
    wire [TAG_BITS-1:0]   inv_tag   = snoop_inv_addr[ADDR_WIDTH-1 : ADDR_WIDTH-TAG_BITS];
    wire [INDEX_BITS-1:0] inv_index = snoop_inv_addr[ADDR_WIDTH-1-TAG_BITS : OFFSET_BITS];

    // ----------------------------------------
    // Read extraction from stored cache line (hit path)
    // ----------------------------------------
    reg [31:0] read_word_stored, extracted_data_stored;
    always @(*) begin
        case (word_offset)
            1'd0: read_word_stored = stored_data[31:0];
            1'd1: read_word_stored = stored_data[63:32];
            //3'd2: read_word_stored = stored_data[95:64];
            //3'd3: read_word_stored = stored_data[127:96];
            //3'd4: read_word_stored = stored_data[159:128];
            //3'd5: read_word_stored = stored_data[191:160];
            //3'd6: read_word_stored = stored_data[223:192];
            //3'd7: read_word_stored = stored_data[255:224];
            default: read_word_stored = 32'h0;
        endcase
        case (mem_size_r)
            2'b00: case (byte_offset[1:0])
                2'b00: extracted_data_stored = {24'b0, read_word_stored[7:0]};
                2'b01: extracted_data_stored = {24'b0, read_word_stored[15:8]};
                2'b10: extracted_data_stored = {24'b0, read_word_stored[23:16]};
                2'b11: extracted_data_stored = {24'b0, read_word_stored[31:24]};
            endcase
            2'b01: case (byte_offset[1])
                1'b0: extracted_data_stored = {16'b0, read_word_stored[15:0]};
                1'b1: extracted_data_stored = {16'b0, read_word_stored[31:16]};
            endcase
            default: extracted_data_stored = read_word_stored;
        endcase
    end

    // Write-merge into stored line (write hit)
    reg [LINE_SIZE_BYTES*8-1:0] updated_cache_line_stored;
    reg [31:0]  updated_word_stored;
    always @(*) begin
        updated_word_stored = read_word_stored;
        case (mem_size_r)
            2'b00: case (byte_offset[1:0])
                2'b00: updated_word_stored[7:0]   = data_in_otter_r[7:0];
                2'b01: updated_word_stored[15:8]  = data_in_otter_r[7:0];
                2'b10: updated_word_stored[23:16] = data_in_otter_r[7:0];
                2'b11: updated_word_stored[31:24] = data_in_otter_r[7:0];
            endcase
            2'b01: case (byte_offset[1])
                1'b0: updated_word_stored[15:0]  = data_in_otter_r[15:0];
                1'b1: updated_word_stored[31:16] = data_in_otter_r[15:0];
            endcase
            default: updated_word_stored = data_in_otter_r;
        endcase
        updated_cache_line_stored = stored_data;
        case (word_offset)
            1'd0: updated_cache_line_stored[31:0]    = updated_word_stored;
            1'd1: updated_cache_line_stored[63:32]   = updated_word_stored;
            //3'd2: updated_cache_line_stored[95:64]   = updated_word_stored;
            //3'd3: updated_cache_line_stored[127:96]  = updated_word_stored;
            //3'd4: updated_cache_line_stored[159:128] = updated_word_stored;
            //3'd5: updated_cache_line_stored[191:160] = updated_word_stored;
            //3'd6: updated_cache_line_stored[223:192] = updated_word_stored;
            //3'd7: updated_cache_line_stored[255:224] = updated_word_stored;
        endcase
    end

    // ----------------------------------------
    // Read extraction from L2 data (miss path)
    // ----------------------------------------
    reg [31:0] read_word_l2, extracted_data_l2;
    always @(*) begin
        case (word_offset)
            1'd0: read_word_l2 = data_in_L2[31:0];
            1'd1: read_word_l2 = data_in_L2[63:32];
            //3'd2: read_word_l2 = data_in_L2[95:64];
            //3'd3: read_word_l2 = data_in_L2[127:96];
            //3'd4: read_word_l2 = data_in_L2[159:128];
            //3'd5: read_word_l2 = data_in_L2[191:160];
            //3'd6: read_word_l2 = data_in_L2[223:192];
            //3'd7: read_word_l2 = data_in_L2[255:224];
            default: read_word_l2 = 32'h0;
        endcase
        case (mem_size_r)
            2'b00: case (byte_offset[1:0])
                2'b00: extracted_data_l2 = {24'b0, read_word_l2[7:0]};
                2'b01: extracted_data_l2 = {24'b0, read_word_l2[15:8]};
                2'b10: extracted_data_l2 = {24'b0, read_word_l2[23:16]};
                2'b11: extracted_data_l2 = {24'b0, read_word_l2[31:24]};
            endcase
            2'b01: case (byte_offset[1])
                1'b0: extracted_data_l2 = {16'b0, read_word_l2[15:0]};
                1'b1: extracted_data_l2 = {16'b0, read_word_l2[31:16]};
            endcase
            default: extracted_data_l2 = read_word_l2;
        endcase
    end

    // Write-merge into L2 data (write miss)
    reg [LINE_SIZE_BYTES*8-1:0] updated_cache_line_l2;
    reg [31:0]  updated_word_l2;
    always @(*) begin
        updated_word_l2 = read_word_l2;
        case (mem_size_r)
            2'b00: case (byte_offset[1:0])
                2'b00: updated_word_l2[7:0]   = data_in_otter_r[7:0];
                2'b01: updated_word_l2[15:8]  = data_in_otter_r[7:0];
                2'b10: updated_word_l2[23:16] = data_in_otter_r[7:0];
                2'b11: updated_word_l2[31:24] = data_in_otter_r[7:0];
            endcase
            2'b01: case (byte_offset[1])
                1'b0: updated_word_l2[15:0]  = data_in_otter_r[15:0];
                1'b1: updated_word_l2[31:16] = data_in_otter_r[15:0];
            endcase
            default: updated_word_l2 = data_in_otter_r;
        endcase
        updated_cache_line_l2 = data_in_L2;
        case (word_offset)
            1'd0: updated_cache_line_l2[31:0]    = updated_word_l2;
            1'd1: updated_cache_line_l2[63:32]   = updated_word_l2;
            //3'd2: updated_cache_line_l2[95:64]   = updated_word_l2;
            //3'd3: updated_cache_line_l2[127:96]  = updated_word_l2;
            //3'd4: updated_cache_line_l2[159:128] = updated_word_l2;
            //3'd5: updated_cache_line_l2[191:160] = updated_word_l2;
            //3'd6: updated_cache_line_l2[223:192] = updated_word_l2;
            //3'd7: updated_cache_line_l2[255:224] = updated_word_l2;
        endcase
    end

    // ----------------------------------------
    // FSM states
    // ----------------------------------------
    localparam [2:0] STATE_IDLE      = 3'd0;
    localparam [2:0] STATE_CAPTURE   = 3'd1;
    localparam [2:0] STATE_COMPARE   = 3'd2;
    localparam [2:0] STATE_ALLOCATE  = 3'd3;
    localparam [2:0] STATE_WRITEBACK = 3'd4;
    localparam [2:0] STATE_WAIT_L2   = 3'd5;
    localparam [2:0] STATE_COMPLETE  = 3'd6;

    reg [2:0] current_state;
    reg       complete_cycle_count;
    reg       idle_guard;   // one-cycle immunity after COMPLETE to prevent spurious re-trigger

    // ----------------------------------------
    // Main FSM
    // ----------------------------------------
    integer i;
    always @(posedge i_clk) begin
        if (i_rst) begin
            current_state        <= STATE_IDLE;
            stall                <= 1'b0;
            data_valid           <= 1'b0;
            L2_req               <= 1'b0;
            L2_write             <= 1'b0;
            complete_cycle_count <= 1'b0;
            idle_guard           <= 1'b0;
            pending_write        <= 1'b0;
            read_operation       <= 1'b0;
            data_out_otter       <= 32'h0;
            data_out_L2          <= 64'h0;
            addr_tag_r           <= {TAG_BITS{1'b0}};
            addr_index_r         <= {INDEX_BITS{1'b0}};
            addr_offset_r        <= {OFFSET_BITS{1'b0}};
            data_addr_r          <= 32'h0;
            data_in_otter_r      <= 32'h0;
            mem_size_r           <= 2'b10;
            mem_read_r           <= 1'b0;
            mem_write_r          <= 1'b0;
        end else begin

            case (current_state)

                // ----------------------------------------
                STATE_IDLE: begin
                    stall    <= 1'b0;
                    L2_req   <= 1'b0;
                    L2_write <= 1'b0;

                    if (idle_guard) begin
                        // One immunity cycle after COMPLETE so the processor
                        // has time to deassert mem_read/mem_write before we
                        // re-sample (prevents spurious double-capture)
                        idle_guard <= 1'b0;

                    end else if (mem_read || mem_write) begin
                        data_valid    <= 1'b0;
                        stall         <= 1'b1;
                        current_state <= STATE_CAPTURE;
                    end

                end

                // ----------------------------------------
                STATE_CAPTURE: begin
                    // Latch all request signals so they stay stable
                    // throughout the rest of the pipeline
                    addr_tag_r      <= addr_tag;
                    addr_index_r    <= addr_index;
                    addr_offset_r   <= addr_offset;
                    data_addr_r     <= data_addr;
                    data_in_otter_r <= data_in_otter;
                    mem_size_r      <= mem_size;
                    mem_read_r      <= mem_read;
                    mem_write_r     <= mem_write;
                    pending_write   <= mem_write;
                    read_operation  <= mem_read;
                    current_state   <= STATE_COMPARE;
                end

                // ----------------------------------------
                STATE_COMPARE: begin
                    if (cache_hit) begin
                        if (mem_read_r) begin
                            // Read hit: extract directly from live stored_data wire
                            data_out_otter       <= extracted_data_stored;
                            read_operation       <= 1'b1;
                            complete_cycle_count <= 1'b0;
                            current_state        <= STATE_COMPLETE;

                        end else if (mem_write_r) begin
                            // Write hit: update line, mark Modified
                            // (L2 handles the invalidation broadcast)
                            data_array [addr_index_r] <= updated_cache_line_stored;
                            state_array[addr_index_r] <= MSI_M;
                            read_operation       <= 1'b0;
                            complete_cycle_count <= 1'b0;
                            current_state        <= STATE_COMPLETE;

                        end else begin
                            // Spurious entry (no read or write asserted)
                            current_state <= STATE_IDLE;
                            stall         <= 1'b0;
                        end

                    end else begin
                        // Cache miss - evict if current occupant is dirty
                        if (stored_valid && (stored_state == MSI_M)) begin
                            current_state <= STATE_WRITEBACK;
                        end else begin
                            current_state <= STATE_ALLOCATE;
                        end
                    end
                end

                // ----------------------------------------
                STATE_WRITEBACK: begin
                    // Flush dirty evictee to L2 before bringing in new line
                    L2_write    <= 1'b1;
                    L2_addr     <= {stored_tag, addr_index_r, {OFFSET_BITS{1'b0}}};
                    data_out_L2 <= stored_data;
                    if (L2_ready) begin
                        L2_write      <= 1'b0;
                        current_state <= STATE_ALLOCATE;
                    end
                end

                // ----------------------------------------
                STATE_ALLOCATE: begin
                    // Issue read request to L2
                    L2_req        <= 1'b1;
                    L2_addr       <= {addr_tag_r, addr_index_r, {OFFSET_BITS{1'b0}}};
                    current_state <= STATE_WAIT_L2;
                end

                // ----------------------------------------
                STATE_WAIT_L2: begin
                    if (L2_ready) begin
                        tag_array  [addr_index_r] <= addr_tag_r;
                        valid_array[addr_index_r] <= 1'b1;
                        L2_req                   <= 1'b0;

                        if (pending_write) begin
                            // Write miss: merge write into fetched line, go Modified
                            // (L2 handles the invalidation broadcast)
                            data_array [addr_index_r] <= updated_cache_line_l2;
                            state_array[addr_index_r] <= MSI_M;
                        end else begin
                            // Read miss: install as Shared, return word to processor
                            data_array [addr_index_r] <= data_in_L2;
                            state_array[addr_index_r] <= MSI_S;
                            data_out_otter <= extracted_data_l2;
                        end

                        pending_write        <= 1'b0;
                        complete_cycle_count <= 1'b0;
                        current_state        <= STATE_COMPLETE;
                    end
                end

                // ----------------------------------------
                // Two-cycle hold before returning to IDLE.
                // Cycle 0: keep stall=1 while operation settles.
                // Cycle 1: release stall, set idle_guard, signal data_valid on reads.
                // The idle_guard then blocks the very next IDLE cycle from
                // re-capturing the still-asserted mem_read/mem_write signals.
                // ----------------------------------------
                STATE_COMPLETE: begin
                    if (complete_cycle_count == 1'b0) begin
                        complete_cycle_count <= 1'b1;
                        stall <= 1'b1;
                    end else begin
                        complete_cycle_count <= 1'b0;
                        stall      <= 1'b0;
                        idle_guard <= 1'b1;
                        if (read_operation)
                            data_valid <= 1'b1;
                        read_operation <= 1'b0;
                        current_state  <= STATE_IDLE;
                    end
                end

                default: current_state <= STATE_IDLE;
            endcase

            // ----------------------------------------
            // Snoop invalidation - runs every cycle, after endcase
            // so this NBA has last-write priority over anything the
            // FSM wrote to state_array / valid_array this cycle.
            // Fires regardless of FSM state (handles snoops mid-miss).
            // ----------------------------------------
            if (snoop_inv_valid && (snoop_id != usr_id)) begin
                if (valid_array[inv_index] &&
                   (tag_array[inv_index] == inv_tag) &&
                   (state_array[inv_index] != MSI_I)) begin
                    state_array[inv_index] <= MSI_I;
                    valid_array[inv_index] <= 1'b0;
                end
            end

        end
    end

endmodule