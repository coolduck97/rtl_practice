# Simple 2x2 Average Image Compressor uArchitecture Spec

## 1. Scope

This document describes the microarchitecture for the simple 2x2 average image
compressor. It is based on `architecture.md` and is intended to guide a future
RTL implementation.

The compressor accepts one 8-bit grayscale pixel at a time in raster-scan order.
It stores one upper image row in a line buffer, combines it with the following
lower row, and outputs one 8-bit average for each 2x2 block.

## 2. Internal Registers

### Frame and Position Registers

| Register | Width | Reset Value | Description |
| --- | ---: | ---: | --- |
| `x_count` | enough for `IMG_WIDTH - 1` | 0 | Current input pixel column |
| `y_count` | enough for `IMG_HEIGHT - 1` | 0 | Current input pixel row |
| `block_x_count` | enough for `(IMG_WIDTH / 2) - 1` | 0 | Current output block column |
| `block_y_count` | enough for `(IMG_HEIGHT / 2) - 1` | 0 | Current output block row |
| `pixel_count` | enough for `IMG_WIDTH * IMG_HEIGHT` | 0 | Optional accepted-pixel counter |
| `block_count` | enough for `(IMG_WIDTH / 2) * (IMG_HEIGHT / 2)` | 0 | Optional output-block counter |

`x_count` and `y_count` are the primary counters for input position. The
optional flat counters can simplify verification and final-frame checks.

### Pixel and Datapath Registers

| Register | Width | Reset Value | Description |
| --- | ---: | ---: | --- |
| `p00_reg` | 8 | 0 | Upper-left pixel of current block |
| `p01_reg` | 8 | 0 | Upper-right pixel of current block |
| `p10_reg` | 8 | 0 | Lower-left pixel of current block |
| `p11_reg` | 8 | 0 | Lower-right pixel of current block |
| `sum_reg` | 10 | 0 | Registered four-pixel sum |
| `avg_reg` | 8 | 0 | Registered block average |

The four pixel registers hold exactly one complete 2x2 block at a time. They
must not be overwritten while the current block is being computed or output.

### Control Registers

| Register | Width | Reset Value | Description |
| --- | ---: | ---: | --- |
| `state` | enough for 5 states | `IDLE` | Current FSM state |
| `first_block_reg` | 1 | 0 | Indicates the first output block of a frame |
| `last_block_reg` | 1 | 0 | Indicates the last output block of a frame |
| `block_ready_reg` | 1 | 0 | Indicates that `p00` to `p11` hold a complete block |

`first_block_reg` drives `out_frame_start` during the first output transfer.
`last_block_reg` drives `out_frame_end` during the final output transfer.

## 3. Datapath

The datapath computes a truncated average of four 8-bit pixels.

```text
p00_reg -- zero extend to 10 bits --+
p01_reg -- zero extend to 10 bits --+
p10_reg -- zero extend to 10 bits --+--> sum_wire[9:0] --> sum_reg[9:0]
p11_reg -- zero extend to 10 bits --+

avg_wire[7:0] = sum_wire[9:2]
avg_reg[7:0]  = avg_wire[7:0]
```

Each pixel must be zero-extended to 10 bits before addition:

```text
sum_wire =
    zero_extend_10(p00_reg)
  + zero_extend_10(p01_reg)
  + zero_extend_10(p10_reg)
  + zero_extend_10(p11_reg)
```

The maximum sum is:

```text
255 + 255 + 255 + 255 = 1020
```

So `sum_wire` and `sum_reg` require 10 bits.

The average uses truncation:

```text
avg_wire = sum_wire[9:2]
```

No rounding up is performed.

## 4. Buffer Organization

The first version uses one line buffer:

```text
line_buffer[0 : IMG_WIDTH - 1]
```

Each entry is 8 bits wide.

The line buffer stores the upper row of the current row pair. It is implemented
as a small register array or equivalent storage with combinational read.
Synchronous RAM is not assumed in this version because synchronous read latency
would require additional FSM states.

### Line Buffer Write Rule

When an input pixel is accepted and `y_count` is even:

```text
line_buffer[x_count] stores in_pixel
```

This stores the upper row of a 2-row group.

### Line Buffer Read Rule

When an input pixel is accepted and `y_count` is odd:

- If `x_count` is even:
  - `p10_reg` captures `in_pixel`.
  - `p00_reg` captures `line_buffer[x_count]`.
- If `x_count` is odd:
  - `p11_reg` captures `in_pixel`.
  - `p01_reg` captures `line_buffer[x_count]`.
  - The 2x2 block is complete.

