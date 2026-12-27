# 5-Stage Pipelined RISC-V Processor (Verilog)

A subset of RV32I with IF, ID, EX, MEM and WB stages.

## Instructions
`add sub slt xor or and addi slti xori ori andi lw sw beq bne jal lui`

## Hazard handling
- Forwarding from EX/MEM and MEM/WB, plus a register-file write-back bypass
- One-cycle stall for load-use dependencies
- Branches and jumps resolved in EX; two younger instructions are flushed when taken

## Files
| File | Description |
|---|---|
| `riscv_core.v` | Processor core; instruction and data memories are external |
| `tb_riscv.sv` | Directed test program with register and memory checks |

## Run (ModelSim)
    vlib work
    vlog -sv riscv_core.v tb_riscv.sv
    vsim -voptargs=+acc work.tb_riscv
    run -all

## Result
The directed test passed, exercising forwarding, a load-use stall, a taken branch and a jump.
It does not test every listed instruction and is not a RISC-V compliance test.

*Built with AI assistance.*
