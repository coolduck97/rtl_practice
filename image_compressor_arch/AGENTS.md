# AGENTS.md

## Project Context

This repository is for a beginner-friendly RTL training project named
`simple_image_compressor`.

The design target is a simple grayscale image compressor:

- Input image: grayscale
- Pixel width: 8 bits
- Input format: raster-scan pixel stream
- Example image sizes: 16x16 or 32x32
- Compression method: simple 2x2 block average
- Compression behavior: four 8-bit pixels become one 8-bit average value
- Pixel-data compression ratio: 4:1

The project has progressed beyond research and architecture. The current next
stage is RTL generation based on the architecture and microarchitecture
documents.

## Source of Truth

When generating RTL, follow the documents in this order:

1. `docs/architecture/μArchitecture.md`
2. `docs/architecture/architecture.md`
3. `docs/research_summary.md`
4. `specs/project_goal.md`
5. `prompts/*.md`

`docs/architecture/μArchitecture.md` is the primary implementation guide. If
there is a conflict between `project_goal.md` and the architecture documents,
prefer the architecture documents because they reflect the later project stage.

## RTL Scope

Generate RTL only for the compressor described in the architecture documents.

The first RTL version should support:

- 8-bit grayscale input pixels
- Fixed parameterized image width and height
- Even image width
- Even image height
- Raster-scan input order
- 2x2 block formation
- One 8-bit average output per 2x2 block
- Valid/ready input and output handshakes
- Active-low reset

The first RTL version should not support:

- Color images
- Odd image width
- Odd image height
- Runtime-programmable image size
- Decompression
- Rounding up
- Variable block sizes
- Synchronous RAM line-buffer timing
- Advanced compression methods

## Required RTL Behavior

### Block Formation

Pixels arrive in raster-scan order.

A 2x2 block is:

```text
p00, p01
p10, p11
```

For block coordinate `(block_x, block_y)`:

```text
p00 = pixel(2 * block_y,     2 * block_x)
p01 = pixel(2 * block_y,     2 * block_x + 1)
p10 = pixel(2 * block_y + 1, 2 * block_x)
p11 = pixel(2 * block_y + 1, 2 * block_x + 1)
```

Use one line buffer to store the upper row of each row pair.

For the first RTL implementation, the line buffer must behave as a small
register array with combinational read:

```text
line_buffer[0 : IMG_WIDTH - 1]
```

Do not infer or assume synchronous single-port RAM unless the FSM is explicitly
changed to account for read latency.

### Datapath

Average calculation:

```text
sum = p00 + p01 + p10 + p11
avg = sum >> 2
```

Use truncation only. Do not round up.

Each 8-bit pixel must be zero-extended to 10 bits before addition. The sum path
must be at least 10 bits because:

```text
255 * 4 = 1020
```

The output average is 8 bits:

```text
avg = sum[9:2]
```

### FSM

Use the five-state FSM from the microarchitecture:

```text
IDLE
COLLECT_BLOCK
COMPUTE_AVG
OUTPUT_BLOCK
FRAME_DONE
```

Required transition behavior:

- `IDLE` waits for a valid accepted `in_frame_start` pixel.
- `COLLECT_BLOCK` accepts pixels and forms 2x2 blocks.
- `COLLECT_BLOCK` stays active until a complete block is captured.
- `COMPUTE_AVG` lasts one cycle.
- `OUTPUT_BLOCK` holds output valid/data stable until accepted by
  `out_ready`.
- `FRAME_DONE` performs one cleanup cycle and returns to `IDLE`.
- The final input pixel must still go through `COMPUTE_AVG` and `OUTPUT_BLOCK`.
  Do not skip the final compressed output.

### Handshake

Input transfer:

```text
in_valid && in_ready
```

Output transfer:

```text
out_valid && out_ready
```

Rules:

- Update input counters only on input transfer.
- Write the line buffer only on input transfer.
- Capture pixel registers only on input transfer.
- Keep `in_ready` low in `COMPUTE_AVG`, `OUTPUT_BLOCK`, and `FRAME_DONE`.
- Keep `out_valid`, `out_data`, `out_frame_start`, and `out_frame_end` stable
  while `out_valid` is high and `out_ready` is low.
- Do not allow a new input pixel to overwrite the current block while waiting
  for output acceptance.

### Frame Handling

Use fixed `IMG_WIDTH` and `IMG_HEIGHT` counters as the source of truth for frame
length.

`in_frame_start` marks the first accepted pixel of a frame.

`in_frame_end` is not used to terminate the frame in the first RTL version:

- Early `in_frame_end` is ignored.
- Late `in_frame_end` is ignored.
- Missing `in_frame_end` is ignored.
- Matching `in_frame_end` does not change the control flow.

`out_frame_start` must be asserted only for the first compressed block transfer.
`out_frame_end` must be asserted only for the final compressed block transfer.

## Suggested File Organization

If RTL files are created, use this structure unless the user asks otherwise:

```text
rtl/
  image_compressor_top.sv

tb/
  tb_image_compressor_top.sv

scripts/
  run_sim.sh
```

Keep the first RTL version as a single small module unless splitting files
clearly improves readability.

## Coding Style

- Prefer SystemVerilog for new RTL.
- Use parameters for `IMG_WIDTH`, `IMG_HEIGHT`, and `PIXEL_WIDTH`.
- Default `PIXEL_WIDTH` should be 8.
- Keep naming consistent with the architecture documents:
  - `in_valid`
  - `in_ready`
  - `in_pixel`
  - `in_frame_start`
  - `in_frame_end`
  - `out_valid`
  - `out_ready`
  - `out_data`
  - `out_frame_start`
  - `out_frame_end`
- Use clear sequential and combinational separation.
- Use nonblocking assignments for clocked state/register updates.
- Be careful not to compute `avg_reg` from a newly assigned `sum_reg` in the
  same clocked block. Use a 10-bit combinational `sum_wire`, or add a separate
  compute state.
- Keep comments short and useful.
- Do not add unrelated abstractions.

## Verification Expectations

When creating RTL, also create a focused testbench unless the user explicitly
asks for RTL only.

Minimum tests:

- Reset behavior
- One 4x4 frame with known output values
- One 16x16 or 32x32 frame with generated expected averages
- Output backpressure where `out_ready` is held low in `OUTPUT_BLOCK`
- Input stalls where `in_valid` is held low
- Final block and `out_frame_end` behavior
- Early, late, or missing `in_frame_end` if the testbench includes that signal

Use Icarus Verilog if practical in this environment.

Known available commands may include:

```text
iverilog
vvp
./scripts/run_sim.sh
```

## Documentation Rules

Do not rewrite architecture documents unless the user asks for documentation
updates.

If RTL implementation reveals an architecture ambiguity, document the issue in
the response and make the smallest reasonable implementation choice consistent
with `μArchitecture.md`.

If creating or changing RTL, summarize:

- Files created or changed
- Main implementation choices
- Verification commands run
- Any remaining limitations

