#ifndef ODC_MODEL_H
#define ODC_MODEL_H

#include <stddef.h>
#include <stdint.h>

#define ODC_BLOCK_SIZE 4
#define ODC_BLOCK_PIXELS 16
#define ODC_CHANNELS 3
#define ODC_GAIN_SHIFT_DEFAULT 2

typedef struct {
    uint8_t r;
    uint8_t g;
    uint8_t b;
} OdcPixel;

/*
 * word[0] contains compressed_block[31:0].
 * word[3] contains compressed_block[127:96].
 */
typedef struct {
    uint32_t word[4];
} OdcCompressedBlock;

typedef struct {
    int output_de;
    OdcPixel output;

    int recon_de;
    OdcPixel previous_reconstructed;

    int diff_de;
    int diff_r;
    int diff_g;
    int diff_b;

    int memory_write_de;
    size_t memory_write_address;
    OdcCompressedBlock memory_write_data;
} OdcPixelResult;

typedef struct {
    size_t width;
    size_t height;
    size_t blocks_per_line;
    size_t total_blocks;
    unsigned int gain_shift;
    int has_previous_frame;
    OdcCompressedBlock *memory;
    OdcPixel *current_frame;
} OdcModel;

int odc_model_init(OdcModel *model, size_t width, size_t height,
                   unsigned int gain_shift);
void odc_model_reset(OdcModel *model);
void odc_model_destroy(OdcModel *model);

void odc_compress_block(const OdcPixel block[ODC_BLOCK_PIXELS],
                        OdcCompressedBlock *compressed);
void odc_decompress_block(const OdcCompressedBlock *compressed,
                          OdcPixel block[ODC_BLOCK_PIXELS]);

/*
 * Call once per RTL input cycle. When input_de is zero, x/y/current are
 * ignored and all result DE signals are zero.
 *
 * The C model is latency-free. Queue each result when its DE is asserted,
 * then compare it when the corresponding RTL module DE is asserted.
 */
int odc_model_process_pixel(OdcModel *model, int input_de, size_t x, size_t y,
                            OdcPixel current, int odc_enable,
                            OdcPixelResult *result);

int odc_model_process_frame(OdcModel *model, const OdcPixel *input,
                            OdcPixel *output, int odc_enable);

#endif
