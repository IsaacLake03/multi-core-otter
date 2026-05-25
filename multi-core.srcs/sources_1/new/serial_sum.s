# =============================================================================
# serial_sum.s
#
# Single-core baseline that performs the *same* total computation as
# parallel_sum.s, but on one core only.  Use this to measure baseline cycle
# count; comparing T_serial / T_parallel gives the speedup of the multicore.
#
# Workload : sum of 1..4000.
#            Result = 4000 * 4001 / 2 = 8,002,000  (= 0x007A1240)
#
# Boot assumption (single-core run):
#   Testbench/SoC top must hold intr_in = 2'b11 on cores 1, 2, 3 during reset
#   so they boot SLEEPING and never wake up (this program issues no wake
#   stores).  Core 0 boots running at PC=0.
#
# Publish protocol:
#   sw <result>, 0(0x00001000)   -> publish final value to cache (peek
#                                   DUT.core0.DataCache.data_array[128][31:0])
#   sw <anything>, 0(0x12000004) -> self-sleep this core
#
# RV32I only.
# =============================================================================

.text

_start:
    # === sum 1..4000, single threaded ===
    li      a0, 0                   # accumulator
    li      a1, 1                   # i
    li      a2, 4001                # end (exclusive)
serial_loop:
    add     a0, a0, a1
    addi    a1, a1, 1
    bne     a1, a2, serial_loop

    # publish result to cache (cacheable address, < 0x11000000 IO threshold)
    li      t0, 0x00001000
    sw      a0, 0(t0)

    # park
    li      t1, 0x12000004
    sw      zero, 0(t1)
done:
    j       done                    # safety net if sleep edge is missed
