# =============================================================================
# parallel_sum.s
#
# Parallel RISC-V workload for the 4-core OTTER multicore.
#
# Workload : sum 1..1000 split four ways, then core 0 aggregates the partial
#            sums in cache and publishes the total at MEM[0x1000].
#
#            Total = 1000 * 1001 / 2 = 500,500  (= 0x0007A314)
#              Core 0 : 1..250     ->  31,375   (0x00007A8F)
#              Core 1 : 251..500   ->  93,875   (0x00016EB3)
#              Core 2 : 501..750   -> 156,375   (0x000262D7)
#              Core 3 : 751..1000  -> 218,875   (0x0003577B)
#
# Aggregation memory map (each partial in its own L1 cache line so that
# concurrent writes from different cores don't race on the same line):
#   0x1000  : final total       (written by core 0, line 128)
#   0x1020  : core 1 partial    (line 129)
#   0x1040  : core 2 partial    (line 130)
#   0x1060  : core 3 partial    (line 131)
#
# Boot assumption (matches the existing heartbeat setup):
#   At reset the testbench/SoC top must hold intr_in = 2'b11 on cores 1,2,3
#   so they boot in the SLEEPING state.  Core 0 boots running at PC=0.
#   Core 0 then dispatches workers via sw to 0x12000000.
#
# Memory map used by the OTTER:
#   0x11000000+ : IOBUS (cache-bypassed, write-only telemetry)
#   0x12000000  : sw rs2 = wake lowest sleeping core != self at PC=rs2
#   0x12000004  : sw <anything> = self-sleep this core
#
# RV32I only (the OTTER ALU has no M-extension).  Assemble with:
#   riscv32-unknown-elf-as -march=rv32i -mabi=ilp32 parallel_sum.s -o p.o
#   riscv32-unknown-elf-ld -Ttext=0 -e _start p.o -o p.elf
#   riscv32-unknown-elf-objcopy -O verilog --verilog-data-width=4 p.elf p.mem
# =============================================================================

.text

# -----------------------------------------------------------------------------
# _start : runs on core 0 only (cores 1-3 are asleep at this point)
# -----------------------------------------------------------------------------
_start:
    li      t0, 0x12000000          # inter-core wake port

    # wake core 1 -> jumps to core1_entry
    la      t1, core1_entry
    sw      t1, 0(t0)

    # wake core 2 -> jumps to core2_entry
    la      t1, core2_entry
    sw      t1, 0(t0)

    # wake core 3 -> jumps to core3_entry
    la      t1, core3_entry
    sw      t1, 0(t0)

    # core 0's chunk: sum 1..250
    li      a0, 0                   # accumulator
    li      a1, 1                   # i
    li      a2, 251                 # end (exclusive)
core0_loop:
    add     a0, a0, a1
    addi    a1, a1, 1
    bne     a1, a2, core0_loop

    # publish core 0's partial to IOBUS (debug)
    li      t0, 0x11000000
    sw      a0, 0(t0)

    # save core 0's partial; we'll need it for the aggregation
    mv      t5, a0

    # ------------------------------------------------------------------
    # Wait for cores 1..3 to deposit their partials.  Each lw misses on
    # the first iteration and reads 0 from L2; once a remote core writes,
    # the L2 broadcasts an invalidate, our L1 line goes Invalid, and the
    # next lw refetches the new value.  Polling order is arbitrary --
    # by the time we exit core 1's loop, cores 2 and 3 have most likely
    # already finished too.
    # ------------------------------------------------------------------
    li      t6, 0x1020              # core 1 partial slot
core0_wait_c1:
    lw      t2, 0(t6)
    beq     t2, x0, core0_wait_c1

    li      t6, 0x1040              # core 2 partial slot
core0_wait_c2:
    lw      t3, 0(t6)
    beq     t3, x0, core0_wait_c2

    li      t6, 0x1060              # core 3 partial slot
core0_wait_c3:
    lw      t4, 0(t6)
    beq     t4, x0, core0_wait_c3

    # aggregate: a0 = c0 + c1 + c2 + c3
    add     a0, t5, t2
    add     a0, a0, t3
    add     a0, a0, t4

    # store final total to MEM[0x1000]
    li      t0, 0x1000
    sw      a0, 0(t0)

    # publish total to IOBUS
    li      t0, 0x11000000
    sw      a0, 0(t0)

    # park
    li      t1, 0x12000004
    sw      zero, 0(t1)
core0_park:
    j       core0_park              # safety net if sleep edge is missed


# -----------------------------------------------------------------------------
# core 1 : sum 251..500
# -----------------------------------------------------------------------------
core1_entry:
    li      a0, 0
    li      a1, 251
    li      a2, 501
core1_loop:
    add     a0, a0, a1
    addi    a1, a1, 1
    bne     a1, a2, core1_loop

    # publish partial to IOBUS (debug)
    li      t0, 0x11000000
    sw      a0, 0(t0)

    # deposit partial in its own cache line for core 0 to pick up
    li      t0, 0x1020
    sw      a0, 0(t0)

    li      t1, 0x12000004
    sw      zero, 0(t1)
core1_park:
    j       core1_park


# -----------------------------------------------------------------------------
# core 2 : sum 501..750
# -----------------------------------------------------------------------------
core2_entry:
    li      a0, 0
    li      a1, 501
    li      a2, 751
core2_loop:
    add     a0, a0, a1
    addi    a1, a1, 1
    bne     a1, a2, core2_loop

    li      t0, 0x11000000
    sw      a0, 0(t0)

    li      t0, 0x1040
    sw      a0, 0(t0)

    li      t1, 0x12000004
    sw      zero, 0(t1)
core2_park:
    j       core2_park


# -----------------------------------------------------------------------------
# core 3 : sum 751..1000
# -----------------------------------------------------------------------------
core3_entry:
    li      a0, 0
    li      a1, 751
    li      a2, 1001
core3_loop:
    add     a0, a0, a1
    addi    a1, a1, 1
    bne     a1, a2, core3_loop

    li      t0, 0x11000000
    sw      a0, 0(t0)

    li      t0, 0x1060
    sw      a0, 0(t0)

    li      t1, 0x12000004
    sw      zero, 0(t1)
core3_park:
    j       core3_park
