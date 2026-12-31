# Project Agent Memory

This file contains durable guidance for agents working in this repository. Read it before editing RTL, software, build files, tests, or documentation. Treat the current source code as authoritative when it disagrees with this summary.

## Communication and Scope

- The user normally discusses the project in Chinese, but repository documentation, identifiers, and code comments should be written in English.
- Prefer direct inspection of the current files over assumptions based on earlier revisions; this CPU has changed substantially during development.
- Preserve unrelated user changes. The working tree may intentionally be dirty.
- Do not rename existing module instances unless explicitly requested.
- When asked only for analysis, do not implement a fix. When asked to modify code, verify syntax and design logic in proportion to the change.
- Simulation is available through Icarus Verilog in WSL when needed, but do not run it when the user explicitly asks for source-only delivery or says they will simulate themselves.

## Project Summary

This is a 32-bit, single-issue, in-order RV32I FPGA SoC. The CPU began as a single-cycle design and is now a five-stage pipeline:

```text
IF -> IF/ID -> ID -> ID/EX -> EX -> EX/MEM -> MEM -> MEM/WB -> WB
```

The primary target is a Digilent Cmod A7 running the CPU at 100 MHz. An alternate Z7 Lite wrapper is also present. The design has run GPIO, UART, bootloader, and validated CoreMark workloads on hardware.

The CPU core exposes instruction and data interfaces only. Memories, address decoding, GPIO, UART, timer, system control, and the read-data response mux belong at SoC level.

## Source Layout

- `riscv_soc/cpu_core/cpu_core.sv`: five-stage CPU integration.
- `riscv_soc/cpu_core/pipeline_registers.sv`: centralized ownership of all four pipeline boundaries.
- `riscv_soc/cpu_core/hazard.sv`: forwarding selection and load-use detection.
- `riscv_soc/cpu_core/if/`: PC, instruction fetch, BTB, and BHT.
- `riscv_soc/cpu_core/id/`: decoder, control, register file, and immediate generator.
- `riscv_soc/cpu_core/ex/`: forwarding muxes, ALU, comparator, branch logic, and control-flow resolution.
- `riscv_soc/cpu_core/mem/`: data request generation, store alignment, and misalignment detection.
- `riscv_soc/cpu_core/wb/`: load alignment/extension and write-back selection.
- `riscv_soc/riscv_soc.sv`: CPU, memories, peripherals, address resolver, and reset-vector integration.
- `riscv_soc/riscv_pkg.sv`: architectural enums, pipeline-register structs, predictor types, and global parameters.
- `asm/`: assembly tests.
- `c/`: freestanding C programs, startup code, bootloader, and drivers.
- `util/downloader.cpp`: Windows UART downloader.
- `readme.md`: current architectural and software documentation.

## RTL Conventions

- Put module inputs before outputs and label the two port groups with `// Inputs` and `// Outputs`.
- In top-level integration code, visually separate input and output port connections with a blank line and comments.
- Use stage suffixes such as `_if`, `_id`, `_ex`, `_mem`, and `_wb` for cross-stage and integration-level signals when the producer stage matters.
- Leaf-module internal signals and leaf-module interface names do not need redundant stage suffixes.
- Use `_d` for a pipeline boundary's combinational next payload and `_q` for its registered payload.
- A pipeline register must have exactly one owner. Do not continuously drive fields that are also assigned in `always_ff`.
- Prefer `always_comb` for combinational next-state construction and `always_ff` for sequential state.
- Keep pipeline boundary registers in `pipeline_registers.sv`, not inside unrelated leaf modules.
- Use named port connections for module instances.
- Files and stage-local modules generally carry the stage suffix in the filename/module role, for example `alu_ex.sv`, `decoder_id.sv`, and `lsu_wb.sv`.

## Pipeline Valid, Stall, and Flush Rules

- Every pipeline boundary contains a `valid` bit. When `valid == 0`, the entry is a bubble and its remaining payload must not cause architectural side effects.
- Reset clears IF/ID, ID/EX, EX/MEM, and MEM/WB.
- A load-use stall holds the PC and IF/ID, then injects a bubble into ID/EX.
- Loads use a two-cycle dependency stall: the consumer remains in ID while the load is in EX and while it is in MEM.
- A redirect is resolved in EX, stored in EX/MEM, and applied in MEM to reduce the critical path.
- A MEM redirect invalidates younger IF/ID, ID/EX, and EX/MEM entries. MEM/WB must still advance so older work can retire.
- Redirect handling has priority over load-use stall handling.
- Side-effect enables must always be gated by the relevant pipeline `valid` state.

## Forwarding Model

- Dependency comparisons are performed using ID-stage source registers. The resulting forwarding selections are stored in ID/EX and applied by EX-stage muxes.
- MEM-to-EX forwards `ex_mem_reg_q.forward_data`, preselected in EX as either the ALU result or `PC + 4`.
- WB-to-EX uses the dedicated WB forwarding mux and forwards only delayed ALU or `PC + 4` results.
- Load data is deliberately excluded from EX forwarding because the two-cycle load-use stall allows the value to reach the register file first.
- WB-to-ID uses the final architectural `wb_data`, including load results, for same-cycle register-file bypass.
- Newer MEM-path data has priority over older WB-path data. Never forward a write to `x0`.

## Instruction Fetch and Branch Prediction

