/*
 * CRITICAL BUGS FOUND FROM DEBUG OUTPUT:
 * 
 * BUG 1: ADDRESS INDEXING MISMATCH
 * ================================
 * Testbench preloads: memory[get_index(0x1000)]
 *   get_index(0x1000) = 0x1000[14:5] = 0x020
 * 
 * But memory model accesses: memory[mem_addr[16:5]]
 *   mem_addr[16:5] for 0x1000 = 0x000 (wrong!)
 * 
 * FIX: Memory should use [14:5] to match L1 cache indexing
 * 
 * 
 * BUG 2: STICKY data_valid PERSISTS TOO LONG
 * ==========================================
 * TEST 4 shows "data_valid asserted after 0 cycles"
 * This means data_valid from TEST 3 is still high!
 * 
 * The issue: We only clear data_valid when starting a NEW operation
 * But if the processor samples data and then immediately starts another
 * read, it might see stale data_valid
 * 
 * FIX: Clear data_valid after testbench samples it
 * 
 * 
 * BUG 3: WRITE NOT UPDATING CACHE
 * ================================
 * TEST 3: Write 0xCAFEBABE but read returns 0xDEADBEEF
 * This means the write hit in STATE_COMPARE isn't actually updating
 * the cache data array properly
 * 
 * Possible cause: updated_cache_line uses data_source, which might
 * not be set correctly for a write hit
 * 
 * 
 * DEBUG OUTPUT ANALYSIS:
 * =====================
 * TEST 1: Reads from WRONG address (0x000 instead of 0x020)
 *         → Address indexing bug
 * 
 * TEST 2: Now magically reads from 0x080 and gets CORRECT data
 *         → Suggests index calculation changed between tests?
 *         → OR different path through cache (hit vs miss)?
 * 
 * TEST 3: Write doesn't stick
 *         → Cache write logic broken
 * 
 * TEST 4: Sees stale data_valid immediately
 *         → data_valid handshake protocol broken
 */

