# Simple 2x2 Average Image Compressor Architecture

## 1. Design Overview

This document describes the RTL architecture for a simple grayscale image
compressor.

The compressor receives an 8-bit grayscale pixel stream in raster-scan order.
It groups pixels into 2x2 blocks and replaces each block with one 8-bit average
value.

The selected compression method is Simple Block-based Compression:

```text
Input 2x2 block:
p00, p01
p10, p11

Compressed output:
block_avg
```

The average is calculated as:

```text
sum = p00 + p01 + p10 + p11
avg = sum >> 2
```

This reduces four 8-bit pixels into one 8-bit average value. The fixed
pixel-data compression ratio is therefore 4:1, excluding optional metadata.

This architecture is intended for beginner RTL training. It focuses on a clear
and simple implementation rather than maximum compression efficiency.

## 2. Assumptions and Design Scope

### Supported

- Grayscale images only
- 8-bit pixel input
- Small image sizes, such as 16x16 or 32x32
- Raster-scan input pixel order
- 2x2 block-based compression
- Average-only lossy compression
- Fixed image width and height parameters
- Even image width
- Even image height
- One compressed output value per 2x2 block

### Not Supported in the First Version

- Color images
- Odd image width
- Odd image height
- Variable block sizes
- More advanced compression methods
- Decompression
- Runtime-programmable image size

## 3. Input Stream Interface

The compressor receives one pixel at a time through a simple streaming input
interface.

Suggested input signals:

| Signal | Direction | Width | Description |
| --- | --- | ---: | --- |
| `clk` | input | 1 | Clock |
| `rst_n` | input | 1 | Active-low reset |
| `in_valid` | input | 1 | Input pixel is valid |
| `in_ready` | output | 1 | Compressor can accept a pixel |
| `in_pixel` | input | 8 | Input grayscale pixel |
| `in_frame_start` | input | 1 | Marks the first pixel of a frame |
| `in_frame_end` | input | 1 | Marks the last pixel of a frame |

The input stream is assumed to arrive in raster-scan order:

```text
row 0: pixel(0,0), pixel(0,1), pixel(0,2), ...
row 1: pixel(1,0), pixel(1,1), pixel(1,2), ...
row 2: pixel(2,0), pixel(2,1), pixel(2,2), ...
```

A pixel transfer occurs when both `in_valid` and `in_ready` are high on the
same clock cycle.

For the first version, the compressor keeps `in_ready` high only when it can
accept and safely store the next input pixel. `in_ready` is low while computing
or outputting a compressed block. This prevents a new input pixel from
overwriting the current block registers before the compressed output is
accepted.

The first version uses the fixed `IMG_WIDTH` and `IMG_HEIGHT` counters as the
main source of frame length information. `in_frame_start` marks the beginning of
a frame. `in_frame_end` may be used as a debug or consistency check, but the
compressor does not depend on it to decide the final pixel.

For the first version:

- If `in_frame_end` arrives early, the compressor ignores it and continues until
  the counter-based final pixel position is reached.
- If `in_frame_end` arrives late or never arrives, the compressor still ends the
  frame using the fixed `IMG_WIDTH` and `IMG_HEIGHT` counters.
- If `in_frame_end` arrives at the expected final pixel, no special action is
  needed beyond the normal counter-based end-of-frame flow.

Later RTL may add an error flag for `in_frame_end` mismatch, but error handling
is outside this first architecture.

## 4. Output Stream Interface

The compressor outputs one compressed value for each 2x2 input block.

Suggested output signals:

| Signal | Direction | Width | Description |
| --- | --- | ---: | --- |
| `out_valid` | output | 1 | Output packet is valid |
| `out_ready` | input | 1 | Downstream block can accept output |
| `out_data` | output | 8 | Compressed block average |
| `out_frame_start` | output | 1 | Marks the first compressed block of a frame |
| `out_frame_end` | output | 1 | Marks the last compressed block of a frame |

An output transfer occurs when both `out_valid` and `out_ready` are high on the
same clock cycle.

For an image of size `IMG_WIDTH x IMG_HEIGHT`, the number of output blocks is:

```text
NUM_BLOCKS = (IMG_WIDTH / 2) * (IMG_HEIGHT / 2)
```

For example:

```text
16x16 input image -> 8x8 compressed blocks -> 64 output values
32x32 input image -> 16x16 compressed blocks -> 256 output values
```

## 5. Compressed Packet Format

The first version uses a simple packet format containing only the average value.

```text
out_data[7:0] = block_avg[7:0]
```

Optional metadata may be added later, such as:

- Block x position
- Block y position
- Frame start marker
- Frame end marker
- Image width and height header

For the first version, block position metadata is not required because output
blocks are produced in raster-scan block order.

The output block order is:

