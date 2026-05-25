`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// tb_multi_core_top
// Exercises the 4-core OTTER system running heartbeat.s.
//
// Expected behavior:
//   Core 0 boots running, stores to 0x12000000 three times to wake cores 1..3
//   (arbiter routes them to c1, c2, c3 in order), then all four cores spin
//   forever incrementing their own counter:
//     core 0 -> MEM[0x1000]   (L1 line 128, word 0)
//     core 1 -> MEM[0x1020]   (L1 line 129, word 0)
//     core 2 -> MEM[0x1040]   (L1 line 130, word 0)
//     core 3 -> MEM[0x1060]   (L1 line 131, word 0)
//
// Each counter stays in its owning core's L1 (no eviction pressure, no sharing)
// so we peek via hierarchical references into data_array[] rather than waiting
// for L2 writeback.
//////////////////////////////////////////////////////////////////////////////////
module tb_multi_core_top;

    parameter CLK_PERIOD = 10;        // ns
    parameter BOOT_CYCLES = 200;      // reset + core 0 wakes cores 1..3
    parameter SAMPLE_CYCLES = 2000;   // report counters every this many cycles
    parameter SAMPLE_COUNT = 5;       // number of post-boot samples

    logic        CLK, RST;
    logic [31:0] C0_IOBUS_IN, C1_IOBUS_IN, C2_IOBUS_IN, C3_IOBUS_IN;
    logic        C0_IOBUS_WR, C1_IOBUS_WR, C2_IOBUS_WR, C3_IOBUS_WR;
    logic [31:0] C0_IOBUS_OUT, C1_IOBUS_OUT, C2_IOBUS_OUT, C3_IOBUS_OUT;
    logic [31:0] C0_IOBUS_ADDR, C1_IOBUS_ADDR, C2_IOBUS_ADDR, C3_IOBUS_ADDR;

    multi_core_top DUT (
        .CLK(CLK), .RST(RST),
        .C0_IOBUS_IN(C0_IOBUS_IN), .C1_IOBUS_IN(C1_IOBUS_IN),
        .C2_IOBUS_IN(C2_IOBUS_IN), .C3_IOBUS_IN(C3_IOBUS_IN),
        .C0_IOBUS_WR(C0_IOBUS_WR), .C1_IOBUS_WR(C1_IOBUS_WR),
        .C2_IOBUS_WR(C2_IOBUS_WR), .C3_IOBUS_WR(C3_IOBUS_WR),
        .C0_IOBUS_OUT(C0_IOBUS_OUT), .C1_IOBUS_OUT(C1_IOBUS_OUT),
        .C2_IOBUS_OUT(C2_IOBUS_OUT), .C3_IOBUS_OUT(C3_IOBUS_OUT),
        .C0_IOBUS_ADDR(C0_IOBUS_ADDR), .C1_IOBUS_ADDR(C1_IOBUS_ADDR),
        .C2_IOBUS_ADDR(C2_IOBUS_ADDR), .C3_IOBUS_ADDR(C3_IOBUS_ADDR)
    );

    // ----------------------------------------------------------------
    // Clock
    // ----------------------------------------------------------------
    initial CLK = 0;
    always #(CLK_PERIOD/2) CLK = ~CLK;

    // ----------------------------------------------------------------
    // Tie off external IOBUS inputs (no switches/periph in this test)
    // ----------------------------------------------------------------
    initial begin
        C0_IOBUS_IN = 32'h0;
        C1_IOBUS_IN = 32'h0;
        C2_IOBUS_IN = 32'h0;
        C3_IOBUS_IN = 32'h0;
    end

    // ----------------------------------------------------------------
    // Trace IOBUS writes (wake pulses show up at addr 0x12000000)
    // ----------------------------------------------------------------
    always @(posedge CLK) begin
        if (C0_IOBUS_WR) $display("[IOBUS c0] t=%0t addr=%08h data=%08h", $time, C0_IOBUS_ADDR, C0_IOBUS_OUT);
        if (C1_IOBUS_WR) $display("[IOBUS c1] t=%0t addr=%08h data=%08h", $time, C1_IOBUS_ADDR, C1_IOBUS_OUT);
        if (C2_IOBUS_WR) $display("[IOBUS c2] t=%0t addr=%08h data=%08h", $time, C2_IOBUS_ADDR, C2_IOBUS_OUT);
        if (C3_IOBUS_WR) $display("[IOBUS c3] t=%0t addr=%08h data=%08h", $time, C3_IOBUS_ADDR, C3_IOBUS_OUT);
    end

    // ----------------------------------------------------------------
    // Wake-status edge trace (helps confirm arbiter routed each wake)
    // ----------------------------------------------------------------
    logic c1_was_sleeping, c2_was_sleeping, c3_was_sleeping;
    initial {c1_was_sleeping, c2_was_sleeping, c3_was_sleeping} = 3'b111;
    always @(posedge CLK) begin
        if (!RST) begin
            if (c1_was_sleeping && !DUT.c1_sleeping)
                $display("[WAKE] t=%0t  core 1 woke up", $time);
            if (c2_was_sleeping && !DUT.c2_sleeping)
                $display("[WAKE] t=%0t  core 2 woke up", $time);
            if (c3_was_sleeping && !DUT.c3_sleeping)
                $display("[WAKE] t=%0t  core 3 woke up", $time);
            c1_was_sleeping <= DUT.c1_sleeping;
            c2_was_sleeping <= DUT.c2_sleeping;
            c3_was_sleeping <= DUT.c3_sleeping;
        end
    end

    // ----------------------------------------------------------------
    // Reset + periodic counter dump
    // Each core's counter lives in its OWN L1 at line index = addr[12:5]:
    //   0x1000 -> 128,  0x1020 -> 129,  0x1040 -> 130,  0x1060 -> 131
    // Word 0 of each line is bits [31:0].
    // ----------------------------------------------------------------
    integer i;
    initial begin
        RST = 1'b1;
        repeat(4) @(posedge CLK);
        RST = 1'b0;

        // Let core 0 finish waking cores 1..3 and everyone get going
        repeat(BOOT_CYCLES) @(posedge CLK);

        for (i = 0; i < SAMPLE_COUNT; i = i + 1) begin
            repeat(SAMPLE_CYCLES) @(posedge CLK);
            $display("---- sample %0d @ t=%0t ----", i, $time);
            $display("  c0: ctr=%0d  sleeping=%b", DUT.core0.DataCache.data_array[128][31:0], DUT.c0_sleeping);
            $display("  c1: ctr=%0d  sleeping=%b", DUT.core1.DataCache.data_array[129][31:0], DUT.c1_sleeping);
            $display("  c2: ctr=%0d  sleeping=%b", DUT.core2.DataCache.data_array[130][31:0], DUT.c2_sleeping);
            $display("  c3: ctr=%0d  sleeping=%b", DUT.core3.DataCache.data_array[131][31:0], DUT.c3_sleeping);
        end

        $display("=================================================");
        $display("Final counters @ t=%0t:", $time);
        $display("  core 0 (MEM[0x1000]) = %0d", DUT.core0.DataCache.data_array[128][31:0]);
        $display("  core 1 (MEM[0x1020]) = %0d", DUT.core1.DataCache.data_array[129][31:0]);
        $display("  core 2 (MEM[0x1040]) = %0d", DUT.core2.DataCache.data_array[130][31:0]);
        $display("  core 3 (MEM[0x1060]) = %0d", DUT.core3.DataCache.data_array[131][31:0]);
        $display("=================================================");
        $finish;
    end

endmodule
