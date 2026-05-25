`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Module Name: tb_multi_core_cache
// Description: Integration testbench for multi_core_cache (4x L1 + simple L2).
//
// L2 coherence model: writeback-triggered broadcast.
//   L2 only broadcasts when it receives L1_N_write (eviction writeback).
//   So invalidation fires when a Modified line is evicted from an L1,
//   not on every write hit.
//
// Address map (unique in L1 index [12:5]):
//   0x1000  index 0x80  Tests 1-4
//   0x1100  index 0x88  Tests 5-6
//   0x1200  index 0x90  Tests 5-6
//   0x1300  index 0x98  Test 7
//   0x0020  index 0x01  Test 7
//   0x3000  index 0x80  eviction trigger for 0x1000 (same L1 index, different tag)
//   0x3100  index 0x88  eviction trigger for 0x1100
//////////////////////////////////////////////////////////////////////////////////

module tb_multi_core_cache;

    parameter CLK_PERIOD = 10;
    parameter TIMEOUT    = 800;

    reg i_clk, i_rst;

    reg  [31:0] C_addr  [0:3];
    reg  [31:0] C_din   [0:3];
    reg         C_mread [0:3];
    reg         C_mwrite[0:3];
    reg  [1:0]  C_msize [0:3];
    wire [31:0] C_dout  [0:3];
    wire        C_stall [0:3];
    wire        C_valid [0:3];

    integer test_num, pass_count, fail_count, total_tests;
    reg [31:0] rd_data;

    // ----------------------------------------
    // DUT
    // ----------------------------------------
    multi_core_cache #(.L1_LINES(256),.L2_LINES(1024)) dut (
        .i_clk(i_clk),.i_rst(i_rst),
        .C0_data_addr(C_addr[0]),.C0_data_in(C_din[0]),
        .C0_mem_read(C_mread[0]),.C0_mem_write(C_mwrite[0]),.C0_mem_size(C_msize[0]),
        .C0_data_out(C_dout[0]),.C0_stall(C_stall[0]),.C0_data_valid(C_valid[0]),
        .C1_data_addr(C_addr[1]),.C1_data_in(C_din[1]),
        .C1_mem_read(C_mread[1]),.C1_mem_write(C_mwrite[1]),.C1_mem_size(C_msize[1]),
        .C1_data_out(C_dout[1]),.C1_stall(C_stall[1]),.C1_data_valid(C_valid[1]),
        .C2_data_addr(C_addr[2]),.C2_data_in(C_din[2]),
        .C2_mem_read(C_mread[2]),.C2_mem_write(C_mwrite[2]),.C2_mem_size(C_msize[2]),
        .C2_data_out(C_dout[2]),.C2_stall(C_stall[2]),.C2_data_valid(C_valid[2]),
        .C3_data_addr(C_addr[3]),.C3_data_in(C_din[3]),
        .C3_mem_read(C_mread[3]),.C3_mem_write(C_mwrite[3]),.C3_mem_size(C_msize[3]),
        .C3_data_out(C_dout[3]),.C3_stall(C_stall[3]),.C3_data_valid(C_valid[3]));

    initial begin i_clk=0; forever #(CLK_PERIOD/2) i_clk=~i_clk; end

    // ----------------------------------------
    // Tasks
    // ----------------------------------------
    integer ci;
    task reset_dut;
        begin
            i_rst=1;
            for (ci=0;ci<4;ci=ci+1) begin
                C_addr[ci]=0; C_din[ci]=0;
                C_mread[ci]=0; C_mwrite[ci]=0; C_msize[ci]=2'b10;
            end
            repeat(6) @(posedge i_clk);
            i_rst=0;
            @(posedge i_clk);
            // Zero L2 memory so cold reads return 0, not X
            begin
                integer m;
                for (m=0; m<1024; m=m+1)
                    dut.L2.memory[m] = 256'h0;
            end
        end
    endtask

    task core_read;
        input integer  core;
        input  [31:0]  addr;
        input  [1:0]   size;
        output [31:0]  data;
        integer tc;
        begin
            C_addr[core]=addr; C_mread[core]=1; C_mwrite[core]=0; C_msize[core]=size;
            @(posedge i_clk);
            tc=0;
            while (!C_valid[core] && tc<TIMEOUT) begin @(posedge i_clk); tc=tc+1; end
            if (tc>=TIMEOUT) begin
                $display("ERROR: read timeout core=%0d addr=0x%08h",core,addr);
                fail_count=fail_count+1;
            end
            data=C_dout[core];
            @(posedge i_clk);
            C_mread[core]=0; C_addr[core]=0;
        end
    endtask

    task core_write;
        input integer core;
        input [31:0] addr, wdata;
        input [1:0]  size;
        integer tc;
        begin
            C_addr[core]=addr; C_din[core]=wdata;
            C_mread[core]=0; C_mwrite[core]=1; C_msize[core]=size;
            @(posedge i_clk);
            tc=0;
            while (!C_stall[core] && tc<10) begin @(posedge i_clk); tc=tc+1; end
            tc=0;
            while (C_stall[core] && tc<TIMEOUT) begin @(posedge i_clk); tc=tc+1; end
            if (tc>=TIMEOUT) begin
                $display("ERROR: write timeout core=%0d addr=0x%08h",core,addr);
                fail_count=fail_count+1;
            end
            @(posedge i_clk);
            C_mwrite[core]=0; C_addr[core]=0; C_din[core]=0;
        end
    endtask

    task assert_equal;
        input [31:0]  actual, expected;
        input [255:0] msg;
        begin
            total_tests=total_tests+1;
            if (actual!==expected) begin
                $display("FAIL [Test %0d]: %s",test_num,msg);
                $display("      Expected: 0x%08h  Got: 0x%08h",expected,actual);
                fail_count=fail_count+1;
            end else begin
                $display("PASS [Test %0d]: %s",test_num,msg);
                pass_count=pass_count+1;
            end
        end
    endtask

    task assert_true;
        input        condition;
        input [255:0] msg;
        begin
            total_tests=total_tests+1;
            if (!condition) begin
                $display("FAIL [Test %0d]: %s",test_num,msg);
                fail_count=fail_count+1;
            end else begin
                $display("PASS [Test %0d]: %s",test_num,msg);
                pass_count=pass_count+1;
            end
        end
    endtask

    // Deadlock watchdog
    integer stall_ctr [0:3];
    genvar g;
    generate
        for (g=0;g<4;g=g+1) begin : wdog
            always @(posedge i_clk) begin
                if (i_rst) stall_ctr[g]<=0;
                else if (C_stall[g]) begin
                    stall_ctr[g]<=stall_ctr[g]+1;
                    if (stall_ctr[g]>1000)
                        $error("DEADLOCK: core %0d stalled >1000 cycles",g);
                end else stall_ctr[g]<=0;
            end
        end
    endgenerate

    // ----------------------------------------
    // Tests
    // ----------------------------------------
    initial begin
        $display("\n========================================");
        $display("  Multi-Core Cache Integration Testbench");
        $display("========================================\n");
        test_num=0; pass_count=0; fail_count=0; total_tests=0;
        reset_dut();
        repeat(5) @(posedge i_clk);

        // ============================================================
        // TEST 1: Read miss -> L2 fill -> Shared
        // ============================================================
        test_num=1;
        $display("--- TEST %0d: Read miss -> L2 fill ---",test_num);
        core_read(0, 32'h1000, 2'b10, rd_data);
        assert_equal(rd_data, 32'h0, "C0 cold read returns 0");
        assert_equal({30'h0,dut.L1_0.state_array[8'h80]},{30'h0,2'b01},"C0 line = Shared");

        // ============================================================
        // TEST 2: Write -> Modified
        // ============================================================
        test_num=2;
        $display("\n--- TEST %0d: Write -> Modified ---",test_num);
        core_write(0, 32'h1000, 32'hDEADBEEF, 2'b10);
        repeat(3) @(posedge i_clk);
        assert_equal({30'h0,dut.L1_0.state_array[8'h80]},{30'h0,2'b11},"C0 line = Modified");

        // ============================================================
        // TEST 3: Read hit on Modified line
        // ============================================================
        test_num=3;
        $display("\n--- TEST %0d: Read hit (Modified) ---",test_num);
        core_read(0, 32'h1000, 2'b10, rd_data);
        assert_equal(rd_data, 32'hDEADBEEF, "C0 read hit returns written value");

        // ============================================================
        // TEST 4: Coherence via eviction writeback + broadcast
        //
        // Protocol:
        //   1. C0 writes 0x1000 = 0xCAFEBABE  -> Modified in C0
        //   2. C1 reads  0x1000               -> Shared in C1 (stale from L2)
        //   3. C0 reads  0x3000 (same L1 index, different tag)
        //      -> evicts C0's Modified 0x1000
        //      -> L1 STATE_WRITEBACK: L2_write asserted with 0xCAFEBABE
        //      -> L2 stores the line and queues broadcast for slot 0
        //      -> L2 broadcast fires: Inv_addr=0x1000, Inv_id=0, Inv_ready=1
        //      -> C1's snoop fires (inv_id=0 != usr_id=1): C1 line invalidated
        //   4. C1 re-reads 0x1000 -> L2 returns 0xCAFEBABE
        // ============================================================
        test_num=4;
        $display("\n--- TEST %0d: Coherence via eviction broadcast ---",test_num);

        core_write(0, 32'h1000, 32'hCAFEBABE, 2'b10);
        repeat(2) @(posedge i_clk);

        // C1 fetches 0x1000 from L2 (gets whatever L2 currently has)
        core_read(1, 32'h1000, 2'b10, rd_data);
        assert_true(dut.L1_1.valid_array[8'h80], "C1 cached 0x1000");

        // Force C0 to evict 0x1000 by accessing 0x3000 (same L1 index 0x80)
        core_read(0, 32'h3000, 2'b10, rd_data);
        // Wait for L2 broadcast queue to drain (round-robin scans 4 slots -> 4+ cycles)
        repeat(15) @(posedge i_clk);

        assert_equal({30'h0,dut.L1_1.state_array[8'h80]},{30'h0,2'b00},
                     "C1 line invalidated by broadcast");

        // C1 re-reads -> miss -> gets written-back value from L2
        core_read(1, 32'h1000, 2'b10, rd_data);
        assert_equal(rd_data, 32'hCAFEBABE, "C1 re-fetched correct value");

        // ============================================================
        // TEST 5: Writer not self-invalidated (snoop_id filter)
        //   C0 writes 0x1100, C1 caches it, C0 evicts -> broadcast.
        //   C1 should be invalidated. C0 (the writer) should not be.
        // ============================================================
        test_num=5;
        $display("\n--- TEST %0d: Writer not self-invalidated ---",test_num);

        core_write(0, 32'h1100, 32'hFEEDBEEF, 2'b10);
        core_read(1,  32'h1100, 2'b10, rd_data);
        assert_true(dut.L1_1.valid_array[8'h88], "C1 cached 0x1100");

        // Evict C0's 0x1100 via 0x3100 (same L1 index 0x88)
        core_read(0, 32'h3100, 2'b10, rd_data);
        repeat(15) @(posedge i_clk);

        // C1 should be invalidated
        assert_equal({30'h0,dut.L1_1.state_array[8'h88]},{30'h0,2'b00},
                     "C1 0x1100 invalidated by broadcast");

        // C0 re-fetches 0x1100 from L2 and gets the evicted value back
        core_read(0, 32'h1100, 2'b10, rd_data);
        assert_equal(rd_data, 32'hFEEDBEEF,
                     "C0 re-reads correct value (not self-invalidated)");

        // ============================================================
        // TEST 6: Independent addresses - no cross-interference
        // ============================================================
        test_num=6;
        $display("\n--- TEST %0d: Independent addresses ---",test_num);
        core_write(0, 32'h1100, 32'hAAAAAAAA, 2'b10);
        core_write(1, 32'h1200, 32'hBBBBBBBB, 2'b10);
        repeat(5) @(posedge i_clk);
        core_read(0, 32'h1100, 2'b10, rd_data);
        assert_equal(rd_data, 32'hAAAAAAAA, "C0 private write intact");
        core_read(1, 32'h1200, 2'b10, rd_data);
        assert_equal(rd_data, 32'hBBBBBBBB, "C1 private write intact");

        // ============================================================
        // TEST 7: All four cores active
        // ============================================================
        test_num=7;
        $display("\n--- TEST %0d: All four cores write and read back ---",test_num);
        core_write(0, 32'h1100, 32'hC0C0C0C0, 2'b10);
        core_write(1, 32'h1200, 32'hC1C1C1C1, 2'b10);
        core_write(2, 32'h1300, 32'hC2C2C2C2, 2'b10);
        core_write(3, 32'h0020, 32'hC3C3C3C3, 2'b10);
        repeat(5) @(posedge i_clk);
        core_read(0, 32'h1100, 2'b10, rd_data);
        assert_equal(rd_data, 32'hC0C0C0C0, "C0 read-after-write correct");
        core_read(1, 32'h1200, 2'b10, rd_data);
        assert_equal(rd_data, 32'hC1C1C1C1, "C1 read-after-write correct");
        core_read(2, 32'h1300, 2'b10, rd_data);
        assert_equal(rd_data, 32'hC2C2C2C2, "C2 read-after-write correct");
        core_read(3, 32'h0020, 2'b10, rd_data);
        assert_equal(rd_data, 32'hC3C3C3C3, "C3 read-after-write correct");

        // ============================================================
        // TEST 8: Reset clears all L1s
        // ============================================================
        test_num=8;
        $display("\n--- TEST %0d: Reset clears all L1 caches ---",test_num);
        reset_dut();
        begin
            integer all_inv, idx;
            all_inv=1;
            for (idx=0;idx<256;idx=idx+1) begin
                if (dut.L1_0.valid_array[idx]) all_inv=0;
                if (dut.L1_1.valid_array[idx]) all_inv=0;
                if (dut.L1_2.valid_array[idx]) all_inv=0;
                if (dut.L1_3.valid_array[idx]) all_inv=0;
            end
            assert_true(all_inv,"All L1 lines invalid after reset");
        end

        #100;
        $display("\n========================================");
        $display("Test Summary");
        $display("========================================");
        $display("Total: %0d  Pass: %0d  Fail: %0d  (%0d%%)",
                 total_tests,pass_count,fail_count,
                 (pass_count*100)/total_tests);
        $display("========================================\n");
        if (fail_count==0) $display("*** ALL TESTS PASSED! ***\n");
        else               $display("!!! SOME TESTS FAILED !!!\n");
        $finish;
    end

    initial begin #20000000; $display("ERROR: Timeout"); $finish; end
    initial begin $dumpfile("tb_multi_core_cache.vcd"); $dumpvars(0,tb_multi_core_cache); end

endmodule