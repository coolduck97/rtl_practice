# Research Summary: Simple Image Compressor

## 1. Project Context

This project targets a simple grayscale image compressor for a future RTL
implementation.

Target conditions:

- Input image: grayscale
- Pixel width: 8-bit
- Example image size: 16x16 or 32x32
- Input format: pixel stream
- Output format: compressed data stream
- Main goal: beginner-friendly RTL architecture study
- Current stage: research only, no RTL coding yet

The compression method should be simple enough to implement with counters,
comparators, registers, small buffers, and a finite state machine.

## 2. Candidate Methods

The following methods were compared:

1. RLE, Run-Length Encoding
2. Delta Encoding
3. Simple Block-based Compression
4. JPEG-like DCT Compression

## 3. RLE, Run-Length Encoding

### Basic Idea

RLE compresses repeated consecutive pixel values by storing the pixel value and
the number of times it repeats.

Instead of storing:

```text
10, 10, 10, 10, 20, 20, 30
```

RLE stores:

```text
(10, 4), (20, 2), (30, 1)
```

This works well when neighboring pixels often have the same value.

### Input/Output Example

Input pixel stream:

```text
8'h55, 8'h55, 8'h55, 8'h80, 8'h80, 8'h21
```

Compressed output:

```text
value=8'h55, count=3
value=8'h80, count=2
value=8'h21, count=1
```

If count is also 8-bit, one output packet can be:

```text
{pixel_value[7:0], run_count[7:0]}
```

### Hardware Complexity

Low.

Main hardware blocks:

- Previous pixel register
- Current pixel register
- Run counter
- Comparator
- Output valid control
- Simple FSM

RLE is very suitable for stream processing because it only needs to compare the
current pixel with the previous pixel.

### Memory Requirement

Very low.

RLE does not require a full image buffer. It can operate with only a few
registers.

Required storage:

- Previous pixel register
- Run count register
- Small output register or FIFO, if needed

### Compression Efficiency

Data-dependent.

Good for:

- Images with large flat regions
- Simple test patterns
- Binary-like or low-detail grayscale images
- Repeated background areas

Poor for:

- Noisy images
- Natural images with frequent pixel changes
- Gradient images where each pixel value changes gradually

Worst case can be larger than the original data if every pixel is different,
because each pixel may need both a value and a count.

### Suitability for Beginner RTL Project

Very suitable.

RLE is a strong match for this project because it teaches:

- Stream input handling
- Registering previous data
- Equality comparison
- Counter control
- Packetized output generation
- FSM design
- End-of-frame flushing

## 4. Delta Encoding

### Basic Idea

Delta Encoding stores the difference between the current pixel and the previous
pixel instead of storing every absolute pixel value.

Instead of storing:

```text
100, 102, 103, 101
```

Delta Encoding stores:

```text
100, +2, +1, -2
```

The first pixel is stored as a reference value. After that, each output value
represents the difference from the previous pixel.

### Input/Output Example

Input pixel stream:

```text
8'd50, 8'd52, 8'd55, 8'd54
```

Compressed output:

```text
base=8'd50
delta=+2
delta=+3
delta=-1
```

If deltas are small, they may be stored with fewer bits than the original
8-bit pixel. For example, a signed 4-bit delta can represent -8 to +7.

### Hardware Complexity

Low to medium.

Main hardware blocks:

- Previous pixel register
- Subtractor
- Signed delta representation
- Range checker
- Escape handling for large deltas, if compressed width is smaller than 8 bits
- Output packing logic

If every delta is stored as 8 bits, the implementation is simple but compression
benefit is limited. If smaller deltas are used, extra control is needed when the
difference does not fit.

### Memory Requirement

Low.

Like RLE, Delta Encoding can operate as a stream and does not require a full
image buffer.

Required storage:

- Previous pixel register
- Base pixel register or output state
- Optional small output buffer

### Compression Efficiency

Good when neighboring pixels change slowly.

Good for:

- Smooth gradients
- Natural images with small local changes
- Slowly varying grayscale data

Poor for:

- Sharp edges
- Noisy images
- Random pixel values

Compression efficiency depends heavily on how the delta is encoded. Delta
Encoding alone is not always compression unless the delta uses fewer bits than
the original pixel or is combined with another coding method.

### Suitability for Beginner RTL Project

Suitable, but slightly less direct than RLE.

Delta Encoding is useful for learning subtractors, signed values, and range
checking. However, a meaningful compressed stream usually requires bit packing
or escape codes, which adds complexity.

For a first RTL compressor, it is manageable but not as simple as RLE.

## 5. Simple Block-based Compression

### Basic Idea

Simple Block-based Compression divides an image into small blocks, such as 2x2
or 4x4 pixels, and compresses each block using a simple rule.

Possible simple rules:

- Store one average value per block
- Store min and max values per block
- Store a base value plus small differences
- Store whether the block is uniform

For example, a 2x2 block:

```text
50, 51
49, 50
```

Can be approximated by one average value:

```text
avg=50
```

This is lossy compression because exact pixel values are not preserved.

### Input/Output Example

Input 2x2 block:

```text
52, 53
51, 52
```

Compressed output using average-only block compression:

```text
block_avg=52
```

Recovered block:

```text
52, 52
52, 52
```

Another possible format using base plus small delta:

```text
base=52
delta=0, +1, -1, 0
```

