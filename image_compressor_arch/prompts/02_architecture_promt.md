# Architecture Prompt

You are an RTL architecture assistant.

I want to design a simple image compressor for RTL implementation later.

The research stage selected Simple Block-based Compression as the compression
method for this project.

Project constraints:
- Input image is grayscale
- Pixel width is 8-bit
- Image size is small, for example 16x16 or 32x32
- Input format is a pixel stream
- Hardware implementation should be simple
- This project is for beginner RTL training
- Focus only on Architecture stage

Selected compression method:
- Simple Block-based Compression
- Use a 2x2 block
- Use average-only lossy compression
- Compress four 8-bit pixels into one 8-bit average value
- Fixed pixel-data compression ratio is 4:1, excluding optional metadata

Example:

```text
Input 2x2 block:
52, 53
51, 52

Output:
block_avg = 52

Recovered 2x2 block:
52, 52
52, 52
```

Please write an RTL architecture document for this compressor.

The architecture document should include:

1. Design overview
2. Assumptions and design scope
3. Input stream interface
4. Output stream interface
5. Compressed packet format
6. 2x2 block formation method
7. Required buffers and registers
8. Average calculation datapath
9. Rounding behavior
10. FSM states and state transition description
11. End-of-frame behavior
12. Reset behavior
13. Block diagram in text form
14. Example operation sequence
15. RTL implementation notes for a future stage

Architecture details to use:

- The compressor receives pixels in raster-scan order.
- A 2x2 block contains:

```text
p00, p01
p10, p11
```

- Average calculation:

```text
sum = p00 + p01 + p10 + p11
avg = sum >> 2
```

- Use truncation for the first version instead of rounding up.
- The maximum sum is 255 * 4 = 1020, so the sum register needs at least
  10 bits.
- The average output is 8 bits.
- Assume image width and height are even numbers.
- For the first version, assume fixed image size parameters are available.
- Do not support odd image width or odd image height in the first version.
- Do not support decompression in this architecture document.

Suggested internal blocks:

- Input control
- Pixel position counter
- Line buffer or small block buffer
- 2x2 block collector
- Sum and average datapath
- Output packet generator
- Control FSM

Suggested FSM states:

- IDLE
- COLLECT_BLOCK
- COMPUTE_AVG
- OUTPUT_BLOCK
- FRAME_DONE

Please keep the design beginner-friendly.

Explain the architecture clearly enough that a beginner can later write
Verilog/SystemVerilog RTL from the document.
