`timescale 1ns / 1ps

// ============================================================
//  Testbench: otter_l2_cache_tb
//  Tests:
//    1. Reset behavior
//    2. Single-core read (miss → no data guarantee, ready asserts)
//    3. Single-core write then read-back (each core)
//    4. All four cores write/read independently
//    5. Invalidation broadcast after write
//    6. Invalidation queue drains in order (multiple writes)
//    7. Simultaneous read + write same address (same core)
//    8. Address alignment - only upper bits index cache
//    9. Back-to-back requests with no gap
//   10. Reset mid-operation clears state
// ============================================================

module otter_l2_cache_tb;

    // -------------------------------------------------------
    // Parameters
    // -------------------------------------------------------
    localparam CACHE_LINES     = 1024;
    localparam LINE_SIZE_BYTES = 32;
    localparam CLK_PERIOD      = 10; // 100 MHz

    // -------------------------------------------------------
    // DUT signals
    // -------------------------------------------------------
    logic        i_clk, i_rst;

    logic        L1_0_req,   L1_0_write;
    logic [31:0] L1_0_addr;
    logic [255:0]L1_0_data_in;
    logic        L1_0_ready;
    logic [255:0]L1_0_data_out;

    logic        L1_1_req,   L1_1_write;
    logic [31:0] L1_1_addr;
    logic [255:0]L1_1_data_in;
    logic        L1_1_ready;
    logic [255:0]L1_1_data_out;

    logic        L1_2_req,   L1_2_write;
    logic [31:0] L1_2_addr;
    logic [255:0]L1_2_data_in;
    logic        L1_2_ready;
    logic [255:0]L1_2_data_out;

    logic        L1_3_req,   L1_3_write;
    logic [31:0] L1_3_addr;
    logic [255:0]L1_3_data_in;
    logic        L1_3_ready;
    logic [255:0]L1_3_data_out;

    logic [31:0] Inv_addr;
    logic [1:0]  Inv_id;
    logic        Inv_ready;

    // -------------------------------------------------------
    // DUT instantiation
    // -------------------------------------------------------
    otter_l2_cache #(
        .CACHE_LINES    (CACHE_LINES),
        .LINE_SIZE_BYTES(LINE_SIZE_BYTES),
        .ADDR_WIDTH     (32),
        .NUM_CORES      (4)
    ) dut (
        .i_clk         (i_clk),
        .i_rst         (i_rst),
        .L1_0_req      (L1_0_req),   .L1_0_write   (L1_0_write),
        .L1_0_addr     (L1_0_addr),  .L1_0_data_in (L1_0_data_in),
        .L1_0_ready    (L1_0_ready), .L1_0_data_out(L1_0_data_out),
        .L1_1_req      (L1_1_req),   .L1_1_write   (L1_1_write),
        .L1_1_addr     (L1_1_addr),  .L1_1_data_in (L1_1_data_in),
        .L1_1_ready    (L1_1_ready), .L1_1_data_out(L1_1_data_out),
        .L1_2_req      (L1_2_req),   .L1_2_write   (L1_2_write),
        .L1_2_addr     (L1_2_addr),  .L1_2_data_in (L1_2_data_in),
        .L1_2_ready    (L1_2_ready), .L1_2_data_out(L1_2_data_out),
        .L1_3_req      (L1_3_req),   .L1_3_write   (L1_3_write),
        .L1_3_addr     (L1_3_addr),  .L1_3_data_in (L1_3_data_in),
        .L1_3_ready    (L1_3_ready), .L1_3_data_out(L1_3_data_out),
        .Inv_addr      (Inv_addr),
        .Inv_id        (Inv_id),
        .Inv_ready     (Inv_ready)
    );

    // -------------------------------------------------------
    // Clock
    // -------------------------------------------------------
    initial i_clk = 0;
    always #(CLK_PERIOD/2) i_clk = ~i_clk;

    // -------------------------------------------------------
    // Helper tasks
    // -------------------------------------------------------
    // Deassert all core inputs
    task automatic idle_all();
        {L1_0_req, L1_0_write} = 2'b00; L1_0_addr = 0; L1_0_data_in = 0;
        {L1_1_req, L1_1_write} = 2'b00; L1_1_addr = 0; L1_1_data_in = 0;
        {L1_2_req, L1_2_write} = 2'b00; L1_2_addr = 0; L1_2_data_in = 0;
        {L1_3_req, L1_3_write} = 2'b00; L1_3_addr = 0; L1_3_data_in = 0;
    endtask

    // One-cycle write on a given core (0-3)
    task automatic do_write(
        input int          core,
        input logic [31:0] addr,
        input logic [255:0] data
    );
        idle_all();
        case (core)
            0: begin L1_0_write = 1; L1_0_addr = addr; L1_0_data_in = data; end
            1: begin L1_1_write = 1; L1_1_addr = addr; L1_1_data_in = data; end
            2: begin L1_2_write = 1; L1_2_addr = addr; L1_2_data_in = data; end
            3: begin L1_3_write = 1; L1_3_addr = addr; L1_3_data_in = data; end
        endcase
        @(posedge i_clk); #1;
        idle_all();
    endtask

    // One-cycle read request on a given core; waits for ready then returns data
    task automatic do_read(
        input  int          core,
        input  logic [31:0] addr,
        output logic [255:0] data
    );
        idle_all();
        case (core)
            0: begin L1_0_req = 1; L1_0_addr = addr; end
            1: begin L1_1_req = 1; L1_1_addr = addr; end
            2: begin L1_2_req = 1; L1_2_addr = addr; end
            3: begin L1_3_req = 1; L1_3_addr = addr; end
        endcase
        @(posedge i_clk); #1;
        // ready should be high one cycle after req
        case (core)
            0: data = L1_0_data_out;
            1: data = L1_1_data_out;
            2: data = L1_2_data_out;
            3: data = L1_3_data_out;
        endcase
        idle_all();
    endtask

    // Assert helper with pass/fail print
    int pass_count = 0;
    int fail_count = 0;
    task automatic check(
        input string       test_name,
        input logic        condition
    );
        if (condition) begin
            $display("  [PASS] %s", test_name);
            pass_count++;
        end else begin
            $display("  [FAIL] %s  <--- ASSERTION FAILED at time %0t", test_name, $time);
            fail_count++;
        end
    endtask

    // -------------------------------------------------------
    // Invalidation capture
    // -------------------------------------------------------
    logic [31:0] captured_inv_addr [$];
    logic [1:0]  captured_inv_id   [$];

    always_ff @(posedge i_clk) begin
        if (Inv_ready) begin
            captured_inv_addr.push_back(Inv_addr);
            captured_inv_id.push_back(Inv_id);
        end
    end

    // -------------------------------------------------------
    // Test sequences
    // -------------------------------------------------------
    logic [255:0] rdata;
    logic [255:0] wdata_0, wdata_1, wdata_2, wdata_3;
    logic [255:0] last_write;

    initial begin
        $display("======================================");
        $display("  otter_l2_cache Testbench Starting  ");
        $display("======================================");

        // ----------------------------------------------------
        // Initialise
        // ----------------------------------------------------
        idle_all();
        i_rst = 1;
        repeat(3) @(posedge i_clk); #1;
        i_rst = 0;
        @(posedge i_clk); #1;

        // ====================================================
        // TEST 1: Reset behavior
        // ====================================================
        $display("\n--- TEST 1: Reset Behavior ---");
        i_rst = 1;
        @(posedge i_clk); #1;
        check("RESET: L1_0_ready  = 0", L1_0_ready  === 1'b0);
        check("RESET: L1_1_ready  = 0", L1_1_ready  === 1'b0);
        check("RESET: L1_2_ready  = 0", L1_2_ready  === 1'b0);
        check("RESET: L1_3_ready  = 0", L1_3_ready  === 1'b0);
        check("RESET: Inv_ready   = 0", Inv_ready   === 1'b0);
        check("RESET: L1_0_data_out = 0", L1_0_data_out === 256'b0);
        check("RESET: L1_1_data_out = 0", L1_1_data_out === 256'b0);
        check("RESET: L1_2_data_out = 0", L1_2_data_out === 256'b0);
        check("RESET: L1_3_data_out = 0", L1_3_data_out === 256'b0);
        i_rst = 0;
        @(posedge i_clk); #1;

        // ====================================================
        // TEST 2: Core 0 - write then read-back
        // ====================================================
        $display("\n--- TEST 2: Core 0 Write then Read-back ---");
        wdata_0 = 256'hDEADBEEF_CAFEBABE_12345678_ABCDEF01_DEADBEEF_CAFEBABE_12345678_ABCDEF01;
        do_write(0, 32'h0000_0000, wdata_0);
        @(posedge i_clk); #1;  // allow write to settle

        // Check ready deasserts when req=0
        check("CORE0: ready deasserts when idle", L1_0_ready === 1'b0);

        // Read it back
        do_read(0, 32'h0000_0000, rdata);
        @(posedge i_clk); 
        check("CORE0: ready asserts on req",        L1_0_ready    === 1'b1);
        check("CORE0: read-back matches write data", L1_0_data_out === wdata_0);
        idle_all();
        @(posedge i_clk); #1;
        check("CORE0: ready deasserts after req low", L1_0_ready === 1'b0);

        // ====================================================
        // TEST 3: Core 1 - write then read-back
        // ====================================================
        $display("\n--- TEST 3: Core 1 Write then Read-back ---");
        wdata_1 = 256'hAAAA_BBBB_CCCC_DDDD_EEEE_FFFF_0000_1111_AAAA_BBBB_CCCC_DDDD_EEEE_FFFF_0000_1111;
        do_write(1, 32'h0000_0100, wdata_1);
        @(posedge i_clk); #1;
        do_read(1, 32'h0000_0100, rdata);
        @(posedge i_clk); #1;
        check("CORE1: read-back matches write data", L1_1_data_out === wdata_1);

        // ====================================================
        // TEST 4: Core 2 - write then read-back
        // ====================================================
        $display("\n--- TEST 4: Core 2 Write then Read-back ---");
        wdata_2 = 256'h1111_2222_3333_4444_5555_6666_7777_8888_1111_2222_3333_4444_5555_6666_7777_8888;
        do_write(2, 32'h0000_0200, wdata_2);
        @(posedge i_clk); #1;
        do_read(2, 32'h0000_0200, rdata);
        @(posedge i_clk); #1;
        check("CORE2: read-back matches write data", L1_2_data_out === wdata_2);

        // ====================================================
        // TEST 5: Core 3 - write then read-back
        // ====================================================
        $display("\n--- TEST 5: Core 3 Write then Read-back ---");
        wdata_3 = 256'hFEED_FACE_DEAD_C0DE_FEED_FACE_DEAD_C0DE_FEED_FACE_DEAD_C0DE_FEED_FACE_DEAD_C0DE;
        do_write(3, 32'h0000_0300, wdata_3);
        @(posedge i_clk); #1;
        do_read(3, 32'h0000_0300, rdata);
        @(posedge i_clk); #1;
        check("CORE3: read-back matches write data", L1_3_data_out === wdata_3);

        // ====================================================
        // TEST 6: Address alignment - offset bits ignored
        // Cache indexes on addr[31:5], so 0x0100 and 0x011F
        // map to the same line
        // ====================================================
        $display("\n--- TEST 6: Address Alignment (offset bits ignored) ---");
        wdata_0 = 256'hAA55_AA55_AA55_AA55_AA55_AA55_AA55_AA55_AA55_AA55_AA55_AA55_AA55_AA55_AA55_AA55;
        do_write(0, 32'h0000_0130, wdata_0);  // base of line
        @(posedge i_clk); #1;
        // Read with non-zero offset within same line
        do_read(0, 32'h0000_012F, rdata);     // same tag/index, different offset
        @(posedge i_clk); #1;
        check("ALIGN: offset bits ignored - same line returned", L1_0_data_out === wdata_0);

        // ====================================================
        // TEST 7: Cores don't alias each other's data
        // Write different data to same address from different cores,
        // last write wins; then verify with a read from core 0
        // ====================================================
        $display("\n--- TEST 7: Independent Core Writes to Same Address ---");
        last_write = 256'hBEEF_BEEF_BEEF_BEEF_BEEF_BEEF_BEEF_BEEF_BEEF_BEEF_BEEF_BEEF_BEEF_BEEF_BEEF_BEEF;
        do_write(0, 32'h0000_0040, 256'h1111_1111_1111_1111_1111_1111_1111_1111_1111_1111_1111_1111_1111_1111_1111_1111);
        @(posedge i_clk); #1;
        do_write(1, 32'h0000_0040, last_write);  // overwrites core 0's data
        @(posedge i_clk); #1;
        do_read(0, 32'h0000_0040, rdata);         // core 0 reads same address
        @(posedge i_clk); #1;
        check("MULTI-CORE: last write wins on shared address", L1_0_data_out === last_write);

        // ====================================================
        // TEST 8: Invalidation broadcast after write
        // ====================================================
        $display("\n--- TEST 8: Invalidation Broadcast after Write ---");
        captured_inv_addr.delete();
        captured_inv_id.delete();
        do_write(0, 32'h0000_0030, 256'hAAAA_AAAA);
        // Allow invalidation queue to drain (up to 8 cycles)
        repeat(8) @(posedge i_clk); #1;
        check("INV: at least one invalidation broadcast",  captured_inv_addr.size() >= 1);
        if (captured_inv_addr.size() >= 1) begin
            check("INV: invalidation address matches write addr", captured_inv_addr[0] === 32'h0000_0030);
            check("INV: invalidation core ID = 0",               captured_inv_id[0]   === 2'd0);
        end

        // ====================================================
        // TEST 9: Multiple writes - invalidation queue drains all
        // ====================================================
        $display("\n--- TEST 9: Invalidation Queue Drains Multiple Entries ---");
        captured_inv_addr.delete();
        captured_inv_id.delete();
        // Write from all 4 cores to different addresses
        do_write(0, 32'h0000_0080, 256'h1);
        do_write(1, 32'h0000_0090, 256'h2);
        do_write(2, 32'h0000_00A0, 256'h3);
        do_write(3, 32'h0000_00B0, 256'h4);
        // Give the queue plenty of time to drain
        repeat(20) @(posedge i_clk); #1;
        check("INV_QUEUE: all 4 invalidations broadcast", captured_inv_addr.size() === 4);

        // ====================================================
        // TEST 10: Back-to-back requests (no idle cycle)
        // ====================================================
        $display("\n--- TEST 10: Back-to-Back Read Requests ---");
        wdata_0 = 256'hC0DE_C0DE_C0DE_C0DE_C0DE_C0DE_C0DE_C0DE_C0DE_C0DE_C0DE_C0DE_C0DE_C0DE_C0DE_C0DE;
        do_write(0, 32'h0000_00C0, wdata_0);
        @(posedge i_clk); #1;
        // Issue read
        L1_0_req = 1; L1_0_addr = 32'h0000_00C0;
        @(posedge i_clk); #1;
        // On same cycle keep req high for second request
        @(posedge i_clk); #1;
        check("BB_READ: ready stays high on back-to-back req", L1_0_ready === 1'b1);
        check("BB_READ: data stable on back-to-back req",      L1_0_data_out === wdata_0);
        idle_all();
        @(posedge i_clk); #1;

        // ====================================================
        // TEST 11: Reset mid-operation clears outputs
        // ====================================================
        $display("\n--- TEST 11: Reset Mid-Operation ---");
        // Start a write then immediately reset
        L1_0_write = 1; L1_0_addr = 32'h0000_00D0;
        L1_0_data_in = 256'hDEAD;
        @(posedge i_clk); #1;
        idle_all();
        i_rst = 1;
        @(posedge i_clk); #1;
        check("RST_MID: L1_0_ready  clears on mid-op reset", L1_0_ready  === 1'b0);
        check("RST_MID: L1_0_data_out clears on reset",       L1_0_data_out === 256'b0);
        check("RST_MID: Inv_ready   clears on reset",         Inv_ready   === 1'b0);
        i_rst = 0;
        @(posedge i_clk); #1;

        // ====================================================
        // TEST 12: Read without prior write returns ready
        //          (data is undefined/zero from reset, but
        //           ready must still assert)
        // ====================================================
        $display("\n--- TEST 12: Read Returns Ready (cold cache) ---");
        i_rst = 1; repeat(2) @(posedge i_clk); #1; i_rst = 0;
        @(posedge i_clk); #1;
        L1_3_req = 1; L1_3_addr = 32'h0000_0030;
        @(posedge i_clk); #1;
        check("COLD_READ: ready asserts even on cold read", L1_3_ready === 1'b1);
        idle_all();
        @(posedge i_clk); #1;

        // ====================================================
        // Summary
        // ====================================================
        $display("\n======================================");
        $display("  Results: %0d PASSED, %0d FAILED", pass_count, fail_count);
        $display("======================================\n");

        if (fail_count == 0)
            $display("ALL TESTS PASSED");
        else
            $display("SOME TESTS FAILED - review output above");

        $finish;
    end

    // -------------------------------------------------------
    // Timeout watchdog (prevent infinite sim)
    // -------------------------------------------------------
    initial begin
        #100000;
        $display("[TIMEOUT] Simulation exceeded time limit.");
        $finish;
    end

    // -------------------------------------------------------
    // Optional waveform dump
    // -------------------------------------------------------
    initial begin
        $dumpfile("otter_l2_cache_tb.vcd");
        $dumpvars(0, otter_l2_cache_tb);
    end

endmodule