`timescale 1ns / 1ps

// Simplified testbench to test L1 + L2 + Memory integration
module tb_integrated_cache;

    parameter CLK_PERIOD = 10;
    
    // Clock and reset
    reg i_clk;
    reg i_rst;
    
    // Processor interface (to L1)
    reg  [31:0] data_addr;
    reg  [31:0] data_in_otter;
    reg         mem_read;
    reg         mem_write;
    reg  [1:0]  mem_size;
    wire [31:0] data_out_otter;
    wire        stall;
    wire        data_valid;
    
    // L1 to L2 connections
    wire        L2_req;
    wire        L2_write;
    wire [31:0] L2_addr;
    wire [255:0] L2_data_out;
    wire        L2_ready;
    wire [1:0]  L2_response;
    wire [255:0] L2_data_in;
    
    // Snoop invalidation interface (stubbed for single-core test)
    reg  [31:0] snoop_inv_addr;
    reg         snoop_inv_valid;
    reg  [1:0]  snoop_id;
    
    // Memory interface
    wire [31:0]  mem_addr;
    wire [255:0] mem_data_out;
    wire         mem_req;
    wire         mem_write_sig;
    reg  [255:0] mem_data_in;
    reg          mem_ready;
    
    // ========================================
    // L1 Cache Instance
    // ========================================
    otter_cache #(
        .CACHE_LINES(256),
        .LINE_SIZE_BYTES(32),
        .ADDR_WIDTH(32)
    ) L1 (
        .i_clk(i_clk),
        .i_rst(i_rst),
        .usr_id(2'b00),
        .data_addr(data_addr),
        .data_in_otter(data_in_otter),
        .mem_read(mem_read),
        .mem_write(mem_write),
        .mem_size(mem_size),
        .data_out_otter(data_out_otter),
        .stall(stall),
        .data_valid(data_valid),
        .data_in_L2(L2_data_in),
        .L2_ready(L2_ready),
        .L2_response(L2_response),
        .data_out_L2(L2_data_out),
        .L2_addr(L2_addr),
        .L2_req(L2_req),
        .L2_write(L2_write),
        .snoop_inv_addr(snoop_inv_addr),
        .snoop_inv_valid(snoop_inv_valid),
        .snoop_id(snoop_id)
    );
    
    // ========================================
    // L2 Cache Instance  
    // ========================================
    otter_l2_cache #(
        .CACHE_LINES(2048),
        .LINE_SIZE_BYTES(32),
        .ADDR_WIDTH(32),
        .NUM_CORES(4)
    ) L2 (
        .i_clk(i_clk),
        .i_rst(i_rst),
        // Core 0 (our L1)
        .L1_0_req(L2_req),
        .L1_0_write(L2_write),
        .L1_0_addr(L2_addr),
        .L1_0_data_in(L2_data_out),
        .L1_0_ready(L2_ready),
        .L1_0_response(L2_response),
        .L1_0_data_out(L2_data_in),
        // Core 1 (unused)
        .L1_1_req(1'b0),
        .L1_1_write(1'b0),
        .L1_1_addr(32'h0),
        .L1_1_data_in(256'h0),
        .L1_1_ready(),
        .L1_1_response(),
        .L1_1_data_out(),
        // Core 2 (unused)
        .L1_2_req(1'b0),
        .L1_2_write(1'b0),
        .L1_2_addr(32'h0),
        .L1_2_data_in(256'h0),
        .L1_2_ready(),
        .L1_2_response(),
        .L1_2_data_out(),
        // Core 3 (unused)
        .L1_3_req(1'b0),
        .L1_3_write(1'b0),
        .L1_3_addr(32'h0),
        .L1_3_data_in(256'h0),
        .L1_3_ready(),
        .L1_3_response(),
        .L1_3_data_out(),
        // Memory interface
        .mem_addr(mem_addr),
        .mem_data_out(mem_data_out),
        .mem_req(mem_req),
        .mem_write(mem_write_sig),
        .mem_data_in(mem_data_in),
        .mem_ready(mem_ready)
    );
    
    // ========================================
    // Simple Memory Model with State Machine
    // ========================================
    reg [255:0] memory [0:4095];  // 4K cache lines of memory
    
    integer mem_init_idx;
    initial begin
        for (mem_init_idx = 0; mem_init_idx < 4096; mem_init_idx = mem_init_idx + 1) begin
            memory[mem_init_idx] = 256'h0;
        end
        mem_ready = 0;
        mem_data_in = 256'h0;
    end
    
    // Memory state machine
    reg [1:0] mem_state;
    reg [1:0] mem_delay_counter;
    
    localparam MEM_IDLE = 2'd0;
    localparam MEM_DELAY = 2'd1;
    localparam MEM_RESPOND = 2'd2;
    
    always @(posedge i_clk) begin
        if (i_rst) begin
            mem_ready <= 1'b0;
            mem_data_in <= 256'h0;
            mem_state <= MEM_IDLE;
            mem_delay_counter <= 2'd0;
        end else begin
            case (mem_state)
                MEM_IDLE: begin
                    mem_ready <= 1'b0;
                    if (mem_req) begin
                        // Start memory operation with 2-cycle delay
                        mem_delay_counter <= 2'd2;
                        mem_state <= MEM_DELAY;
                    end
                end
                
                MEM_DELAY: begin
                    if (mem_delay_counter > 0) begin
                        mem_delay_counter <= mem_delay_counter - 1;
                    end else begin
                        // Delay complete, perform the operation
                        // FIXED: Use [14:5] to match L1 cache indexing (1024 lines)
                        if (mem_write_sig) begin
                            memory[mem_addr[14:5]] <= mem_data_out;
                            $display("[MEM] Write to addr[14:5]=0x%03h", mem_addr[14:5]);
                        end else begin
                            mem_data_in <= memory[mem_addr[14:5]];
                            $display("[MEM] Read from addr[14:5]=0x%03h, data=0x%h", 
                                     mem_addr[14:5], memory[mem_addr[14:5]][31:0]);
                        end
                        mem_state <= MEM_RESPOND;
                    end
                end
                
                MEM_RESPOND: begin
                    mem_ready <= 1'b1;
                    mem_state <= MEM_IDLE;
                end
                
                default: mem_state <= MEM_IDLE;
            endcase
        end
    end
    
    // ========================================
    // Clock Generation
    // ========================================
    initial begin
        i_clk = 0;
        forever #(CLK_PERIOD/2) i_clk = ~i_clk;
    end
    
    // ========================================
    // Test Infrastructure
    // ========================================
    integer test_num;
    integer pass_count;
    integer fail_count;
    
    function [9:0] get_index;
        input [31:0] addr;
        begin
            get_index = addr[14:5];
        end
    endfunction
    
    function [1:0] get_mesi_state;
        input [9:0] index;
        begin
            get_mesi_state = L1.state_array[index];
        end
    endfunction
    
    task reset_system;
        begin
            i_rst = 1;
            data_addr = 0;
            data_in_otter = 0;
            mem_read = 0;
            mem_write = 0;
            mem_size = 2'b10;
            snoop_inv_addr  = 0;
            snoop_inv_valid = 0;
            snoop_id        = 0;
            
            repeat(5) @(posedge i_clk);
            i_rst = 0;
            @(posedge i_clk);
            
            // Extra settle cycle
            @(posedge i_clk);
            $display("[RESET] System reset complete, cache should be in IDLE");
        end
    endtask
    
    task do_read;
        input [31:0] addr;
        input [1:0]  size;
        output [31:0] data;
        integer timeout;
        begin
            $display("  [do_read] Starting read at addr=0x%08h", addr);
            
            // Wait for any previous data_valid to clear
            timeout = 0;
            while (data_valid && timeout < 10) begin
                @(posedge i_clk);
                timeout = timeout + 1;
            end
            
            data_addr = addr;
            mem_read = 1;
            mem_write = 0;
            mem_size = size;
            #1;
            
            $display("  [do_read] Signals set: data_addr=0x%h, mem_read=%b, cache_state=%0d", 
                     data_addr, mem_read, L1.current_state);
            
            @(posedge i_clk);
            
            // Wait for data_valid
            timeout = 0;
            while (!data_valid && timeout < 200) begin
                @(posedge i_clk);
                timeout = timeout + 1;
            end
            
            if (timeout >= 200) begin
                $display("ERROR: Read timeout at addr %h", addr);
                fail_count = fail_count + 1;
            end else begin
                $display("  [do_read] data_valid asserted after %0d cycles", timeout);
            end
            
            data = data_out_otter;
            
            // Immediately deassert BEFORE next clock edge so cache doesn't re-trigger
            mem_read = 0;
            data_addr = 0;
            
            @(posedge i_clk);
            $display("  [do_read] Completed, got data=0x%h", data);
        end
    endtask
    
    task do_write;
        input [31:0] addr;
        input [31:0] write_data;
        input [1:0]  size;
        integer timeout;
        begin
            $display("  [do_write] Starting write at addr=0x%08h, data=0x%h", addr, write_data);
            data_addr = addr;
            data_in_otter = write_data;
            mem_read = 0;
            mem_write = 1;
            mem_size = size;
            #1;
            
            @(posedge i_clk);
            
            // Wait for stall to go low
            timeout = 0;
            while (stall && timeout < 200) begin
                @(posedge i_clk);
                timeout = timeout + 1;
            end
            
            if (timeout >= 200) begin
                $display("ERROR: Write timeout at addr %h", addr);
                fail_count = fail_count + 1;
            end else begin
                $display("  [do_write] Write completed after %0d cycles", timeout);
            end
            
            // Immediately deassert BEFORE next clock edge so cache doesn't re-trigger
            mem_write = 0;
            data_addr = 0;
            data_in_otter = 0;
            
            @(posedge i_clk);
            $display("  [do_write] Write settled");
        end
    endtask
    
    task assert_equal;
        input [31:0] actual;
        input [31:0] expected;
        input [255:0] msg;
        begin
            if (actual !== expected) begin
                $display("FAIL [Test %0d]: %s - Expected: 0x%h, Got: 0x%h", 
                         test_num, msg, expected, actual);
                fail_count = fail_count + 1;
            end else begin
                $display("PASS [Test %0d]: %s", test_num, msg);
                pass_count = pass_count + 1;
            end
        end
    endtask
    
    // ========================================
    // Simple Test Sequence
    // ========================================
    initial begin
        $display("\n========================================");
        $display("L1 + L2 + Memory Integration Test");
        $display("========================================\n");
        
        test_num = 0;
        pass_count = 0;
        fail_count = 0;
        
        reset_system();
        
        // Pre-load memory with test data
        memory[get_index(32'h1000)] = {224'h0, 32'hDEADBEEF};
        memory[get_index(32'h2000)] = {224'h0, 32'h12345678};
        $display("[SETUP] Preloaded memory[0x%03h] = 0xDEADBEEF", get_index(32'h1000));
        $display("[SETUP] Preloaded memory[0x%03h] = 0x12345678", get_index(32'h2000));
        
        // ========================================
        // TEST 1: Simple Read Miss
        // ========================================
        test_num = 1;
        $display("\n--- TEST %0d: Read Miss ---", test_num);
        begin
            reg [31:0] read_data;
            do_read(32'h1000, 2'b10, read_data);
            assert_equal(read_data, 32'hDEADBEEF, "Read data from memory");
            assert_equal(get_mesi_state(get_index(32'h1000)), 2'b10, "L1 state = Exclusive");
        end
        
        // ========================================
        // TEST 2: Read Hit
        // ========================================
        test_num = 2;
        $display("\n--- TEST %0d: Read Hit ---", test_num);
        begin
            reg [31:0] read_data;
            do_read(32'h1000, 2'b10, read_data);
            assert_equal(read_data, 32'hDEADBEEF, "Read hit returns same data");
        end
        
        // ========================================
        // TEST 3: Write (E->M)
        // ========================================
        test_num = 3;
        $display("\n--- TEST %0d: Write (E->M) ---", test_num);
        do_write(32'h1000, 32'hCAFEBABE, 2'b10);
        
        // Check state after write settles
        $display("  [TEST 3] Checking L1 state after write...");
        assert_equal(get_mesi_state(get_index(32'h1000)), 2'b11, "L1 state = Modified");
        
        begin
            reg [31:0] read_data;
            do_read(32'h1000, 2'b10, read_data);
            assert_equal(read_data, 32'hCAFEBABE, "Read returns written data");
        end
        
        // ========================================
        // TEST 4: Another Read Miss
        // ========================================
        test_num = 4;
        $display("\n--- TEST %0d: Second Read Miss ---", test_num);
        begin
            reg [31:0] read_data;
            do_read(32'h2000, 2'b10, read_data);
            assert_equal(read_data, 32'h12345678, "Read different address");
        end
        
        // ========================================
        // Final Report
        // ========================================
        #100;
        $display("\n========================================");
        $display("Integration Test Summary");
        $display("========================================");
        $display("Passed: %0d", pass_count);
        $display("Failed: %0d", fail_count);
        $display("========================================\n");
        
        if (fail_count == 0) begin
            $display("*** ALL TESTS PASSED! ***\n");
        end else begin
            $display("!!! SOME TESTS FAILED !!!\n");
        end
        
        $finish;
    end
    
    // Timeout
    initial begin
        #100000;
        $display("\nERROR: Simulation timeout!");
        $finish;
    end
    
    // Waveform dump
    initial begin
        $dumpfile("tb_integrated.vcd");
        $dumpvars(0, tb_integrated_cache);
    end
    
endmodule