```text
block row 0: block(0,0), block(0,1), block(0,2), ...
block row 1: block(1,0), block(1,1), block(1,2), ...
```

## 6. 2x2 Block Formation Method

A 2x2 block contains four pixels:

```text
p00, p01
p10, p11
```

Where:

- `p00` is the upper-left pixel
- `p01` is the upper-right pixel
- `p10` is the lower-left pixel
- `p11` is the lower-right pixel

Because pixels arrive in raster-scan order, pixels from two adjacent rows are
needed to form one 2x2 block.

For a block at block coordinate `(block_x, block_y)`:

```text
p00 = pixel(2 * block_y,     2 * block_x)
p01 = pixel(2 * block_y,     2 * block_x + 1)
p10 = pixel(2 * block_y + 1, 2 * block_x)
p11 = pixel(2 * block_y + 1, 2 * block_x + 1)
```

### Beginner-Friendly Buffering Approach

The recommended first implementation uses one line buffer for the previous row.
The line buffer is a small register array with combinational read. This means
`line_buffer[x_count]` can be read in the same cycle that the lower-row pixel is
accepted.

The flow is:

1. Receive the first row of pixels and store it in a line buffer.
2. Receive the second row of pixels.
3. For every pair of adjacent columns:
   - Read `p00` and `p01` from the line buffer.
   - Use the current row input pixels as `p10` and `p11`.
   - Calculate the average.
   - Output one compressed block.
4. Repeat the same process for the next pair of rows.

For row pairs:

```text
rows 0 and 1 -> compressed block row 0
rows 2 and 3 -> compressed block row 1
rows 4 and 5 -> compressed block row 2
```

This approach is simple because it only requires storing one full image row.

For a one-pixel-at-a-time stream, block collection can be described by the row
and column counters:

- If `y_count` is even, the current pixel belongs to the upper row of a block
  row. Store it into `line_buffer[x_count]`.
- If `y_count` is odd and `x_count` is even, the current pixel is `p10`.
  At the same time, read `p00` from `line_buffer[x_count]`.
- If `y_count` is odd and `x_count` is odd, the current pixel is `p11`.
  At the same time, read `p01` from `line_buffer[x_count]`.
- After `p11` is accepted, the complete 2x2 block is available and the FSM can
  move to `COMPUTE_AVG`.

This means a block becomes complete only after the lower-right pixel `p11` has
been accepted.

This document assumes combinational line-buffer reads. If a future version uses
a synchronous RAM for the line buffer, the FSM must add one or more wait states
or prefetch cycles before `p00` and `p01` are used.

## 7. Required Buffers and Registers

Suggested internal storage:

| Name | Width | Description |
| --- | ---: | --- |
| `line_buffer` | `IMG_WIDTH` entries, 8 bits each | Stores one row of pixels |
| `p00_reg` | 8 | Upper-left pixel of current 2x2 block |
| `p01_reg` | 8 | Upper-right pixel of current 2x2 block |
| `p10_reg` | 8 | Lower-left pixel of current 2x2 block |
| `p11_reg` | 8 | Lower-right pixel of current 2x2 block |
| `sum_reg` | 10 | Sum of four 8-bit pixels |
| `avg_reg` | 8 | Compressed average output |
| `x_count` | enough for `IMG_WIDTH` | Current pixel column |
| `y_count` | enough for `IMG_HEIGHT` | Current pixel row |
| `block_x_count` | enough for `IMG_WIDTH / 2` | Current output block column |
| `block_y_count` | enough for `IMG_HEIGHT / 2` | Current output block row |
| `state` | enough for FSM states | Current FSM state |

The `sum_reg` must be at least 10 bits because:

```text
maximum sum = 255 + 255 + 255 + 255 = 1020
```

1020 requires 10 bits.

The line buffer is best viewed as an array:

```text
line_buffer[0 : IMG_WIDTH - 1]
```

Each entry stores one 8-bit pixel from the previous row. This is easier to
write and understand in RTL than treating the whole line as one large packed
vector.

For the first RTL version, implement this array as flip-flops or another
small storage structure that supports combinational read:

```text
write upper row: line_buffer[x_count] <= in_pixel
read lower row:  p00_reg <= line_buffer[x_count]
```

A synchronous single-port RAM is not assumed in this architecture because its
read latency would require extra FSM states.

## 8. Average Calculation Datapath

The average calculation datapath is:

```text
p00_reg \
p01_reg  \
p10_reg   +--> 10-bit sum_wire --> sum_reg
p11_reg  /

sum_wire[9:2] -----------------------> avg_reg
```

Detailed operation:

1. Collect four 8-bit pixels into `p00_reg`, `p01_reg`, `p10_reg`, and
   `p11_reg`.