### Hardware Complexity

Medium.

Main hardware blocks:

- Small block buffer
- Address or pixel position counter
- Adders for average calculation
- Divider or shift logic if block size is power-of-two
- Optional min/max comparators
- Output control FSM

For 2x2 blocks, complexity is still reasonable. For larger blocks, buffering
and control become more complex.

### Memory Requirement

Medium.

Unlike RLE and Delta Encoding, block-based compression usually needs to store
multiple pixels before output can be generated.

Required storage:

- 2x2 or 4x4 block buffer
- Pixel position counters
- Optional line buffer if blocks are formed from raster-scan stream input

For a raster stream, a 2x2 block may require line buffering unless the input
format is already block-ordered.

### Compression Efficiency

Moderate.

Good for:

- Smooth image regions
- Applications that allow lossy compression
- Fixed compression ratio experiments

Poor for:

- Images where exact reconstruction is required
- High-detail regions
- Sharp edges

Average-only block compression has predictable compression size but loses image
quality. Base-plus-delta block compression can preserve more detail but needs
more logic.

### Suitability for Beginner RTL Project

Suitable.

This method is useful if the goal is to study buffering, block control, and
lossy compression. However, it is more complex than RLE because stream input
must be grouped into blocks.

For this project, Simple Block-based Compression is a reasonable choice if the
design goal gives more weight to compression ratio and fixed-size compressed
output than to the simplest possible RTL implementation.

## 6. JPEG-like DCT Compression

### Basic Idea

JPEG-like compression divides the image into blocks, usually 8x8, applies a
Discrete Cosine Transform, quantizes the frequency coefficients, and then uses
entropy coding.

Basic flow:

```text
pixels -> 8x8 block -> DCT -> quantization -> zigzag scan -> entropy coding
```

DCT converts spatial pixel data into frequency-domain coefficients. After that,
quantization removes less important high-frequency information.

### Input/Output Example

Input 8x8 pixel block:

```text
64 grayscale pixels
```

Compressed output conceptually contains:

```text
DC coefficient
quantized AC coefficients
zero-run symbols
entropy-coded data
```

The actual output format is much more complex than RLE or Delta Encoding.

### Hardware Complexity

High.

Main hardware blocks:

- 8x8 block buffer
- DCT computation units
- Multipliers or constant coefficient arithmetic
- Quantization logic
- Zigzag scan
- Entropy coding
- More complex control FSM

Even a simplified DCT compressor is significantly more difficult than RLE,
Delta Encoding, or simple block compression.

### Memory Requirement

High for this project level.

Required storage:

- 8x8 block buffer
- Intermediate coefficient storage
- Quantization table
- Output buffer

The design also needs careful bit-width planning because DCT coefficients are
wider than the original 8-bit pixels.

### Compression Efficiency

High for natural images.

JPEG-like DCT compression can achieve much better compression than simple RLE or
Delta Encoding, especially for natural images. However, this benefit comes with
much higher design complexity.

It is usually lossy due to quantization.

### Suitability for Beginner RTL Project

Not suitable for this beginner project.

It is too complex for the current goal because it requires arithmetic-heavy
datapaths, block buffering, coefficient management, and advanced coding stages.

It may be useful as a future advanced project, but it should not be selected for
the first implementation.

## 7. Comparison Table

| Method | Hardware Complexity | Memory Requirement | Compression Efficiency | Stream Friendly | Beginner Suitability |
| --- | --- | --- | --- | --- | --- |
| RLE | Low | Very low | Good for repeated pixels, poor for noisy data | Very good | Very high |
| Delta Encoding | Low to medium | Low | Good for smooth changes if deltas are packed efficiently | Good | Medium to high |
| Simple Block-based | Medium | Medium | Predictable, fixed-ratio possible, often lossy | Medium | Medium |
| JPEG-like DCT | High | High | High for natural images | Low to medium | Low |

## 8. Recommendation

The selected compression method for this project is Simple Block-based
Compression.

Reasons:

- It can provide a predictable compressed data size.
- It can achieve better compression than plain RLE for smooth grayscale images
  when lossy compression is acceptable.
- It is still much simpler than JPEG-like DCT compression.
- It is useful for learning block buffering, pixel grouping, simple arithmetic,
  and output packet control.
- It fits small images such as 16x16 or 32x32, where buffering cost is
  manageable.
- It gives a clear path from research to architecture without requiring
  multiplier-heavy transform logic.

Recommended compressed packet format:

```text
{block_mode[1:0], block_data}
```

For the first architecture version, a simple 2x2 average-only lossy format is
recommended:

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

This reduces four 8-bit pixels, 32 bits total, into one 8-bit average value.
That gives a fixed 4:1 pixel-data compression ratio for the basic version,
excluding any optional metadata.

## 9. Notes for Next Architecture Stage

The next architecture document should define:

- Input stream interface
- Output stream interface
- Packet format
- Block size, for example 2x2 or 4x4
- Whether the input stream is raster-order or block-order
- Block buffer structure
- Average calculation method
- Rounding behavior
- Whether compression is lossy or lossless
- End-of-frame behavior
- Reset behavior
- FSM states
- Block diagram

Likely Simple Block-based FSM states:

- IDLE
- COLLECT_BLOCK
- COMPUTE_BLOCK_VALUE
- OUTPUT_BLOCK
- HANDLE_FRAME_END
