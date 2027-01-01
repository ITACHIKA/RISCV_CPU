// Technically a part of ALU, but put in a separate module
`timescale 1ns / 1ps
import riscv_pkg::*;
module mult_ex #(
    parameter bit USE_DSP = 1'b1,
    parameter int DIV_DESIGN = 0
)(
    // Inputs
    input logic clk,
    input logic reset_n,
    input logic [31:0] a,
    input logic [31:0] b,
    input mult_op_t mult_op,
    input logic is_mult,
    input logic rdrpc, // redirect pc request from MEM stage, to flush the mult pipeline if needed

    // Outputs
    output logic [31:0] result,
    output logic mult_stall
);

logic [63:0] mult_result_temp;
logic [63:0] mult_result_save;
logic [31:0] mult_result;
logic [31:0] div_result;

logic [31:0] mul_a_save;
logic [31:0] mul_b_save;
mult_op_t mult_op_save;
mult_op_t div_op_save;

logic is_mul; // different from is_mult!
logic is_div;

assign is_mul = mult_op[2] && !mult_op[3];
assign is_div = mult_op[2] && mult_op[3];

typedef enum logic [1:0] {
    MULT_IDLE,
    MULT_BUSY,
    MULT_WB
} mult_stall_state_t;

mult_stall_state_t state;

logic div_stall;
logic mult_stall_internal;

assign mult_stall = mult_stall_internal || div_stall;
assign mult_stall_internal = ((state==MULT_IDLE && is_mult && is_mul)||(state == MULT_BUSY))&&!rdrpc; // stall when mult is in progress, but not when redirect pc request from MEM stage (flused)

always@(posedge clk) begin
    if(!reset_n) begin
        state <= MULT_IDLE;
        mul_a_save <= 32'd0;
        mul_b_save <= 32'd0;
        mult_op_save <= MULT_INVALID;
    end else begin
        case(state)
            MULT_IDLE: begin
                if (is_mult && !rdrpc && is_mul) begin
                    mul_a_save <= a;
                    mul_b_save <= b;
                    mult_op_save <= mult_op;
                    state <= MULT_BUSY;
                end
            end
            MULT_BUSY: begin
                state <= MULT_WB;
                mult_result_save <= mult_result_temp;
                if(rdrpc) begin
                    state <= MULT_IDLE; // halt mult execution if redirect pc request from MEM stage
                end
            end
            MULT_WB: begin
                state <= MULT_IDLE;
            end
        endcase
    end
end

generate
    always_comb begin
        mult_result_temp = 64'd0;
        mult_result = 32'd0;
        if(USE_DSP == 1'b1) begin: use_dsp
            if(state == MULT_BUSY) begin
                mult_result_temp = mul_a_save * mul_b_save;
            end
        end
        case(mult_op_save)
            MULT_MUL: mult_result = mult_result_save[31:0];
            MULT_MULH: mult_result = mult_result_save[63:32] - (mul_a_save[31]? mul_b_save : 32'd0) - (mul_b_save[31]? mul_a_save : 32'd0);
            MULT_MULHSU: mult_result = mult_result_save[63:32] - (mul_a_save[31]? mul_b_save : 32'd0); // a_sign = a_unsign - 2^32 if a is negative
            MULT_MULHU: mult_result = mult_result_save[63:32];
            MULT_INVALID: mult_result = 32'd0;
            default: mult_result = 32'd0;
        endcase
    end
endgenerate

logic [31:0] div_remainder;
logic [31:0] div_quotient; // also dividend
logic [31:0] div_divisor;
logic [5:0] div_counter;
logic div_sign_correction;
logic div_remainder_sign;
logic div_signed;

assign div_signed   = !mult_op[0];

typedef enum logic [2:0] {
    DIV_IDLE,
    DIV_BUSY,
    DIV_WB
} div_stall_state_t;

div_stall_state_t div_state;

generate
    if(DIV_DESIGN==0) begin: radix2_div
        assign div_stall = ((div_state==DIV_IDLE && is_mult && is_div && b!=32'd0)||(div_state == DIV_BUSY))&&!rdrpc; // stall when div is in progress, but not when redirect pc request from MEM stage (flused)
        always@(posedge clk) begin: div
        logic [31:0] div_remainder_test;
            if(!reset_n) begin
                div_remainder <= 32'd0;
                div_quotient <= 32'd0;
                div_counter <= 6'd0;
                div_sign_correction <= 1'b0;
                div_divisor <= 32'd0;
                div_remainder_sign <= 1'b0;
                div_state <= DIV_IDLE;
            end else begin
                unique case(div_state)
                    DIV_IDLE: begin
                        if(is_mult && !rdrpc && is_div) begin
                            if(b!=32'd0) begin
                                div_remainder <= 32'd0;
                                div_quotient <= a[31]&&div_signed ? -a:a;
                                div_divisor <= b[31]&&div_signed ? -b:b;
                                div_sign_correction <= a[31] ^ b[31];
                                div_remainder_sign <= a[31];
                                div_counter <= 6'd0;
                                div_state <= DIV_BUSY;
                                div_op_save <= mult_op;
                                div_remainder_test = 32'd0;
                            end
                        end
                    end
                    DIV_BUSY: begin
                        if(div_counter == 6'd31) begin
                            div_state <= DIV_WB;
                        end
                        if(rdrpc) begin
                            div_state <= DIV_IDLE; // halt div execution if redirect pc request from MEM stage
                        end
                        div_remainder_test = {div_remainder[30:0], div_quotient[31]}; // shift left
                        if(div_remainder_test >= div_divisor) begin
                            div_remainder <= div_remainder_test - div_divisor;
                            div_quotient <= {div_quotient[30:0], 1'b1}; // set LSB to 1
                        end else begin
                            div_quotient <= {div_quotient[30:0], 1'b0}; // set LSB to 0
                            div_remainder <= div_remainder_test;
                        end
                        div_counter <= div_counter + 1;
                    end
                    DIV_WB: begin
                        div_state <= DIV_IDLE;
                    end
                endcase
            end
        end
    end
endgenerate

always_comb begin
    if(div_state==DIV_IDLE && is_mult && is_div && !rdrpc && (b == 32'd0)) begin
        case(mult_op[1])
            1'b1: begin // REM or REMU
                div_result = a;
            end
            1'b0: begin // DIV or DIVU
                div_result = 32'hFFFFFFFF;
            end
        endcase
    end else begin
        case(div_op_save)
            MULT_DIV: div_result = div_sign_correction? -div_quotient : div_quotient;
            MULT_DIVU: div_result = div_quotient;
            MULT_REM: div_result = div_remainder_sign? -div_remainder : div_remainder;
            MULT_REMU: div_result = div_remainder;
            default: div_result = 32'd0;
        endcase
    end
end

always_comb begin
    if(is_mul) begin
        result = mult_result;
    end
    else if(is_div) begin
        result = div_result;
    end
    else begin
        result = 0;
    end
end

endmodule
