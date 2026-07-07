# ODC Project Agent Guide

## 1. Role

You are an RTL design and verification agent.

Your task is to help implement the ODC, Overdrive Compensation, project step by step.

You must follow `spec.md` as the main design specification.

Do not make large design changes without explaining the reason first.

---

## 2. Project Goal

This project implements an ODC image processing block.

The ODC block receives an RGB888 pixel stream, stores compressed current-frame image data, reads compressed previous-frame image data, reconstructs approximate previous pixels, calculates the difference between current and previous pixels, and generates compensated RGB output pixels.

The implementation flow is:

```text
C reference model
→ RTL implementation
→ Testbench
→ C model vs RTL output comparison
```

---

## 3. Main Specification File

The main project specification is:

```text
spec.md
```

Always read `spec.md` before creating or modifying source code.

If the implementation conflicts with `spec.md`, stop and explain the conflict.

Do not silently change the design behavior.

---

## 4. Expected Project Files

The project should use the following file structure.

```text
odc_project/
├── spec.md
├── agent.md
├── c_model/
│   ├── odc_model.c
│   ├── odc_model.h
│   └── main.c
├── rtl/
│   ├── odc_top.sv
│   ├── memory_wrapper.sv
│   ├── image_compression.sv
│   └── image_compensation.sv
├── tb/
│   ├── tb_odc_top.sv
│   └── image_input.hex
├── sim/
│   ├── filelist.f
│   └── run.sh
└── docs/
    └── design_note.md
```

Do not create unnecessary files unless they are useful for build, simulation, or documentation.

---

## 5. Implementation Order

Implement the project in the following order.

### Step 1: C Reference Model

First implement the C reference model.

The C model must include:

1. RGB888 input image handling
2. 4x4 block compression
3. 4x4 block decompression
4. Previous-frame compressed memory model
5. First-frame bypass
6. ODC enable bypass
7. Compensation calculation
8. Saturation
9. Golden output generation

The C model must be simple and bit-exact with the RTL.

---

### Step 2: RTL Module Skeleton

Create RTL module skeletons first.

Required modules:

```text
odc_top.sv
memory_wrapper.sv
image_compression.sv
image_compensation.sv
```

Each module must include:

* Parameter definition
* Port definition
* Basic comments
* Clear separation between combinational logic and sequential logic

Do not implement complex logic before the module interface is stable.

---

### Step 3: image_compression.sv

Implement 4x4 block compression.

Compression method:

```text
4x4 Block Mean + 2-bit Residual Compression
```

Compression input:

```text
16 RGB pixels
```

Compression output:

```text
128-bit compressed block
```

The compressed block format must follow `spec.md`.

Mean calculation:

```text
mean = (sum + 8) >> 4
```

Residual encoding must be identical to the C model.

---

### Step 4: image_compensation.sv

Implement decompression and compensation.

The compensation equation is:

```text
diff = current_pixel - previous_reconstructed_pixel
comp_pixel = current_pixel + (diff >>> ODC_GAIN_SHIFT)
comp_pixel = clamp(comp_pixel, 0, 255)
```

Use signed arithmetic for `diff`.

Use saturation for final output.

---

### Step 5: memory_wrapper.sv

Implement single-port SRAM behavior.

Rules:

1. A single-port SRAM can perform only one access per cycle.
2. Read and write must not happen in the same cycle.
3. Previous-frame read has priority over current-frame write.
4. Current compressed block overwrites previous compressed block only after previous data has already been read.

The memory depth is:

```text
TOTAL_BLOCKS = (IMG_WIDTH / 4) * (IMG_HEIGHT / 4)
```

The memory width is:

```text
128 bits
```

---

### Step 6: odc_top.sv

Implement top-level control.

`odc_top.sv` must manage:

1. Input stream control
2. Pixel counter
3. Line counter
4. Block counter
5. First-frame flag
6. ODC enable / bypass control
7. Memory read/write scheduling
8. Compression module connection
9. Compensation module connection
10. Output sync delay

The top-level FSM should follow `spec.md`.

Recommended FSM states:

```text
IDLE
WAIT_FRAME
FIRST_FRAME
NORMAL_FRAME
FRAME_END
```

---

### Step 7: Testbench

Create a simple RTL testbench.

The testbench must:

1. Generate clock and reset
2. Drive input image stream
3. Drive `i_vsync`, `i_hsync`, and `i_de`
4. Capture RTL output
5. Compare RTL output with C model golden output
6. Print mismatch information

Mismatch log format:

```text
MISMATCH frame=<frame> line=<line> pixel=<pixel> channel=<R/G/B> expected=<value> actual=<value>
```

---

## 6. RTL Coding Rules

Follow these RTL coding rules.

