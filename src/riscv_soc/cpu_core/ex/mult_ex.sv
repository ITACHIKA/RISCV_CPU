`timescale 1ns / 1ps
import riscv_pkg::*;
module mult_ex #(
    parameter bit USE_DSP = 1'b1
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

logic [31:0] a_save;
logic [31:0] b_save;
mult_op_t mult_op_save;

typedef enum logic [1:0] {
    MULT_IDLE,
    MULT_BUSY,
    MULT_WB
} mult_stall_state_t;

mult_stall_state_t state;

assign mult_stall = ((state==MULT_IDLE && is_mult)||(state == MULT_BUSY))&&!rdrpc; // stall when mult is in progress, but not when redirect pc request from MEM stage

always@(posedge clk) begin
    if(!reset_n) begin
        state <= MULT_IDLE;
        a_save <= 32'd0;
        b_save <= 32'd0;
        mult_op_save <= MULT_INVALID;
    end else begin
        case(state)
            MULT_IDLE: begin
                if (is_mult && !rdrpc) begin
                    a_save <= a;
                    b_save <= b;
                    mult_op_save <= mult_op;
                    state <= MULT_BUSY;
                end
            end
            MULT_BUSY: begin
                state <= MULT_WB;
                mult_result_save <= mult_result_temp;
                if(rdrpc) begin
                    state <= MULT_IDLE; // flush the mult pipeline if redirect pc request from MEM stage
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
        result = 32'd0;
        if(USE_DSP == 1'b1) begin: use_dsp
            if(state == MULT_BUSY) begin
                mult_result_temp = a_save * b_save;
            end
        end
        unique case(mult_op_save)
            MULT_MUL: result = mult_result_save[31:0];
            MULT_MULH: result = mult_result_save[63:32] - (a_save[31]? b_save : 32'd0) - (b_save[31]? a_save : 32'd0);
            MULT_MULHSU: result = mult_result_save[63:32] - (a_save[31]? b_save : 32'd0); // a_sign = a_unsign - 2^32 if a is negative
            MULT_MULHU: result = mult_result_save[63:32];
            MULT_INVALID: result = 32'd0;
        endcase
    end
endgenerate
endmodule
