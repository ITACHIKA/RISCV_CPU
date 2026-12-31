.section .text
.globl _start

# x31: 0 = running, 1 = pass, -1 = fail.
# On failure, x29 is the check number, x28 is the observed value,
# and x30 is the expected value. x29 is cleared on pass.
.macro check number, actual, expected
    li  x29, \number
    li  x30, \expected
    mv  x28, \actual
    bne x28, x30, fail
.endm

_start:
    li  x31, 0
    li  x29, 0
    li  s0, 100
    li  s1, 200
    li  s2, -2
    li  s3, -3
    li  s4, 0x7fffffff           # INT32_MAX
    li  s5, 2
    li  s6, 0x80000000           # INT32_MIN or 2^31
    li  s7, -1                   # UINT32_MAX when interpreted as unsigned

    # MUL: low word, including wraparound and zero operands.
    mul t1, s0, s1
    check 1, t1, 20000
    mul t1, s2, s3
    check 2, t1, 6
    mul t1, s2, s1
    check 3, t1, -400
    mul t1, s4, s5
    check 4, t1, 0xfffffffe
    mul t1, s6, s7
    check 5, t1, 0x80000000
    mul t1, x0, s1
    check 6, t1, 0
    mul t1, s0, x0
    check 7, t1, 0
    mul t1, s6, s6
    check 8, t1, 0

    # MULH: signed high word, exercising each operand's sign correction.
    mulh t1, s2, s3
    check 9, t1, 0
    mulh t1, s2, s1
    check 10, t1, -1
    li   t0, 0x40000000
    mulh t1, t0, s6
    check 11, t1, 0xe0000000
    mulh t1, s6, s6
    check 12, t1, 0x40000000
    mulh t1, s4, s4
    check 13, t1, 0x3fffffff

    # MULHSU: only rs1 is signed. Swapping -2 and -1 changes the high word.
    mulhsu t1, s2, s7
    check 14, t1, 0xfffffffe
    mulhsu t1, s7, s2
    check 15, t1, 0xffffffff
    mulhsu t1, s4, s7
    check 16, t1, 0x7ffffffe
    mulhsu t1, s6, s7
    check 17, t1, 0x80000000

    # MULHU: unsigned high word with bit 31 set in the inputs.
    mulhu t1, s7, s7
    check 18, t1, 0xfffffffe
    mulhu t1, s6, s7
    check 19, t1, 0x7fffffff
    mulhu t1, s6, s5
    check 20, t1, 1
    mulhu t1, s7, x0
    check 21, t1, 0

    # Destination overlaps rs1, rs2, or both. A write to x0 has no effect.
    li  t1, 7
    mul t1, t1, s5
    check 22, t1, 14
    li  t1, 9
    mul t1, s5, t1
    check 23, t1, 18
    li  t1, -9
    mul t1, t1, t1
    check 24, t1, 81
    mul x0, s0, s1
    addi t1, x0, 1
    check 25, t1, 1

    # Feed rs1 from WB and rs2 from MEM in the same cycle.
    li  t0, 7
    li  t1, 9
    mul t2, t0, t1
    check 26, t2, 63

    # Read the same product at each forwarding distance.
    mul  t0, s0, s5
    addi a0, t0, 1               # MEM-to-EX
    addi a1, t0, 2               # WB-to-EX
    addi a2, t0, 3               # WB-to-ID
    addi a3, t0, 4               # Register file after writeback
    check 27, a0, 201
    check 28, a1, 202
    check 29, a2, 203
    check 30, a3, 204

    # Back-to-back multiply dependencies and forwarding priority.
    mul t0, s5, s3
    mul t1, t0, t0
    mul t2, s5, t1
    check 31, t2, 72
    mul  t0, s0, s5
    mul  t0, s1, s5
    addi t1, t0, 1               # Newer MEM result wins over older WB result.
    check 32, t1, 401

    # Load-use stalls on each source, then multiply-to-store forwarding.
    lui s8, 0x80000              # DMEM base
    sw  s3, 0(s8)
    lw  t0, 0(s8)
    mul t1, t0, s5
    check 33, t1, -6
    lw  t0, 0(s8)
    mul t1, s5, t0
    check 34, t1, -6
    mulhu t0, s7, s7
    sw    t0, 4(s8)
    lw    t1, 4(s8)
    check 35, t1, 0xfffffffe

    # A branch consumes the product immediately. The redirect flushes
    # the two wrong-path multiplies before they can overwrite a0 and a1.
    li  a0, 9
    li  a1, 10
    li  x29, 36
    li  x30, 200
    mul t0, s0, s5
    beq t0, x30, branch_target
    mul a0, s0, s1
    mul a1, s0, s1
    mv  x28, t0
    jal x0, fail
branch_target:
    check 37, a0, 9
    check 38, a1, 10

pass:
    li  x29, 0
    li  x31, 1
pass_loop:
    jal x0, pass_loop

fail:
    li  x31, -1
fail_loop:
    jal x0, fail_loop
