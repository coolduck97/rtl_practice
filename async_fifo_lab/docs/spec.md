# Async FIFO Specification

## Goal

Create a simple asynchronous FIFO in SystemVerilog.

## Requirements

- Data width: 8-bit
- FIFO depth: 16
- Separate write clock and read clock
- Active-low reset
- Write interface:
  - wr_clk
  - wr_rst_n
  - wr_en
  - wr_data
  - full
- Read interface:
  - rd_clk
  - rd_rst_n
  - rd_en
  - rd_data
  - empty

## Design Rules

- Use SystemVerilog
- Use Gray code pointer synchronization
- Use 2-flop synchronizers for clock domain crossing
- Do not use vendor-specific primitives
- Make the RTL easy to simulate with Icarus Verilog