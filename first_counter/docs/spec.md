16-bit up counter

Requirements:
- Inputs: clk, rst_n, en
- Output: count[15:0]
- When en is 1, count increments on each rising edge of clk
- When rst_n is 0, count resets to 0
- Synthesizable SystemVerilog only
