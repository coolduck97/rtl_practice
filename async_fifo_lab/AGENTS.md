# Project Rules

This project is an RTL training project for an asynchronous FIFO.

## Coding Style

- Use SystemVerilog.
- Keep RTL beginner-friendly and well-commented.
- Use synthesizable RTL only.
- Avoid vendor-specific library cells.
- Prefer simple module structure.

## Verification

- Provide a simple testbench.
- The testbench should generate independent write and read clocks.
- The testbench should check basic FIFO operation:
  - reset behavior
  - write data
  - read data
  - full condition
  - empty condition

## Simulation

- Use Icarus Verilog if possible.
- Provide a shell script under scripts/run_sim.sh.