2. Add the four pixels using a 10-bit combinational sum path.
3. Store the combinational sum in `sum_reg`.
4. Store `sum_wire[9:2]` in `avg_reg`.

The calculation is intentionally simple:

```text
sum_wire = {2'b00, p00_reg}
         + {2'b00, p01_reg}
         + {2'b00, p10_reg}
         + {2'b00, p11_reg}

avg_reg  = sum_wire[9:2]
```

Since the maximum average is 255, the result fits in 8 bits.

Each 8-bit pixel must be zero-extended to 10 bits before addition. This avoids
accidental overflow from an RTL expression that is evaluated too narrowly.

Using `sum_wire` avoids a common RTL timing mistake. If `sum_reg` and `avg_reg`
are both assigned in the same clocked block with nonblocking assignments,
`avg_reg` would see the previous value of `sum_reg`, not the newly calculated
sum. A future RTL implementation should either use the combinational
`sum_wire` method above or split the operation into separate `COMPUTE_SUM` and
`COMPUTE_AVG` states.

## 9. Rounding Behavior

The first version uses truncation.

That means fractional parts are discarded after division by 4:

```text
avg = sum >> 2
```

Examples:

```text
sum = 208 -> avg = 52
sum = 209 -> avg = 52
sum = 210 -> avg = 52
sum = 211 -> avg = 52
sum = 212 -> avg = 53
```

No rounding up is performed in this version.

If rounding is added later, the datapath could use:

```text
avg = (sum + 2) >> 2
```

That behavior is not part of the first version.

## 10. FSM States and State Transition Description

Suggested FSM states:

```text
IDLE
COLLECT_BLOCK
COMPUTE_AVG
OUTPUT_BLOCK
FRAME_DONE
```

### IDLE

The compressor waits for the start of a new frame.

Actions:

- Clear counters.
- Clear internal valid flags.
- Drive `in_ready` high when the compressor is ready to accept the first pixel
  of a new frame.
- Wait for `in_frame_start` with a valid input pixel.

Next state:

- Go to `COLLECT_BLOCK` when the first frame pixel is accepted.
- Stay in `IDLE` while no valid frame-start pixel has been accepted.

### COLLECT_BLOCK

The compressor receives input pixels and forms 2x2 blocks.

Actions:

- Accept pixels when `in_valid` and `in_ready` are high.
- Update `x_count` and `y_count`.
- Store pixels from upper rows into `line_buffer`.
- On lower rows, read matching upper-row pixels from `line_buffer`.
- Capture `p00`, `p01`, `p10`, and `p11` when a complete 2x2 block is ready.
- Keep `in_ready` high while the next pixel can be accepted.

Next state:

- Stay in `COLLECT_BLOCK` after accepting a normal pixel that does not complete
  a 2x2 block.
- Go to `COMPUTE_AVG` when all four pixels of a 2x2 block have been captured.
- Do not go directly to `FRAME_DONE` after receiving the final input pixel.
  The final input pixel is normally the `p11` pixel of the final block, so the
  FSM must still go through `COMPUTE_AVG` and `OUTPUT_BLOCK`.

### COMPUTE_AVG

The compressor calculates the block sum and average.

Actions:

- Drive `in_ready` low.
- Calculate `sum_wire = p00 + p01 + p10 + p11`.
- Store `sum_wire` in `sum_reg`.
- Store `sum_wire[9:2]` in `avg_reg`.

Next state:

- Go to `OUTPUT_BLOCK`.

### OUTPUT_BLOCK

The compressor presents the compressed average value on the output interface.

Actions:

- Drive `in_ready` low.
- Drive `out_valid` high.
- Drive `out_data` with `avg_reg`.
- Assert `out_frame_start` if this is the first compressed block of the frame.
- Assert `out_frame_end` if this is the last compressed block of the frame.

Next state:

- Stay in `OUTPUT_BLOCK` until `out_ready` is high.
- Go to `COLLECT_BLOCK` after the output transfer if more blocks remain.
- Go to `FRAME_DONE` after the output transfer if the last block was output.

### FRAME_DONE

The compressor has completed one full frame.

Actions:

- Deassert `out_valid`.
- Drive `in_ready` low for this cleanup cycle.
- Clear counters and internal block-valid flags for the next frame.

Next state:

- Go to `IDLE` on the next clock cycle.

Because the interface has no separate software-controlled `start` signal,
`IDLE` is responsible for waiting for the next `in_frame_start`.

## 11. End-of-Frame Behavior

For the first version, the image width and height are fixed and even.
Therefore, the compressor can determine the final block using counters.

The final input pixel is:

```text
x_count = IMG_WIDTH - 1
y_count = IMG_HEIGHT - 1
```

The final output block is:

```text
block_x_count = (IMG_WIDTH / 2) - 1
block_y_count = (IMG_HEIGHT / 2) - 1
```

