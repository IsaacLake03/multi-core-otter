`timescale 1ns / 1ps

module otter_cache #(
    parameter CACHE_LINES = 1024,      // Power of 2 is cleaner than 1000
    parameter LINE_SIZE_BYTES = 32,    // 32 bytes per cache line
    parameter ADDR_WIDTH = 32
)(
    // Clock and reset
    input  wire         i_clk,
    input  wire         i_rst,
    
    // Core identification
    input  wire [1:0]       usr_id,        // Which core is this? (for multicore)
    
    // Processor (Otter) interface
    input  wire [31:0]  data_addr,     // Address from processor
    input  wire [31:0]  data_in_otter, // Data from processor (for stores)
    input  wire         mem_read,      // Read enable
    input  wire         mem_write,     // Write enable
    input  wire [1:0]   mem_size,      // 00=byte, 01=half, 10=word
    output reg  [31:0]  data_out_otter,// Data to processor
    output reg          stall,         // Stall processor on miss
    
    // L2 Cache interface
    input  wire [255:0] data_in_L2,    // 32 bytes from L2 (full cache line)
    input  wire         L2_ready,      // L2 has data ready
    input  wire [1:0]   L2_response,   // L2's response (01=Shared, 10=Exclusive)
    output reg  [255:0] data_out_L2,   // Data to L2 (for writebacks) - FIXED: now 256 bits
    output reg  [31:0]  L2_addr,       // Address for L2 request
    output reg          L2_req,        // Request to L2
    output reg          L2_write,      // Writeback request
    
    // MESI Protocol signals
    output reg  [3:0]   mesi_command,  // Command to other caches/L2
    input  wire [1:0]   snoop_result,  // Result from other caches (01=hit, 10=hit_dirty)
    
    // Snoop interface (from other caches)
    input  wire [31:0]  snoop_addr,    // Address being snooped
    input  wire [3:0]   snoop_command, // Command from other cache
    input  wire         snoop_valid,   // Snoop request valid
    output reg  [255:0] snoop_data_out,// Data for snoop response
    output reg          snoop_hit,     // We have this line
    output reg          snoop_dirty    // Our copy is Modified
);

    // ========================================
    // MESI States
    // ========================================
    localparam [1:0] MESI_I = 2'b00;   // Invalid
    localparam [1:0] MESI_S = 2'b01;   // Shared
    localparam [1:0] MESI_E = 2'b10;   // Exclusive
    localparam [1:0] MESI_M = 2'b11;   // Modified
    
    // ========================================
    // MESI Commands (for mesi_command output)
    // ========================================
    localparam [3:0] CMD_NONE      = 4'd0;
    localparam [3:0] CMD_BUS_RD    = 4'd1;  // Read request
    localparam [3:0] CMD_BUS_RDX   = 4'd2;  // Read exclusive (for write)
    localparam [3:0] CMD_BUS_UPGR  = 4'd3;  // Upgrade to exclusive
    localparam [3:0] CMD_FLUSH     = 4'd4;  // Writeback to memory
    
    // ========================================
    // Address Breakdown
    // ========================================
    localparam OFFSET_BITS = 5;                                    // 5 bits (32 bytes)
    localparam INDEX_BITS = $clog2(CACHE_LINES);                  // 10 bits
    localparam TAG_BITS = ADDR_WIDTH - INDEX_BITS - OFFSET_BITS;  // 17 bits
    
    // ========================================
    // Cache Storage Arrays
    // ========================================
    reg [TAG_BITS-1:0]  tag_array   [0:CACHE_LINES-1];
    reg [1:0]           state_array [0:CACHE_LINES-1];
    reg [255:0]         data_array  [0:CACHE_LINES-1];
    reg                 valid_array [0:CACHE_LINES-1];
    
    // ========================================
    // Address Decomposition (Registered for timing)
    // ========================================
    reg [TAG_BITS-1:0]   addr_tag_r;
    reg [INDEX_BITS-1:0] addr_index_r;
    reg [OFFSET_BITS-1:0] addr_offset_r;
    reg [31:0] data_addr_r;
    reg [31:0] data_in_otter_r;
    reg [1:0]  mem_size_r;
    reg        mem_read_r;
    reg        mem_write_r;
    
    wire [TAG_BITS-1:0]   addr_tag    = data_addr[31 : 31-TAG_BITS+1];
    wire [INDEX_BITS-1:0] addr_index  = data_addr[31-TAG_BITS : OFFSET_BITS];
    wire [OFFSET_BITS-1:0] addr_offset = data_addr[OFFSET_BITS-1 : 0];
    
    // Byte offset within the cache line (for word/half/byte selection)
    wire [4:0] byte_offset = addr_offset_r;  // Which byte in the 32-byte line
    wire [2:0] word_offset = byte_offset[4:2];  // Which word (0-7) in the line
    
    // ========================================
    // Cache Lookup Logic
    // ========================================
    wire [TAG_BITS-1:0] stored_tag   = tag_array[addr_index_r];
    wire [1:0]          stored_state = state_array[addr_index_r];
    wire [255:0]        stored_data  = data_array[addr_index_r];
    wire                stored_valid = valid_array[addr_index_r];
    
    // Tag comparison
    wire tag_match = (stored_tag == addr_tag_r);
    
    // Cache hit conditions
    wire cache_hit = stored_valid && tag_match && (stored_state != MESI_I);
    
    // ========================================
    // Snoop Address Decomposition
    // ========================================
    wire [TAG_BITS-1:0]   snoop_tag   = snoop_addr[31 : 31-TAG_BITS+1];
    wire [INDEX_BITS-1:0] snoop_index = snoop_addr[31-TAG_BITS : OFFSET_BITS];
    
    wire [TAG_BITS-1:0] snoop_stored_tag   = tag_array[snoop_index];
    wire [1:0]          snoop_stored_state = state_array[snoop_index];
    wire [255:0]        snoop_stored_data  = data_array[snoop_index];
    wire                snoop_stored_valid = valid_array[snoop_index];
    
    wire snoop_tag_match = (snoop_stored_tag == snoop_tag);
    wire snoop_cache_hit = snoop_stored_valid && snoop_tag_match && (snoop_stored_state != MESI_I);
    
    // ========================================
    // Data Extraction (from 256-bit cache line to 32-bit word)
    // ========================================
    reg [31:0] read_word;
    reg [31:0] extracted_data;
    
    // FIXED: Added source selection for data extraction (can use fetched data or stored data)
    reg [255:0] data_source;
    
    always @(*) begin
        // Extract the correct 32-bit word from the 256-bit line
        case(word_offset)
            3'd0: read_word = data_source[31:0];
            3'd1: read_word = data_source[63:32];
            3'd2: read_word = data_source[95:64];
            3'd3: read_word = data_source[127:96];
            3'd4: read_word = data_source[159:128];
            3'd5: read_word = data_source[191:160];
            3'd6: read_word = data_source[223:192];
            3'd7: read_word = data_source[255:224];
            default: read_word = 32'h0;
        endcase
        
        // Further extract based on mem_size
        case(mem_size_r)
            2'b00: begin // Byte
                case(byte_offset[1:0])
                    2'b00: extracted_data = {24'b0, read_word[7:0]};
                    2'b01: extracted_data = {24'b0, read_word[15:8]};
                    2'b10: extracted_data = {24'b0, read_word[23:16]};
                    2'b11: extracted_data = {24'b0, read_word[31:24]};
                endcase
            end
            2'b01: begin // Half-word
                case(byte_offset[1])
                    1'b0: extracted_data = {16'b0, read_word[15:0]};
                    1'b1: extracted_data = {16'b0, read_word[31:16]};
                endcase
            end
            2'b10: extracted_data = read_word; // Word
            default: extracted_data = read_word;
        endcase
    end
    
    // ========================================
    // Data Insertion (update cache line with new data)
    // ========================================
    reg [255:0] updated_cache_line;
    reg [31:0] updated_word;
    
    always @(*) begin
        updated_cache_line = data_source;  // FIXED: Use data_source instead of stored_data
        updated_word = read_word;          // Start with existing word
        
        // Update the word based on mem_size
        case(mem_size_r)
            2'b00: begin // Byte
                case(byte_offset[1:0])
                    2'b00: updated_word[7:0]   = data_in_otter_r[7:0];
                    2'b01: updated_word[15:8]  = data_in_otter_r[7:0];
                    2'b10: updated_word[23:16] = data_in_otter_r[7:0];
                    2'b11: updated_word[31:24] = data_in_otter_r[7:0];
                endcase
            end
            2'b01: begin // Half-word
                case(byte_offset[1])
                    1'b0: updated_word[15:0]  = data_in_otter_r[15:0];
                    1'b1: updated_word[31:16] = data_in_otter_r[15:0];
                endcase
            end
            2'b10: updated_word = data_in_otter_r; // Word
            default: updated_word = data_in_otter_r;
        endcase
        
        // Insert updated word back into cache line
        case(word_offset)
            3'd0: updated_cache_line[31:0]     = updated_word;
            3'd1: updated_cache_line[63:32]    = updated_word;
            3'd2: updated_cache_line[95:64]    = updated_word;
            3'd3: updated_cache_line[127:96]   = updated_word;
            3'd4: updated_cache_line[159:128]  = updated_word;
            3'd5: updated_cache_line[191:160]  = updated_word;
            3'd6: updated_cache_line[223:192]  = updated_word;
            3'd7: updated_cache_line[255:224]  = updated_word;
        endcase
    end
    
    // ========================================
    // State Machine States
    // ========================================
    localparam [2:0] STATE_IDLE       = 3'd0;
    localparam [2:0] STATE_COMPARE    = 3'd1;
    localparam [2:0] STATE_ALLOCATE   = 3'd2;
    localparam [2:0] STATE_WRITEBACK  = 3'd3;
    localparam [2:0] STATE_WAIT_L2    = 3'd4;
    localparam [2:0] STATE_WAIT_UPGR  = 3'd5;  // FIXED: New state for upgrade acknowledgment
    
    reg [2:0] current_state;
    reg need_writeback;  // Flag to track if we need to write back before allocating
    reg pending_write;   // FIXED: Remember if this is a write operation
    
    // ========================================
    // Main Cache Controller FSM
    // ========================================
    integer i;
    always @(posedge i_clk) begin
        if (i_rst) begin
            // Initialize all cache lines to Invalid
            for (i = 0; i < CACHE_LINES; i = i + 1) begin
                valid_array[i] <= 1'b0;
                state_array[i] <= MESI_I;
                tag_array[i]   <= {TAG_BITS{1'b0}};
                data_array[i]  <= 256'b0;
            end
            current_state <= STATE_IDLE;
            stall <= 1'b0;
            L2_req <= 1'b0;
            L2_write <= 1'b0;
            mesi_command <= CMD_NONE;
            need_writeback <= 1'b0;
            pending_write <= 1'b0;
            data_out_otter <= 32'h0;
            data_out_L2 <= 256'h0;
            data_source <= 256'h0;
        end else begin
            case (current_state)
                STATE_IDLE: begin
                    stall <= 1'b0;
                    L2_req <= 1'b0;
                    L2_write <= 1'b0;
                    mesi_command <= CMD_NONE;
                    
                    // Check for processor requests
                    if (mem_read || mem_write) begin
                        // FIXED: Register the incoming request
                        addr_tag_r <= addr_tag;
                        addr_index_r <= addr_index;
                        addr_offset_r <= addr_offset;
                        data_addr_r <= data_addr;
                        data_in_otter_r <= data_in_otter;
                        mem_size_r <= mem_size;
                        mem_read_r <= mem_read;
                        mem_write_r <= mem_write;
                        pending_write <= mem_write;
                        
                        current_state <= STATE_COMPARE;
                        stall <= 1'b1;  // Assert stall immediately
                    end
                end
                
                STATE_COMPARE: begin
                    data_source <= stored_data;  // Default to stored data
                    
                    if (cache_hit) begin
                        // ========== CACHE HIT ==========
                        
                        if (mem_read_r) begin
                            // Read hit - just return data
                            data_out_otter <= extracted_data;
                            current_state <= STATE_IDLE;
                            stall <= 1'b0;
                        end else if (mem_write_r) begin
                            // Write hit - update data and state
                            data_array[addr_index_r] <= updated_cache_line;
                            
                            // MESI state transitions for write hit
                            if (stored_state == MESI_E) begin
                                // Exclusive -> Modified (silent transition)
                                state_array[addr_index_r] <= MESI_M;
                                current_state <= STATE_IDLE;
                                stall <= 1'b0;
                            end else if (stored_state == MESI_S) begin
                                // Shared -> Modified (need to invalidate others)
                                state_array[addr_index_r] <= MESI_M;
                                mesi_command <= CMD_BUS_UPGR;  // Tell others to invalidate
                                current_state <= STATE_WAIT_UPGR;  // FIXED: Wait for ack
                                stall <= 1'b1;
                            end else if (stored_state == MESI_M) begin
                                // Modified -> Modified (no state change)
                                state_array[addr_index_r] <= MESI_M;
                                current_state <= STATE_IDLE;
                                stall <= 1'b0;
                            end
                        end
                    end else begin
                        // ========== CACHE MISS ==========
                        
                        // Check if current line is Modified (needs writeback)
                        if (stored_valid && (stored_state == MESI_M)) begin
                            need_writeback <= 1'b1;
                            current_state <= STATE_WRITEBACK;
                            stall <= 1'b1;
                        end else begin
                            need_writeback <= 1'b0;
                            current_state <= STATE_ALLOCATE;
                            stall <= 1'b1;
                        end
                    end
                end
                
                STATE_WRITEBACK: begin
                    // FIXED: Write back the full 256-bit Modified cache line to L2
                    L2_write <= 1'b1;
                    L2_addr <= {stored_tag, addr_index_r, {OFFSET_BITS{1'b0}}};
                    data_out_L2 <= stored_data;  // Send all 256 bits
                    mesi_command <= CMD_FLUSH;
                    
                    if (L2_ready) begin
                        // Writeback complete, now allocate new line
                        L2_write <= 1'b0;
                        need_writeback <= 1'b0;
                        current_state <= STATE_ALLOCATE;
                    end
                end
                
                STATE_ALLOCATE: begin
                    // Request new cache line from L2
                    L2_req <= 1'b1;
                    L2_addr <= {addr_tag_r, addr_index_r, {OFFSET_BITS{1'b0}}};
                    
                    // Send appropriate bus command
                    if (pending_write) begin
                        mesi_command <= CMD_BUS_RDX;  // Read exclusive for write
                    end else begin
                        mesi_command <= CMD_BUS_RD;   // Regular read
                    end
                    
                    current_state <= STATE_WAIT_L2;
                end
                
                STATE_WAIT_L2: begin
                    if (L2_ready) begin
                        // FIXED: Use the newly fetched data as source
                        data_source <= data_in_L2;
                        
                        // Install new cache line
                        tag_array[addr_index_r] <= addr_tag_r;
                        valid_array[addr_index_r] <= 1'b1;
                        
                        // Determine MESI state based on operation and L2 response
                        if (pending_write) begin
                            // Write miss: update the newly fetched line and go to Modified
                            data_array[addr_index_r] <= updated_cache_line;
                            state_array[addr_index_r] <= MESI_M;
                        end else begin
                            // Read miss: install the line and go to Shared or Exclusive
                            data_array[addr_index_r] <= data_in_L2;
                            if (L2_response == 2'b10) begin  // Exclusive response
                                state_array[addr_index_r] <= MESI_E;
                            end else begin  // Shared response (2'b01)
                                state_array[addr_index_r] <= MESI_S;
                            end
                            data_out_otter <= extracted_data;
                        end
                        
                        L2_req <= 1'b0;
                        mesi_command <= CMD_NONE;
                        current_state <= STATE_IDLE;
                        stall <= 1'b0;
                        pending_write <= 1'b0;
                    end else begin
                        stall <= 1'b1;  // Keep stalling while waiting
                    end
                end
                
                // FIXED: New state to wait for upgrade acknowledgment
                STATE_WAIT_UPGR: begin
                    // Wait for other caches to acknowledge invalidation
                    // In a real system, you'd wait for snoop responses
                    // For now, assume 1 cycle is sufficient
                    mesi_command <= CMD_NONE;
                    current_state <= STATE_IDLE;
                    stall <= 1'b0;
                end
                
                default: current_state <= STATE_IDLE;
            endcase
        end
    end
    
    // ========================================
    // Snoop Logic (handles requests from other caches)
    // FIXED: Complete implementation
    // ========================================
    always @(posedge i_clk) begin
        if (i_rst) begin
            snoop_hit <= 1'b0;
            snoop_dirty <= 1'b0;
            snoop_data_out <= 256'h0;
        end else begin
            // Default: no snoop response
            snoop_hit <= 1'b0;
            snoop_dirty <= 1'b0;
            snoop_data_out <= 256'h0;
            
            if (snoop_valid && snoop_cache_hit) begin
                // We have a copy of this line
                snoop_hit <= 1'b1;
                snoop_data_out <= snoop_stored_data;
                
                case(snoop_command)
                    CMD_BUS_RD: begin
                        // Another cache wants to read
                        if (snoop_stored_state == MESI_M) begin
                            // Modified: provide data and go to Shared
                            snoop_dirty <= 1'b1;
                            state_array[snoop_index] <= MESI_S;
                        end else if (snoop_stored_state == MESI_E) begin
                            // Exclusive: go to Shared (no data needed, L2 has it)
                            state_array[snoop_index] <= MESI_S;
                        end
                        // Shared stays Shared, Invalid stays Invalid
                    end
                    
                    CMD_BUS_RDX: begin
                        // Another cache wants exclusive access (for write)
                        if (snoop_stored_state == MESI_M) begin
                            // Modified: provide dirty data and invalidate
                            snoop_dirty <= 1'b1;
                            state_array[snoop_index] <= MESI_I;
                            valid_array[snoop_index] <= 1'b0;
                        end else if (snoop_stored_state == MESI_E || snoop_stored_state == MESI_S) begin
                            // Exclusive or Shared: just invalidate
                            state_array[snoop_index] <= MESI_I;
                            valid_array[snoop_index] <= 1'b0;
                        end
                    end
                    
                    CMD_BUS_UPGR: begin
                        // Another cache upgrading from S to M
                        // We must invalidate our Shared copy
                        if (snoop_stored_state == MESI_S) begin
                            state_array[snoop_index] <= MESI_I;
                            valid_array[snoop_index] <= 1'b0;
                        end
                    end
                    
                    default: begin
                        // No action for other commands
                    end
                endcase
            end
        end
    end
    
endmodule