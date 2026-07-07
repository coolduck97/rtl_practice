# RTL Verification Interface

Build the DPI-C shared library from `c_model/`:

```sh
make dpi
```

The resulting library is `libodc_dpi.so`.

## DE-Based Comparison

Call `odc_dpi_step()` once per RTL input clock. Pass the input module's `de`,
pixel coordinate, RGB value, and ODC enable.

The C model is functional and has no pipeline latency. Queue each expected
result when its C-model DE is asserted. Pop and compare that result when the
corresponding RTL module DE is asserted.

| C-model DE | Comparison data | RTL comparison point |
| --- | --- | --- |
| `recon_de` | `recon_r/g/b` | Decompression module output DE |
| `diff_de` | signed `diff_r/g/b` | Difference module output DE |
| `memory_write_de` | address and `memory_word[3:0]` | Compression/memory-write DE |

`recon_de` and `diff_de` are zero for the first frame because no previous
frame exists. They are asserted for every active pixel from the second frame.

`memory_write_de` is asserted once per 4x4 block, when the block's bottom-right
pixel is accepted. `memory_word0` corresponds to compressed data `[31:0]` and
`memory_word3` corresponds to `[127:96]`.

Input pixels must be passed in raster order. Calls with `input_de == 0` do not
change model state and produce no result DE.

## DPI-C Import Shape

Use `chandle` for the value returned by `odc_dpi_create()`. Map C `int *`
outputs to SystemVerilog `output int`, and C `unsigned int *` memory words to
`output int unsigned`.

The comparison queues should be separate for reconstructed pixels, signed
differences, and memory writes because the RTL modules may have different
pipeline latencies.
