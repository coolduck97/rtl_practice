import subprocess
from pathlib import Path

rtl = Path("rtl/counter.sv")
tb = Path("tb/tb_counter.sv")

if not rtl.exists():
    raise FileNotFoundError(rtl)

if not tb.exists():
    raise FileNotFoundError(tb)

subprocess.run(
    ["iverilog", "-g2012", "-o", "simv", str(rtl), str(tb)],
    check=True
)

subprocess.run(["vvp", "simv"], check=True)

print("PASS: compile and simulation completed")