The block is complete only after the odd-row, odd-column pixel is accepted.

## 5. FSM State Transitions

The FSM has five states:

```text
IDLE
COLLECT_BLOCK
COMPUTE_AVG
OUTPUT_BLOCK
FRAME_DONE
```

### State Transition Table

| Current State | Condition | Next State |
| --- | --- | --- |
| `IDLE` | No accepted frame-start pixel | `IDLE` |
| `IDLE` | `in_valid && in_ready && in_frame_start` | `COLLECT_BLOCK` |
| `COLLECT_BLOCK` | Accepted pixel does not complete a 2x2 block | `COLLECT_BLOCK` |
| `COLLECT_BLOCK` | Accepted pixel completes a 2x2 block | `COMPUTE_AVG` |
| `COMPUTE_AVG` | Always after one cycle | `OUTPUT_BLOCK` |
| `OUTPUT_BLOCK` | `!out_ready` | `OUTPUT_BLOCK` |
| `OUTPUT_BLOCK` | `out_ready && !last_block_reg` | `COLLECT_BLOCK` |
| `OUTPUT_BLOCK` | `out_ready && last_block_reg` | `FRAME_DONE` |
| `FRAME_DONE` | Always after one cleanup cycle | `IDLE` |

### State Actions

`IDLE`:

- `out_valid` is low.
- `in_ready` is high when the compressor can accept a new frame.
- Counters and internal valid flags are cleared before accepting the first
  pixel.
- The first accepted pixel must have `in_frame_start` high.

`COLLECT_BLOCK`:

- `in_ready` is high while the next pixel can be accepted.
- Input counters update only on an input handshake.
- Upper-row pixels write into `line_buffer`.
- Lower-row pixels capture `p10/p11` and read `p00/p01` from `line_buffer`.
- The FSM stays in this state until a complete 2x2 block is captured.

`COMPUTE_AVG`:

- `in_ready` is low.
- `out_valid` is low.
- `sum_wire` is calculated from the four pixel registers.
- `sum_reg` and `avg_reg` are updated.
- This state lasts one cycle.

`OUTPUT_BLOCK`:

- `in_ready` is low.
- `out_valid` is high.
- `out_data` is driven from `avg_reg`.
- `out_frame_start` reflects `first_block_reg`.
- `out_frame_end` reflects `last_block_reg`.
- The state is held until `out_ready` is high.

`FRAME_DONE`:

- `out_valid` is low.
- `in_ready` is low for the cleanup cycle.
- Counters and per-frame flags are cleared for the next frame.
- The FSM returns to `IDLE` on the next clock.

## 6. Handshake Behavior

### Input Handshake

An input pixel is accepted only when:

```text
in_valid && in_ready
```

`x_count`, `y_count`, line-buffer writes, and pixel-register captures update
only on this handshake.

`in_ready` behavior:

| State | `in_ready` |
| --- | --- |
| `IDLE` | 1 when ready for a new frame-start pixel |
| `COLLECT_BLOCK` | 1 while a pixel can be accepted |
| `COMPUTE_AVG` | 0 |
| `OUTPUT_BLOCK` | 0 |
| `FRAME_DONE` | 0 |

Holding `in_ready` low in `OUTPUT_BLOCK` prevents the next input pixel from
overwriting the current block registers while `out_valid` is waiting for
`out_ready`.

### Output Handshake

An output block is accepted only when:

```text
out_valid && out_ready
```

`out_valid` must remain high in `OUTPUT_BLOCK` until the handshake occurs.
`out_data`, `out_frame_start`, and `out_frame_end` must remain stable while
`out_valid` is high and `out_ready` is low.

This design can stall the input stream if the output side applies backpressure.
That is acceptable for the first version.

## 7. Reset Behavior

Reset is active low.

When reset is asserted:

- `state` becomes `IDLE`.
- `x_count`, `y_count`, `block_x_count`, and `block_y_count` clear to 0.
- Optional `pixel_count` and `block_count` clear to 0.
- `p00_reg`, `p01_reg`, `p10_reg`, and `p11_reg` clear to 0.
- `sum_reg` clears to 0.
- `avg_reg` clears to 0.
- `first_block_reg` clears to 0.
- `last_block_reg` clears to 0.
- `block_ready_reg` clears to 0.
- `out_valid`, `out_frame_start`, and `out_frame_end` clear to 0.

`line_buffer` may be cleared for easier simulation debug. It is not required
for correctness if the implementation only reads entries after valid upper-row
pixels have been written.

After reset is released, the compressor waits in `IDLE` for a valid
`in_frame_start` pixel.