- IMEM Port A is a synchronous one-cycle fetch interface with request/response ready-valid control.
- Accepted request PC and prediction metadata are registered so they remain aligned with the returned instruction.
- On redirect, IF sends the corrected PC to IMEM in the same cycle as `imem_flush_if` instead of waiting an extra cycle.
- The predictor currently contains an 8-entry direct-mapped BTB and a 32-entry two-bit BHT.
- BTB index: `PC[4:2]`; BTB tag: `PC[14:5]`; BHT index: `PC[6:2]`.
- BTB entries store valid, tag, target, and whether the entry represents a conditional branch or JAL.
- JAL is predicted taken on a valid BTB hit. Conditional branches consult the BHT. JALR is not predicted.
- Predictor training is produced by the EX control-flow resolver, carried through EX/MEM, and applied back in IF from MEM-stage feedback.
- The current fast branch recovery compares predicted direction with actual direction instead of performing a full predicted-target comparison. Be careful when changing IMEM range, BTB tags, or target assumptions.

## Memory System

- IMEM is 32 KiB: 8192 words indexed by address bits `[14:2]`.
- IMEM Port A serves instruction fetch. Port B supports CPU data reads and bootloader writes.
- The first 4 KiB of IMEM contains the bootloader; the application begins at `0x0000_1000`.
- DMEM is 32 KiB at `0x8000_0000` with synchronous reads and four byte write strobes.
- The CPU data interface is currently fixed-latency: MEM issues the request and WB consumes the one-cycle read response.
- `data_req_write_mem == 0` denotes a read when `data_req_valid_mem == 1`; there is no separate CPU-side read-enable output.
- Loads and stores support byte, halfword, and word semantics. Store alignment and `wstrb` are generated in MEM; load lane selection and sign/zero extension occur in WB.
- Physical memory bounds are not trapped. Larger decoded regions can alias through the implemented `[14:2]` array index.

## Memory Map

```text
0x0000_0000-0x0000_0FFF  IMEM bootloader, data-side read-only
0x0000_1000-0x0000_7FFF  IMEM application, data-side read/write
0x1000_0000-0x1000_0FFF  GPIO
0x1000_1000-0x1000_1FFF  UART
0x1000_2000-0x1000_2FFF  Timer
0x1000_F000-0x1000_FFFF  System control
0x8000_0000-0x8000_7FFF  DMEM
```

## Boot and Software Model

- FPGA configuration initializes IMEM with `bootloader.mem` and starts in download mode at `0x0000_0000`.
- The first-stage software bootloader downloads a raw binary over UART into IMEM starting at `0x0000_1000` and verifies IEEE CRC-32.
- After a successful transfer, software selects normal boot mode, waits for UART TX idle, soft-resets UART state, and jumps to the application.
- The persistent boot-mode register is intentionally not cleared by external CPU reset. Normal-mode reset starts at `0x0000_1000`; FPGA reconfiguration returns to download mode.
- Application startup initializes `sp`, copies `.data` from IMEM to DMEM, clears `.bss`, clears `a0/a1`, and calls `main`.
- C is freestanding RV32I/ILP32 with no hosted libc. Avoid assuming standard-library functions exist unless the project provides them.

## Build Commands

```sh
make bootloader
make asm PRGM=branch_test
make c PRGM=gpio
make c PRGM=my_app SRCS='c/my_app.c c/helper.c'
make clean
```

The toolchain prefix is `riscv64-unknown-elf-`, but compilation targets `-march=rv32i -mabi=ilp32`. Application builds use `linker.ld`; bootloader builds use `linker_bootloader.ld`.

Important generated files are `.elf`, raw `.bin`, Verilog `.mem`, and `.dump`. The UART downloader consumes the raw `.bin`, not the `.mem` file.

## Testing and Verification

- `cpu_tb.sv` uses a 100 MHz clock and is mainly intended for waveform inspection.
- Many self-checking assembly tests use `x31 = 1` for pass and `x31 = 0xFFFF_FFFF` for failure.
- `forward_test2.s` covers forwarding priority, bypass, load-use stalls, branch dependencies, and JAL/JALR interactions.
- `branch_test.s` and `branch_perf_test.s` cover prediction, redirect, and flush behavior.
- `dmem_test.s` covers synchronous data memory, access sizes, signs, byte strobes, and address resolution.
- `imem_load_test.s` covers data-side reads from IMEM.
- After moving or renaming RTL files, update Vivado's explicit source paths and reset synthesis/implementation runs.
- Program contents can change FPGA timing results because constant propagation and unreachable-logic removal depend on BRAM initialization. Compare timing only from builds that preserve the intended program and logic.
- For timing work, inspect both the reported endpoints and the full combinational cone. Recheck after adding predictor, forwarding, MMIO, or debug logic.

## Current Architectural Limitations

- No CSR/trap subsystem, privilege modes, interrupts, or architectural exception handler.
- Illegal and misaligned indications are not converted into traps.
- The data/MMIO interface has no variable-latency ready/valid response protocol.
- JALR has no predictor entry or return-address stack.
- Performance counters still live inside the CPU and are not MMIO-visible.
- GPIO input is synchronized but not debounced.
- UART is polling-only and has no software-visible framing or overrun error reporting.
- Timer high/low reads are not an atomic snapshot.
- The simulation environment is not yet a complete instruction-level self-checking testbench.

## Documentation

- Keep `readme.md` synchronized with architectural changes, memory sizes, memory map, boot flow, and build commands.
- The detailed datapath source is `docs/cpu_core_datapath_detailed.svg`; its rendered PNG is used by the README.
- If RTL behavior changes, update both the diagram and the explanatory text rather than only changing labels.