When the final block average is output:

- `out_valid` is asserted.
- `out_data` contains the final block average.
- `out_frame_end` is asserted for that output transfer.
- The FSM moves to `FRAME_DONE` after `out_ready` accepts the final output.

The first version assumes no partial 2x2 block exists at the end of a frame.
Odd image dimensions are not supported.

## 12. Reset Behavior

The design uses active-low reset `rst_n`.

When reset is asserted:

- FSM state returns to `IDLE`.
- `in_ready` is deasserted or returned to its idle value.
- `out_valid` is deasserted.
- `out_data` is cleared.
- `out_frame_start` is cleared.
- `out_frame_end` is cleared.
- Pixel counters are cleared.
- Block counters are cleared.
- Pixel registers are cleared.
- `sum_reg` is cleared.
- `avg_reg` is cleared.

The line buffer may be cleared during reset, but this is not strictly required
if the design only reads line-buffer entries after valid pixels have been
written.

For beginner RTL implementation, clearing the line buffer can make simulation
waveforms easier to understand.

## 13. Block Diagram in Text Form

```text
                +-------------------+
in_valid -----> |                   |
in_pixel -----> |   Input Control   | ----+
in_ready <----- |                   |     |
                +-------------------+     |
                                          v
                +-------------------+   +-------------------+
                | Pixel Position    |   | Line Buffer       |
                | Counter           |   | One Previous Row  |
                +-------------------+   +-------------------+
                          |                       |
                          |                       v
                          |             +-------------------+
                          +-----------> | 2x2 Block         |
                                        | Collector         |
                                        +-------------------+
                                                  |
                                                  v
                                        +-------------------+
                                        | Sum and Average   |
                                        | Datapath          |
                                        +-------------------+
                                                  |
                                                  v
                +-------------------+   +-------------------+
                | Control FSM       |-->| Output Packet     |
                |                   |   | Generator         |
                +-------------------+   +-------------------+
                                                  |
                                                  v
                                      out_valid, out_data,
                                      out_frame_start,
                                      out_frame_end
```

## 14. Example Operation Sequence

Assume a 4x4 input image:

```text
10, 20, 30, 40
50, 60, 70, 80
11, 21, 31, 41
51, 61, 71, 81
```

The compressor forms four 2x2 blocks.

### Block 0

```text
10, 20
50, 60

sum = 10 + 20 + 50 + 60 = 140
avg = 140 >> 2 = 35
```

Output:

```text
35
```

### Block 1

```text
30, 40
70, 80

sum = 30 + 40 + 70 + 80 = 220
avg = 220 >> 2 = 55
```

Output:

```text
55
```

### Block 2

```text
11, 21
51, 61

sum = 11 + 21 + 51 + 61 = 144
avg = 144 >> 2 = 36
```

Output:

```text
36
```

### Block 3

```text
31, 41
71, 81

sum = 31 + 41 + 71 + 81 = 224
avg = 224 >> 2 = 56
```

Output:

```text
56
```

Compressed output stream:

```text
35, 55, 36, 56
```

The 4x4 image has 16 input pixels and 4 compressed output values. This matches
the 4:1 pixel-data compression ratio.

## 15. RTL Implementation Notes for a Future Stage

- Use parameters for `IMG_WIDTH` and `IMG_HEIGHT`.
- Require both parameters to be even numbers.
- Use counter widths derived from the image dimensions.
- Keep the first version simple by using one line buffer.
- Use valid/ready handshaking on both input and output interfaces.
- Make sure `in_ready` is low when the compressor cannot accept new pixels.
- Make sure `out_valid` remains high until `out_ready` accepts the output.
- Keep `in_ready` low in `COMPUTE_AVG`, `OUTPUT_BLOCK`, and `FRAME_DONE`.
- Drive `in_ready` high in `IDLE` only when the compressor is ready for a new
  frame-start pixel.
- Use a 10-bit combinational `sum_wire` and optionally register it into
  `sum_reg`.
- Zero-extend each 8-bit pixel to 10 bits before adding.
- Use `sum_wire[9:2]` for truncating division by 4 when updating `avg_reg`.
- Keep `out_frame_start` high only for the first output block transfer.
- Keep `out_frame_end` high only for the last output block transfer.
- Do not overwrite line-buffer data before it is used for the lower row.
- Treat the first-version line buffer as a small register array with
  combinational read.
- After receiving the final input pixel, still output the final compressed
  block before entering `FRAME_DONE`.
- In simulation, test at least one small image such as 4x4 before testing 16x16
  or 32x32.
- Test reset during idle and, later, reset during active frame processing.
- Test output backpressure by holding `out_ready` low during `OUTPUT_BLOCK`.
- Decompression should be handled by a separate future architecture document if
  needed.
