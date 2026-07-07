# RTL coding rules

- Language: SystemVerilog
- Synthesizable RTL only
- Sequential logic must use always_ff
- Combinational logic must use always_comb
- Use nonblocking assignments for sequential logic
- Use blocking assignments for combinational logic
- Active-low reset name: rst_n
- Avoid inferred latches
- Add a simple self-checking testbench
- Keep code readable