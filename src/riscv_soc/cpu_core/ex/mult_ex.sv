`timescale 1ns / 1ps
import riscv_pkg::*;
module mult_ex (
    // Inputs
    input logic [31:0] a,
    input logic [31:0] b,
    input mult_op_t mult_op,
    input logic less_signed,
    input logic less_unsigned,

    // Outputs
    output logic [31:0] result
);

always_comb begin
    result = 32'd0;
    unique case(alu_op)
        default: result = 32'd0;
    endcase
end

endmodule
