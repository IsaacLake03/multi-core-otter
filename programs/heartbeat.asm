# ============================================================================
# heartbeat.s
#
# 4-core independence + memory smoke test for the OTTER multi-core system.
#
# Core 0 boots running, wakes cores 1..3 (each pointed at its own entry),
# then enters its own counter loop. All four cores spin forever incrementing
# a dedicated memory word. Each counter sits on its own L1/L2 cache line so
# there's no coherence traffic.
#
# Wake protocol (see interrupt_arbiter.sv):
#   sw <target_pc>, (x31)    where x31 = 0x12000000
#     -> wakes lowest-indexed sleeping core and jumps it to <target_pc>.
#
# Counter memory map (one per cache line, 32 B apart):
#   0x1000 -> core 0
#   0x1020 -> core 1
#   0x1040 -> core 2
#   0x1060 -> core 3
# ============================================================================

.text

_start:
    # Only core 0 is running; cores 1..3 booted asleep.
    #li t6, 0x12000000 # Actual MMIO address
    li t6, 0x12000 #For Rars testing

    la t0, core1_entry
    sw t0, 0(t6)

    la t0, core2_entry
    sw t0, 0(t6)

    la t0, core3_entry
    sw t0, 0(t6)

    # fall through into core 0's loop
core0_entry:
    li t0, 0x1000
core0_loop:
    lw t1, 0(t0)
    addi t1, t1, 1
    sw t1, 0(t0)
    j core0_loop

core1_entry:
    li t0, 0x1020
core1_loop:
    lw t1, 0(t0)
    addi t1, t1, 1
    sw t1, 0(t0)
    j core1_loop

core2_entry:
    li t0, 0x1040
core2_loop:
    lw t1, 0(t0)
    addi t1, t1, 1
    sw t1, 0(t0)
    j core2_loop

core3_entry:
    li t0, 0x1060
core3_loop:
    lw t1, 0(t0)
    addi t1, t1, 1
    sw t1, 0(t0)
    j core3_loop
