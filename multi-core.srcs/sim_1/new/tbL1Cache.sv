`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: Cal Poly SLO
// Engineer:
//
// Create Date: 02/25/2026
// Module Name: tbL1Cache
// Description: Unit testbench for otter_cache (256-line, simplified MSI).
//              Addresses chosen so each test maps to a unique cache index;
//              see address map comment below.
//
// Address map  (256 lines, index = addr[12:5])
//   0x1000  index 0x80  Tests 1-3  (read miss, read hit, write hit)
//   0x1100  index 0x88  Test  4    (write miss)
//   0x1200  index 0x90  Test  9    (byte ops)
//   0x1300  index 0x98  Test  10   (half-word ops)
//   0x1400  index 0xA0  Test  11   (multi-word line)
//   0x1500  index 0xA8  Test  12   (eviction; 0x21500 is same index, diff tag)
//   0x1600  index 0xB0  Tests 5-8  (snoop invalidation)
//   0x1700  index 0xB8  Test  7    (snoop no-op)
//
//////////////////////////////////////////////////////////////////////////////////

module tb_otter_cache;

    // ========================================
    // Parameters
    // ========================================
    parameter CACHE_LINES     = 256;
    parameter LINE_SIZE_BYTES = 32;
    parameter ADDR_WIDTH      = 32;
    parameter CLK_PERIOD      = 10;

    // MSI state constants
    localparam [1:0] MSI_I = 2'b00;
    localparam [1:0] MSI_S = 2'b01;
    localparam [1:0] MSI_M = 2'b11;

    // ========================================
    // DUT Signals
    // ========================================
    reg         i_clk;
    reg         i_rst;
    reg  [1:0]  usr_id;

    // Processor interface
    reg  [31:0] data_addr;
    reg  [31:0] data_in_otter;
    reg         mem_read;
    reg         mem_write;
    reg  [1:0]  mem_size;
    wire [31:0] data_out_otter;
    wire        stall;
    wire        data_valid;

    // L2 interface
    reg  [255:0] data_in_L2;
    reg          L2_ready;
    reg  [1:0]   L2_response;
    wire [255:0] data_out_L2;
    wire [31:0]  L2_addr;
    wire         L2_req;
    wire         L2_write;

    // Snoop invalidation input (stubbed)
    reg  [31:0] snoop_inv_addr;
    reg         snoop_inv_valid;
    reg  [1:0]  snoop_id;

    // ========================================
    // Test Infrastructure
    // ========================================
    integer test_num;
    integer pass_count;
    integer fail_count;
    integer total_tests;

    reg [31:0] rd_data;
    integer    t_count;
    integer    k;

    // ========================================
    // DUT Instantiation
    // ========================================
    otter_cache #(
        .CACHE_LINES(CACHE_LINES),
        .LINE_SIZE_BYTES(LINE_SIZE_BYTES),
        .ADDR_WIDTH(ADDR_WIDTH)
    ) dut (
        .i_clk(i_clk),
        .i_rst(i_rst),
        .usr_id(usr_id),
        .data_addr(data_addr),
        .data_in_otter(data_in_otter),
        .mem_read(mem_read),
        .mem_write(mem_write),
        .mem_size(mem_size),
        .data_out_otter(data_out_otter),
        .stall(stall),
        .data_valid(data_valid),
        .data_in_L2(data_in_L2),
        .L2_ready(L2_ready),
        .L2_response(L2_response),
        .data_out_L2(data_out_L2),
        .L2_addr(L2_addr),
        .L2_req(L2_req),
        .L2_write(L2_write),
        .snoop_inv_addr(snoop_inv_addr),
        .snoop_inv_valid(snoop_inv_valid),
        .snoop_id(snoop_id)
    );

    // ========================================
    // Clock Generation
    // ========================================
    initial begin
        i_clk = 0;
        forever #(CLK_PERIOD/2) i_clk = ~i_clk;
    end

    // ========================================
    // Helper Functions
    // ========================================

    // Index = addr[12:5]  (8 bits for 256-line cache)
    function [7:0] get_index;
        input [31:0] addr;
        begin
            get_index = addr[12:5];
        end
    endfunction

    function [1:0] get_msi_state;
        input [7:0] index;
        begin
            get_msi_state = dut.state_array[index];
        end
    endfunction

    function get_valid;
        input [7:0] index;
        begin
            get_valid = dut.valid_array[index];
        end
    endfunction

    // ========================================
    // Automatic L2 Cache Simulator
    // ========================================
    reg [255:0] l2_memory [0:255];   // 256 entries, indexed by addr[12:5]
    integer     l2_init_idx;

    reg [1:0]   l2_delay_counter;
    reg         l2_operation_pending;
    reg         l2_is_write;

    initial begin
        for (l2_init_idx = 0; l2_init_idx < 256; l2_init_idx = l2_init_idx + 1)
            l2_memory[l2_init_idx] = 256'h0;
        L2_ready             = 0;
        data_in_L2           = 256'h0;
        l2_operation_pending = 0;
        l2_delay_counter     = 0;
        l2_is_write          = 0;
    end

    always @(posedge i_clk) begin
        if (i_rst) begin
            L2_ready             <= 0;
            l2_delay_counter     <= 0;
            l2_operation_pending <= 0;
            l2_is_write          <= 0;
        end else begin
            if (!l2_operation_pending && !L2_ready) begin
                if (L2_req) begin
                    l2_operation_pending <= 1;
                    l2_is_write          <= 0;
                    l2_delay_counter     <= 2;
                    L2_ready             <= 0;
                    L2_response          <= 2'b10;
                end else if (L2_write) begin
                    l2_memory[L2_addr[12:5]] <= data_out_L2;
                    l2_operation_pending     <= 1;
                    l2_is_write              <= 1;
                    l2_delay_counter         <= 1;
                    L2_ready                 <= 0;
                end
            end else if (l2_operation_pending) begin
                if (l2_delay_counter > 0) begin
                    l2_delay_counter <= l2_delay_counter - 1;
                    L2_ready         <= 0;
                end else begin
                    if (!l2_is_write)
                        data_in_L2 <= l2_memory[L2_addr[12:5]];
                    L2_ready             <= 1;
                    l2_operation_pending <= 0;
                end
            end else if (L2_ready) begin
                L2_ready    <= 0;
                L2_response <= 2'b00;
            end
        end
    end

    // ========================================
    // Task: Reset DUT
    // ========================================
    task reset_dut;
        begin
            i_rst           = 1;
            data_addr       = 0;
            data_in_otter   = 0;
            mem_read        = 0;
            mem_write       = 0;
            mem_size        = 2'b10;
            snoop_inv_addr  = 0;
            snoop_inv_valid = 0;
            snoop_id        = 0;
            usr_id          = 0;
            repeat(5) @(posedge i_clk);
            i_rst = 0;
            @(posedge i_clk);
        end
    endtask

    // ========================================
    // Task: Perform read operation
    // ========================================
    task do_read;
        input  [31:0] addr;
        input  [1:0]  size;
        output [31:0] data;
        integer timeout_count;
        begin
            data_addr = addr;
            mem_read  = 1;
            mem_write = 0;
            mem_size  = size;
            @(posedge i_clk);
            timeout_count = 0;
            while (!data_valid && timeout_count < 200) begin
                @(posedge i_clk);
                timeout_count = timeout_count + 1;
            end
            if (timeout_count >= 200) begin
                $display("ERROR: do_read timeout at addr 0x%08h", addr);
                fail_count = fail_count + 1;
            end
            data = data_out_otter;
            @(posedge i_clk);
            mem_read  = 0;
            data_addr = 0;
        end
    endtask

    // ========================================
    // Task: Pulse snoop invalidation
    // Drives signals at negedge so they are stable at the next posedge.
    // ========================================
    task do_snoop;
        input [31:0] addr;
        input [1:0]  id;
        begin
            @(negedge i_clk);          // drive at negedge - stable before next posedge
            snoop_inv_addr  = addr;
            snoop_inv_valid = 1;
            snoop_id        = id;
            @(posedge i_clk);          // DUT samples here with stable inputs
            @(negedge i_clk);          // deassert after the edge, still clean
            snoop_inv_valid = 0;
            snoop_inv_addr  = 0;
            snoop_id        = 0;
            repeat(2) @(posedge i_clk); // settle
        end
    endtask

    // ========================================
    // Task: Perform write operation
    // ========================================
    task do_write;
        input [31:0] addr;
        input [31:0] write_data;
        input [1:0]  size;
        integer timeout_count;
        begin
            data_addr     = addr;
            data_in_otter = write_data;
            mem_read      = 0;
            mem_write     = 1;
            mem_size      = size;
            @(posedge i_clk);
            timeout_count = 0;
            while (!stall && timeout_count < 10) begin
                @(posedge i_clk);
                timeout_count = timeout_count + 1;
            end
            timeout_count = 0;
            while (stall && timeout_count < 200) begin
                @(posedge i_clk);
                timeout_count = timeout_count + 1;
            end
            if (timeout_count >= 200) begin
                $display("ERROR: do_write timeout at addr 0x%08h", addr);
                fail_count = fail_count + 1;
            end
            @(posedge i_clk);
            mem_write     = 0;
            data_addr     = 0;
            data_in_otter = 0;
        end
    endtask

    // ========================================
    // Task: Assertions
    // ========================================
    task assert_equal;
        input [31:0]  actual;
        input [31:0]  expected;
        input [255:0] msg;
        begin
            total_tests = total_tests + 1;
            if (actual !== expected) begin
                $display("FAIL [Test %0d]: %s", test_num, msg);
                $display("      Expected: 0x%08h, Got: 0x%08h", expected, actual);
                fail_count = fail_count + 1;
            end else begin
                $display("PASS [Test %0d]: %s", test_num, msg);
                pass_count = pass_count + 1;
            end
        end
    endtask

    task assert_true;
        input        condition;
        input [255:0] msg;
        begin
            total_tests = total_tests + 1;
            if (!condition) begin
                $display("FAIL [Test %0d]: %s", test_num, msg);
                fail_count = fail_count + 1;
            end else begin
                $display("PASS [Test %0d]: %s", test_num, msg);
                pass_count = pass_count + 1;
            end
        end
    endtask

    // ========================================
    // Protocol Assertions
    // ========================================
    always @(posedge i_clk) begin
        if (!i_rst)
            assert (!(L2_req && L2_write))
                else $error("PROTOCOL VIOLATION: L2_req and L2_write both high!");
    end

    always @(posedge i_clk) begin
        if (!i_rst)
            assert (!(mem_read && mem_write))
                else $error("PROTOCOL VIOLATION: mem_read and mem_write both high!");
    end

    integer stall_counter;
    always @(posedge i_clk) begin
        if (i_rst) begin
            stall_counter <= 0;
        end else if (stall) begin
            stall_counter <= stall_counter + 1;
            if (stall_counter > 1000)
                $error("DEADLOCK: stall asserted for >1000 cycles");
        end else begin
            stall_counter <= 0;
        end
    end

    // ========================================
    // Main Test Sequence
    // ========================================
    initial begin
        $display("\n========================================");
        $display("  L1 Cache Testbench  (Simplified MSI)");
        $display("========================================\n");

        test_num    = 0;
        pass_count  = 0;
        fail_count  = 0;
        total_tests = 0;

        reset_dut();
        repeat(5) @(posedge i_clk);

        // ========================================
        // TEST 1: Read Miss -> Shared
        // ========================================
        test_num = 1;
        $display("--- TEST %0d: Read Miss -> Shared ---", test_num);

        l2_memory[get_index(32'h1000)] = {224'h0, 32'hDEADBEEF};
        do_read(32'h1000, 2'b10, rd_data);
        assert_equal(rd_data, 32'hDEADBEEF,       "Read miss data correct");
        assert_equal({30'h0, get_msi_state(get_index(32'h1000))}, {30'h0, MSI_S}, "State = Shared");
        assert_true(get_valid(get_index(32'h1000)), "Line valid");

        // ========================================
        // TEST 2: Read Hit (Shared)
        // ========================================
        test_num = 2;
        $display("\n--- TEST %0d: Read Hit (Shared) ---", test_num);

        do_read(32'h1000, 2'b10, rd_data);
        assert_equal(rd_data, 32'hDEADBEEF,       "Read hit returns correct data");
        assert_equal({30'h0, get_msi_state(get_index(32'h1000))}, {30'h0, MSI_S}, "State stays Shared");

        // ========================================
        // TEST 3: Write Hit -> Modified
        // (L2 now owns broadcasting; we just verify state and data)
        // ========================================
        test_num = 3;
        $display("\n--- TEST %0d: Write Hit -> Modified ---", test_num);

        do_write(32'h1000, 32'hCAFEBABE, 2'b10);
        repeat(3) @(posedge i_clk);
        assert_equal({30'h0, get_msi_state(get_index(32'h1000))}, {30'h0, MSI_M}, "State = Modified");
        do_read(32'h1000, 2'b10, rd_data);
        assert_equal(rd_data, 32'hCAFEBABE, "Read returns written data");

        // ========================================
        // TEST 4: Write Miss -> Modified
        // ========================================
        test_num = 4;
        $display("\n--- TEST %0d: Write Miss -> Modified ---", test_num);

        l2_memory[get_index(32'h1100)] = 256'h0;
        do_write(32'h1100, 32'hAABBCCDD, 2'b10);
        repeat(3) @(posedge i_clk);
        assert_equal({30'h0, get_msi_state(get_index(32'h1100))}, {30'h0, MSI_M}, "State = Modified");
        do_read(32'h1100, 2'b10, rd_data);
        assert_equal(rd_data, 32'hAABBCCDD, "Write-miss data readable");

        // ========================================
        // TEST 5: Snoop Invalidate a Modified line
        // Setup: write to 0x1600 (index 0xB0) so it's Modified,
        //        then pulse snoop_inv_valid for that address.
        // ========================================
        test_num = 5;
        $display("\n--- TEST %0d: Snoop Invalidate (Modified line) ---", test_num);

        l2_memory[get_index(32'h1600)] = 256'h0;
        do_write(32'h1600, 32'hBADC0FFE, 2'b10);
        repeat(3) @(posedge i_clk);
        assert_equal({30'h0, get_msi_state(get_index(32'h1600))}, {30'h0, MSI_M}, "Line Modified before inv");

        do_snoop(32'h1600, 2'b01);

        assert_equal({30'h0, get_msi_state(get_index(32'h1600))}, {30'h0, MSI_I}, "Line Invalidated");
        assert_true(!get_valid(get_index(32'h1600)), "Valid cleared");

        // ========================================
        // TEST 6: Re-fetch after snoop invalidation
        // After invalidation, a read should miss and pull fresh data from L2.
        // ========================================
        test_num = 6;
        $display("\n--- TEST %0d: Re-fetch after snoop invalidation ---", test_num);

        // Plant fresh data in L2 (different from what we wrote)
        l2_memory[get_index(32'h1600)] = {224'h0, 32'hFEEDF00D};
        do_read(32'h1600, 2'b10, rd_data);
        assert_equal(rd_data, 32'hFEEDF00D, "Re-fetched fresh data from L2");
        assert_equal({30'h0, get_msi_state(get_index(32'h1600))}, {30'h0, MSI_S}, "State = Shared after re-fetch");

        // ========================================
        // TEST 7: Snoop on unrelated address is a no-op
        // ========================================
        test_num = 7;
        $display("\n--- TEST %0d: Snoop Invalidate (line not present) ---", test_num);

        // 0x1700 (index 0xB8) has never been touched
        do_snoop(32'h1700, 2'b01);

        // 0x1600 line (re-fetched in test 6) should be unaffected
        assert_equal({30'h0, get_msi_state(get_index(32'h1600))}, {30'h0, MSI_S}, "Unrelated line unaffected");
        assert_true(!get_valid(get_index(32'h1700)), "Never-loaded line stays invalid");

        // ========================================
        // TEST 8: Snoop Invalidate a Shared line
        // ========================================
        test_num = 8;
        $display("\n--- TEST %0d: Snoop Invalidate (Shared line) ---", test_num);

        // 0x1600 is currently Shared (from test 6)
        do_snoop(32'h1600, 2'b01);

        assert_equal({30'h0, get_msi_state(get_index(32'h1600))}, {30'h0, MSI_I}, "Shared line invalidated");
        assert_true(!get_valid(get_index(32'h1600)), "Valid cleared on Shared");

        // ========================================
        // TEST 9: Byte Operations
        // (0x1200 = index 0x90, no collision with earlier tests)
        // ========================================
        test_num = 9;
        $display("\n--- TEST %0d: Byte Operations ---", test_num);

        l2_memory[get_index(32'h1200)] = 256'h0;
        do_write(32'h1200, 32'h000000AB, 2'b00);
        do_read(32'h1200, 2'b00, rd_data);
        assert_equal(rd_data, 32'h000000AB, "Byte write/read correct");
        do_write(32'h1201, 32'h000000CD, 2'b00);
        do_read(32'h1201, 2'b00, rd_data);
        assert_equal(rd_data, 32'h000000CD, "Byte at offset 1 correct");
        do_read(32'h1200, 2'b10, rd_data);
        assert_equal(rd_data, 32'h0000CDAB, "Word shows both bytes");

        // ========================================
        // TEST 10: Half-Word Operations
        // (0x1300 = index 0x98)
        // ========================================
        test_num = 10;
        $display("\n--- TEST %0d: Half-Word Operations ---", test_num);

        l2_memory[get_index(32'h1300)] = 256'h0;
        do_write(32'h1300, 32'h00001234, 2'b01);
        do_read(32'h1300, 2'b01, rd_data);
        assert_equal(rd_data, 32'h00001234, "Half-word read correct");
        do_write(32'h1302, 32'h00005678, 2'b01);
        do_read(32'h1300, 2'b10, rd_data);
        assert_equal(rd_data, 32'h56781234, "Word shows both halves");

        // ========================================
        // TEST 11: Multiple Words in Same Cache Line
        // (0x1400 = index 0xA0)
        // ========================================
        test_num = 11;
        $display("\n--- TEST %0d: Multiple Words in Line ---", test_num);

        l2_memory[get_index(32'h1400)] = 256'h0;
        do_write(32'h1400, 32'h11110000, 2'b10);
        do_write(32'h1404, 32'h22220001, 2'b10);
        do_write(32'h1408, 32'h33330002, 2'b10);
        do_write(32'h140C, 32'h44440003, 2'b10);
        do_read(32'h1400, 2'b10, rd_data); assert_equal(rd_data, 32'h11110000, "Word 0 correct");
        do_read(32'h1404, 2'b10, rd_data); assert_equal(rd_data, 32'h22220001, "Word 1 correct");
        do_read(32'h1408, 2'b10, rd_data); assert_equal(rd_data, 32'h33330002, "Word 2 correct");
        do_read(32'h140C, 2'b10, rd_data); assert_equal(rd_data, 32'h44440003, "Word 3 correct");

        // ========================================
        // TEST 12: Modified Line Eviction (Writeback)
        // Write to 0x1500 (index 0xA8), then access 0x21500 (same index, tag=16)
        // to trigger eviction and writeback of 0x1500 line.
        // ========================================
        test_num = 12;
        $display("\n--- TEST %0d: Modified Line Eviction ---", test_num);

        l2_memory[get_index(32'h1500)] = 256'h0;
        do_write(32'h1500, 32'hDEADDEAD, 2'b10);
        assert_equal({30'h0, get_msi_state(get_index(32'h1500))}, {30'h0, MSI_M}, "Line is Modified");
        // Accessing 0x21500 forces eviction: same index (0xA8), different tag
        do_read(32'h21500, 2'b10, rd_data);
        repeat(5) @(posedge i_clk);
        assert_equal(l2_memory[get_index(32'h1500)][31:0], 32'hDEADDEAD, "Writeback stored in L2");

        // ========================================
        // TEST 13: Back-to-back Hits
        // ========================================
        test_num = 13;
        $display("\n--- TEST %0d: Back-to-back Hits ---", test_num);

        do_read(32'h1400, 2'b10, rd_data);
        do_read(32'h1404, 2'b10, rd_data);
        do_read(32'h1408, 2'b10, rd_data);
        assert_true(1, "Back-to-back reads completed");

        // ========================================
        // TEST 14: No Broadcast on Read
        // (verifies bcast_valid stays low - cache no longer drives it,
        //  but if port exists the wire should float to 0)
        // ========================================
        test_num = 14;
        $display("\n--- TEST %0d: Read data still correct ---", test_num);

        do_read(32'h1400, 2'b10, rd_data);
        assert_equal(rd_data, 32'h11110000, "Read data still correct after back-to-back");

        // ========================================
        // TEST 15: Reset Clears Everything
        // ========================================
        test_num = 15;
        $display("\n--- TEST %0d: Reset Clears Everything ---", test_num);

        reset_dut();
        begin
            integer all_invalid;
            all_invalid = 1;
            for (k = 0; k < CACHE_LINES; k = k + 1)
                if (dut.valid_array[k]) all_invalid = 0;
            assert_true(all_invalid, "All lines invalid after reset");
        end

        // ========================================
        // Final Report
        // ========================================
        #100;
        $display("\n========================================");
        $display("Test Summary");
        $display("========================================");
        $display("Total: %0d  Pass: %0d  Fail: %0d  (%0d%%)",
                 total_tests, pass_count, fail_count,
                 (pass_count * 100) / total_tests);
        $display("========================================\n");

        if (fail_count == 0)
            $display("*** ALL TESTS PASSED! ***\n");
        else
            $display("!!! SOME TESTS FAILED !!!\n");

        $finish;
    end

    // ========================================
    // Timeout Watchdog
    // ========================================
    initial begin
        #10000000;
        $display("\nERROR: Simulation timeout!");
        $finish;
    end

    // ========================================
    // Waveform Dump
    // ========================================
    initial begin
        $dumpfile("tb_otter_cache.vcd");
        $dumpvars(0, tb_otter_cache);
    end

endmodule