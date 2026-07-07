# ODC RTL

The RTL implements the algorithm in `spec.md` and matches the C model:

- RGB888 raster input
- Parameterized image width and height
- 4x4 mean plus 2-bit residual compression
- Previous compressed-frame reconstruction
- Signed overdrive compensation and saturation
- First-frame and disabled-ODC bypass
- Register block buffers covering the active 4-line block row

Verification-only reconstructed pixel, signed difference, and compressed
memory-write signals remain internal to `odc_top.sv`. Testbenches observe them
through hierarchical `dut.verify_*` references; they are not part of the top
I/O and are excluded when `SYNTHESIS` is defined.

`IMG_WIDTH` and `IMG_HEIGHT` are configurable parameters and must be multiples
of four. The current compression format requires `BLOCK_SIZE=4`,
`PIXEL_WIDTH=8`, and `SRAM_DATA_WIDTH=128`.

The output pixel and reconstructed/difference debug signals have one clock of
latency from the corresponding input pixel. Debug comparisons should only be
made when their associated DE output is asserted.

## Memory Replacement Boundary

`memory_wrapper.sv` models a synchronous single-port SRAM using registers:

| `i_en` | `i_we` | Operation |
| --- | --- | --- |
| 0 | X | Hold |
| 1 | 0 | Synchronous read |
| 1 | 1 | Synchronous write |

For a read, `o_rdata` updates immediately after the rising edge accepting the
read address. A write does not change `o_rdata`.

During normal frames, `odc_top.sv` reads the previous compressed block at the
first pixel of every four-pixel horizontal block segment. The input pixel and
control signals are delayed to align with the one-cycle SRAM read result.
At the bottom-right pixel of each 4x4 block, the compressed current block is
written to the same address. Read and write are never scheduled together; if a
conflict is introduced, read has priority and simulation reports an error.

To use a real SRAM macro, replace the register array and sequential block
inside `memory_wrapper.sv` while preserving this one-cycle read contract.

### Read/Write Timing

For each four-pixel horizontal block segment in a normal frame:

```text
cycle N     : accept segment pixel 0, issue SRAM read
cycle N+1   : SRAM read data is available, output compensated pixel 0
cycle N+2~4 : output compensated pixels 1~3 using held SRAM read data
```

For the final row of a 4x4 block:

```text
segment pixel 0 : read previous compressed block
segment pixel 3 : write current compressed block to the same address
```

The read completes before the write request. Internal
`memory_write_commit` is asserted only for a write that is actually committed
to the SRAM port.

## Simulation

```sh
cd sim
make run
```

The tests check first-frame bypass, compressed memory writes, normal frame
reconstruction/difference/compensation, disabled-ODC bypass, continuous
one-pixel-per-clock input, and single-port read/write exclusion.