## 8. End-of-Frame Behavior

The frame size is fixed by `IMG_WIDTH` and `IMG_HEIGHT`.

The final input pixel position is:

```text
x_count == IMG_WIDTH - 1
y_count == IMG_HEIGHT - 1
```

The final output block position is:

```text
block_x_count == (IMG_WIDTH / 2) - 1
block_y_count == (IMG_HEIGHT / 2) - 1
```

When the final input pixel is accepted, it completes the final 2x2 block. The
FSM must still execute:

```text
COMPUTE_AVG -> OUTPUT_BLOCK -> FRAME_DONE
```

`out_frame_end` is asserted only during the final output block transfer.

The first version does not use `in_frame_end` to terminate the frame:

- Early `in_frame_end` is ignored.
- Late `in_frame_end` is ignored.
- Missing `in_frame_end` is ignored.
- Matching `in_frame_end` is accepted as normal but does not change the control
  flow.

## 9. Cycle-Level Operation

This section describes the expected cycle-level behavior for one block in a row
pair. The example assumes the upper row has already been stored in
`line_buffer`.

### Lower-Row Even Column

Condition:

```text
state == COLLECT_BLOCK
in_valid && in_ready
y_count is odd
x_count is even
```

Cycle action:

- Capture `p10_reg` from `in_pixel`.
- Capture `p00_reg` from `line_buffer[x_count]`.
- Increment `x_count`.
- Stay in `COLLECT_BLOCK`.

### Lower-Row Odd Column

Condition:

```text
state == COLLECT_BLOCK
in_valid && in_ready
y_count is odd
x_count is odd
```

Cycle action:

- Capture `p11_reg` from `in_pixel`.
- Capture `p01_reg` from `line_buffer[x_count]`.
- Mark the block as complete.
- Increment `x_count` or wrap to the next row if this is the last column.
- Move to `COMPUTE_AVG` on the next cycle.

### Compute Cycle

Condition:

```text
state == COMPUTE_AVG
```

Cycle action:

- Drive `in_ready` low.
- Calculate `sum_wire` from zero-extended `p00_reg`, `p01_reg`, `p10_reg`, and
  `p11_reg`.
- Update `sum_reg`.
- Update `avg_reg`.
- Move to `OUTPUT_BLOCK` on the next cycle.

### Output Cycle

Condition:

```text
state == OUTPUT_BLOCK
```

Cycle action:

- Drive `out_valid` high.
- Drive `out_data` from `avg_reg`.
- Hold output signals stable until `out_ready` is high.
- On output handshake, update output block counters.
- If the output block is not the last block, move to `COLLECT_BLOCK`.
- If the output block is the last block, move to `FRAME_DONE`.

### Cleanup Cycle

Condition:

```text
state == FRAME_DONE
```

Cycle action:

- Clear per-frame counters and flags.
- Keep `in_ready` low for this cycle.
- Move to `IDLE` on the next cycle.

## 10. Corner Cases

### Output Backpressure

If `out_ready` is low in `OUTPUT_BLOCK`:

- `out_valid` remains high.
- `out_data` remains stable.
- `out_frame_start` and `out_frame_end` remain stable.
- `in_ready` remains low.
- The current block registers are not overwritten.

### Input Stall

If `in_valid` is low while `in_ready` is high:

- No input pixel is accepted.
- Input counters do not change.
- Line-buffer contents do not change.
- Pixel registers do not change.
- The FSM remains in its current input-accepting state.

### Early, Late, or Missing `in_frame_end`

The compressor uses counters for frame length. Therefore:

- Early `in_frame_end` does not end the frame.
- Late `in_frame_end` does not extend the frame.
- Missing `in_frame_end` does not prevent the frame from completing.

### Final Pixel of Frame

The final pixel is normally the lower-right pixel of the final 2x2 block.
Accepting it does not complete the frame immediately. The compressor still
computes and outputs the final average before entering `FRAME_DONE`.

### Odd Image Dimensions

Odd `IMG_WIDTH` or odd `IMG_HEIGHT` is not supported. The first RTL version
should treat odd dimensions as an invalid configuration.

### Line Buffer Read Latency

This microarchitecture assumes combinational line-buffer reads. If the storage
implementation has synchronous read latency, the cycle-level behavior in this
document is no longer valid without additional wait states.

### Reset During Active Frame

If reset is asserted during an active frame:

- The current frame is discarded.
- All counters and block registers are cleared.
- Any pending output is invalidated.
- After reset is released, the compressor waits for a new frame-start pixel.
