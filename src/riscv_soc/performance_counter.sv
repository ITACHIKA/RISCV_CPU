`timescale 1ns / 1ps
import riscv_pkg::*;

module performance_counter (
    // Inputs
    input logic clk,
    input logic reset_n,
    
    input logic [31:0] perf_addr,
    input logic perf_wren,
    input logic perf_rden,
    input logic [31:0] perf_wdata,
    input logic [3:0] perf_wstrb,

    input cpu_perf_t cpu_perf_events,

    // Outputs
    output logic [31:0] perf_rdata
);

/*
Performance Counter Module MMIO mapping:
0x000: Performance Counter Control Register (R)
0x004: Performance Counter Control Register SET (W)
0x008: Performance Counter Control Register CLR (W)
0x00C: Cycle Counter Low (R)
0x010: Cycle Counter High (R)
0x014: Retired Instruction Counter (R)
0x018: Branch Counter (R)
0x01C: Branch Miss Counter (R)
0x020: CPU Stall Counter (R)
*/

logic [31:0] perf_ctrl_reg;
/*
Performance Control Register Bit Definitions:
Bit 0: Performance Counter Enable
*/

logic [63:0] cycle_counter;
logic [31:0] retired_instr_counter;
logic [31:0] branch_miss_counter;
logic [31:0] branch_counter;
logic [31:0] cpu_stall_counter;

logic [31:0] perf_write_mask;
always_comb begin
    perf_write_mask = {
        {8{perf_wstrb[3]}},
        {8{perf_wstrb[2]}},
        {8{perf_wstrb[1]}},
        {8{perf_wstrb[0]}}
    };
end


always_ff @(posedge clk) begin
    if(!reset_n) begin
        perf_ctrl_reg <= 32'd0;
    end
    // Handle writes to the performance control register
    if (perf_wren) begin
        case (perf_addr[11:0])
            12'h000: perf_ctrl_reg <= perf_wdata; // Write to Control Register
            12'h004: perf_ctrl_reg <= perf_ctrl_reg | (perf_wdata & perf_write_mask); // Set bits in Control Register
            12'h008: perf_ctrl_reg <= perf_ctrl_reg & ~(perf_wdata & perf_write_mask); // Clear bits in Control Register
            default: ; // Do nothing for other addresses
        endcase
    end
    else if(perf_rden) begin
        if(perf_addr[11:0] == 12'h000) begin
            perf_rdata <= perf_ctrl_reg; // Read Control Register
        end
        else if(perf_addr[11:0] == 12'h00C) begin
            perf_rdata <= cycle_counter[31:0]; // Read Cycle Counter Low
        end
        else if(perf_addr[11:0] == 12'h010) begin
            perf_rdata <= cycle_counter[63:32]; // Read Cycle Counter High
        end
        else if(perf_addr[11:0] == 12'h014) begin
            perf_rdata <= retired_instr_counter; // Read Retired Instruction Counter
        end
        else if(perf_addr[11:0] == 12'h018) begin
            perf_rdata <= branch_counter; // Read Branch Counter
        end
        else if(perf_addr[11:0] == 12'h01C) begin
            perf_rdata <= branch_miss_counter; // Read Branch Miss Counter
        end
        else if(perf_addr[11:0] == 12'h020) begin
            perf_rdata <= cpu_stall_counter; // Read CPU Stall Counter
        end
    end
end

always_ff @(posedge clk) begin
    if(!reset_n) begin
        cycle_counter <= 64'd0;
        retired_instr_counter <= 32'd0;
        branch_miss_counter <= 32'd0;
        branch_counter <= 32'd0;
        cpu_stall_counter <= 32'd0;
    end 
    else begin
        // Update performance counters based on control register settings
        if (perf_ctrl_reg[0]) begin // Cycle Counter Enable
            cycle_counter <= cycle_counter + 1;
            if(cpu_perf_events.retired_instr) begin
                retired_instr_counter <= retired_instr_counter + 1;
            end
            if(cpu_perf_events.branch_taken) begin
                branch_counter <= branch_counter + 1;
            end
            if(cpu_perf_events.branch_miss) begin
                branch_miss_counter <= branch_miss_counter + 1;
            end
            if(cpu_perf_events.cpu_stall) begin
                cpu_stall_counter <= cpu_stall_counter + 1;
            end
        end
    end
end

endmodule