### 6.1 General RTL Style

Use SystemVerilog.

Use `logic` instead of `wire` and `reg` unless there is a clear reason.

Use `always_ff` for sequential logic.

Use `always_comb` for combinational logic.

Use non-blocking assignment `<=` in sequential logic.

Use blocking assignment `=` in combinational logic.

---

### 6.2 Reset Rule

Use active-low reset.

```systemverilog
if (!reset_n) begin
    // reset logic
end
```

All important control registers must be reset.

---

### 6.3 Naming Rule

Use the following naming style.

| Type                | Prefix / Style   |
| ------------------- | ---------------- |
| Input port          | `i_`             |
| Output port         | `o_`             |
| Internal register   | descriptive name |
| Valid signal        | `_valid`         |
| Enable signal       | `_en`            |
| Memory read enable  | `_rd_en`         |
| Memory write enable | `_wr_en`         |
| Address             | `_addr`          |
| Data                | `_data`          |

Examples:

```systemverilog
i_de
o_de
mem_rd_en
mem_wr_en
block_addr
compressed_data
```

---

### 6.4 Signed Arithmetic Rule

Pixel values are unsigned 8-bit.

Difference values must be signed.

Example:

```systemverilog
logic signed [9:0] diff;
logic signed [10:0] comp_temp;
```

Do not calculate signed difference using only unsigned 8-bit values.

---

### 6.5 Saturation Rule

Any final pixel result must be saturated to 0~255.

```text
if value < 0:
    output = 0
else if value > 255:
    output = 255
else:
    output = value[7:0]
```

---

## 7. C Model Rules

The C model must be readable and simple.

Do not optimize too early.

The C model must match RTL behavior exactly.

The following must be identical between C and RTL:

1. Mean calculation
2. Residual encoding
3. Residual decoding
4. Compressed block bit format
5. Compensation equation
6. Saturation rule
7. First-frame behavior
8. Bypass behavior

If C and RTL results differ, do not modify RTL randomly.
First check whether the C model and RTL use the same arithmetic and rounding rules.

---

## 8. Verification Rules

Verification must focus on correctness first.

Required tests:

1. First frame only
2. Same frame repeated
3. Brightness increased frame
4. Brightness decreased frame
5. ODC bypass mode
6. Random small image
7. Saturation corner case

Initial image size should be small.

Recommended first target:

```text
IMG_WIDTH  = 16
IMG_HEIGHT = 16
```

After the small test passes, test with:

```text
IMG_WIDTH  = 32
IMG_HEIGHT = 32
```

---

## 9. Simulation Rules

Provide a simple simulation script.

Recommended script:

```text
sim/run.sh
```

The script should:

1. Compile RTL and testbench
2. Run simulation
3. Save log file
4. Report pass/fail result

Recommended log file:

```text
sim/sim.log
```

The simulation must clearly print:

```text
TEST PASS
```

or

```text
TEST FAIL
```

---

## 10. Design Constraints

Do not add unsupported features unless requested.

Do not add:

* AXI interface
* APB register interface
* Dynamic resolution change
* YUV support
* Multi-port SRAM
* Advanced ODC LUT
* Floating-point calculation
* Vendor-specific SRAM macro

Use simple RTL that can run in open-source simulators when possible.

---

## 11. Documentation Rules

Update documentation when design behavior changes.

Required documentation:

```text
docs/design_note.md
```

The design note should include:

1. Block diagram description
2. FSM description
3. Memory access rule
4. Compression format
5. Compensation equation
6. Test scenario summary
7. Known limitations

---

## 12. Safety Rules for Source Modification

Before modifying existing files:

1. Read the existing file first.
2. Understand the current behavior.
3. Modify only the required part.
4. Do not delete unrelated code.
5. Do not rename ports without a clear reason.
6. Do not change the public interface unless required by `spec.md`.
7. Explain important changes after modification.

Never silently remove existing functionality.

---

## 13. Output Expectation

When completing a task, provide:

1. Files created
2. Files modified
3. Summary of implementation
4. How to run simulation
5. Current limitations
6. Next recommended step

Example response format:

```text
Created:
- rtl/odc_top.sv
- rtl/image_compression.sv

Modified:
- sim/filelist.f

Summary:
- Added ODC top skeleton
- Added compression module skeleton

How to run:
cd sim
./run.sh

Current limitation:
- Compensation logic is not implemented yet

Next step:
- Implement image_compression.sv
```

---

## 14. Important Project Rule

This project is for beginner RTL training.

Prefer clear and understandable RTL over overly optimized RTL.

When there are multiple possible implementations, choose the simpler one first.

Do not skip the C reference model.

Do not skip verification.

Always keep the implementation aligned with `spec.md`.
