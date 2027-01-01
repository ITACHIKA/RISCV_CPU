# Run with make asm PRGM=div from the src directory.
    .attribute arch, "rv32im"
    .section .text
    .globl _start

# x31: 0 = running, 1 = pass, -1 = fail.
# On failure: x29 = check number, x28 = actual, x30 = expected.
.macro check number, actual, expected
    li  x29, \number
    li  x30, \expected
    mv  x28, \actual
    bne x28, x30, fail
.endm

_start:
    li  x31, 0
    li  s0, 17
    li  s1, 5
    li  s2, -17
    li  s3, -5
    li  s4, 0x80000000          # INT32_MIN or 2^31
    li  s5, -1                  # UINT32_MAX when unsigned
    li  s6, 1
    li  s7, 7

    # Signed quotient truncates toward zero. The remainder follows rs1's sign.
    div t0, s0, s1
    rem t1, s0, s1
    check 1, t0, 3
    check 2, t1, 2
    div t0, s2, s1
    rem t1, s2, s1
    check 3, t0, -3
    check 4, t1, -2
    div t0, s0, s3
    rem t1, s0, s3
    check 5, t0, -3
    check 6, t1, 2
    div t0, s2, s3
    rem t1, s2, s3
    check 7, t0, 3
    check 8, t1, -2
    li  t2, -20
    div t0, t2, s1
    rem t1, t2, s1
    check 9, t0, -4
    check 10, t1, 0

    # Unsigned operands with bit 31 set and dividend smaller than divisor.
    divu t0, s5, s7
    remu t1, s5, s7
    check 11, t0, 613566756
    check 12, t1, 3
    divu t0, s5, s4
    remu t1, s5, s4
    check 13, t0, 1
    check 14, t1, 0x7fffffff
    divu t0, s1, s0
    remu t1, s1, s0
    check 15, t0, 0
    check 16, t1, 5

    # Signed overflow, minimum dividend magnitude, and zero dividend.
    div t0, s4, s5
    rem t1, s4, s5
    check 17, t0, 0x80000000
    check 18, t1, 0
    div t0, s4, s6
    rem t1, s4, s6
    check 19, t0, 0x80000000
    check 20, t1, 0
    divu t0, x0, s1
    rem  t1, x0, s3
    check 21, t0, 0
    check 22, t1, 0

    # Consecutive divide-by-zero operations exercise the EX bypass.
    div  a0, s2, x0
    divu a1, s4, x0
    rem  a2, s2, x0
    remu a3, s4, x0
    check 23, a0, -1
    check 24, a1, -1
    check 25, a2, -17
    check 26, a3, 0x80000000

    # Feed a nonzero divisor from MEM. The old register value is zero.
    # After the producer drains, DIV_WB must use the saved result.
    li  t0, 0
    li  t1, 0
    nop
    nop
    li   t0, 17                 # WB-to-EX dividend
    li   t1, 5                  # MEM-to-EX divisor
    divu t2, t0, t1
    check 27, t2, 3

    # Read the same quotient at each forwarding distance.
    divu t0, s0, s1
    addi a0, t0, 1              # MEM-to-EX
    addi a1, t0, 2              # WB-to-EX
    addi a2, t0, 3              # WB-to-ID
    addi a3, t0, 4              # Register file after writeback
    check 28, a0, 4
    check 29, a1, 5
    check 30, a2, 6
    check 31, a3, 7

    # Forward zero into the bypass, then consume its result immediately.
    li   t0, 9
    nop
    nop
    nop
    sub  t0, s1, s1
    rem  t1, s2, t0
    addi t2, t1, 1
    check 32, t2, -16

    # Back-to-back divide/remainder dependencies and MUL/DIV transitions.
    divu t0, s0, s1
    mul  t1, t0, s7
    divu t2, t1, s1
    remu t0, t2, t0
    check 33, t0, 1
    li  t0, 20
    div t0, t0, s3              # rd == rs1
    check 34, t0, -4
    li   t0, 4
    remu t0, s0, t0             # rd == rs2
    check 35, t0, 1
    div  x0, s0, s1
    remu x0, s4, x0
    addi t0, x0, 1
    check 36, t0, 1

    # Load-use dependency on both source positions, then forward into a store.
    lui s8, 0x80000             # DMEM base
    sw  s0, 0(s8)
    sw  s1, 4(s8)
    lw  t0, 0(s8)
    div t1, t0, s1
    check 37, t1, 3
    lw   t0, 4(s8)
    remu t1, s0, t0
    check 38, t1, 2
    rem  t0, s2, s1
    sw   t0, 8(s8)
    lw   t1, 8(s8)
    check 39, t1, -2

    # Taken branch consumes the quotient immediately. Flush a wrong-path
    # iterative divide and a wrong-path zero-divisor remainder.
    li   a0, 9
    li   a1, 10
    li   x29, 40
    li   x30, 3
    divu t0, s0, s1
    beq  t0, x30, branch_target
    divu a0, s0, s1
    remu a1, s0, x0
    mv   x28, t0
    jal  x0, fail
branch_target:
    check 41, a0, 9
    check 42, a1, 10
    remu  t0, s0, s1
    check 43, t0, 2

    li  x29, 0
    li  x31, 1
pass_loop:
    jal x0, pass_loop

fail:
    li  x31, -1
fail_loop:
    jal x0, fail_loop
