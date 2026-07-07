#include "odc_model.h"

#include <stdlib.h>
#include <string.h>

enum {
    B_RESIDUAL_LSB = 0,
    B_MEAN_LSB = 32,
    G_RESIDUAL_LSB = 40,
    G_MEAN_LSB = 72,
    R_RESIDUAL_LSB = 80,
    R_MEAN_LSB = 112
};

static uint8_t clamp_u8(int value)
{
    if (value < 0) {
        return 0;
    }
    if (value > 255) {
        return 255;
    }
    return (uint8_t)value;
}

static void set_bits(OdcCompressedBlock *block, unsigned int lsb,
                     unsigned int width, uint32_t value)
{
    unsigned int bit;

    for (bit = 0; bit < width; ++bit) {
        unsigned int position = lsb + bit;
        uint32_t mask = UINT32_C(1) << (position % 32);

        if ((value >> bit) & 1U) {
            block->word[position / 32] |= mask;
        } else {
            block->word[position / 32] &= ~mask;
        }
    }
}

static uint32_t get_bits(const OdcCompressedBlock *block, unsigned int lsb,
                         unsigned int width)
{
    uint32_t value = 0;
    unsigned int bit;

    for (bit = 0; bit < width; ++bit) {
        unsigned int position = lsb + bit;
        uint32_t source = block->word[position / 32];

        value |= ((source >> (position % 32)) & 1U) << bit;
    }
    return value;
}

static uint8_t encode_residual(int diff)
{
    if (diff < -16) {
        return 0;
    }
    if (diff < 0) {
        return 1;
    }
    if (diff < 16) {
        return 2;
    }
    return 3;
}

static int decode_residual(uint8_t residual)
{
    static const int delta[4] = {-24, -8, 8, 24};

    return delta[residual & 3U];
}

static int arithmetic_shift_right(int value, unsigned int shift)
{
    unsigned int divisor;

    if (shift == 0) {
        return value;
    }

    divisor = 1U << shift;
    if (value >= 0) {
        return value / (int)divisor;
    }

    /* Match SystemVerilog signed >>>, which rounds toward negative infinity. */
    return -(((-value) + (int)divisor - 1) / (int)divisor);
}

static uint8_t channel_value(const OdcPixel *pixel, unsigned int channel)
{
    if (channel == 0) {
        return pixel->r;
    }
    if (channel == 1) {
        return pixel->g;
    }
    return pixel->b;
}

static void set_channel(OdcPixel *pixel, unsigned int channel, uint8_t value)
{
    if (channel == 0) {
        pixel->r = value;
    } else if (channel == 1) {
        pixel->g = value;
    } else {
        pixel->b = value;
    }
}

static int pixel_diff_channel(const OdcPixel *current,
                              const OdcPixel *previous,
                              unsigned int channel)
{
    return (int)channel_value(current, channel) -
           (int)channel_value(previous, channel);
}

void odc_compress_block(const OdcPixel block[ODC_BLOCK_PIXELS],
                        OdcCompressedBlock *compressed)
{
    static const unsigned int mean_lsb[ODC_CHANNELS] = {
        R_MEAN_LSB, G_MEAN_LSB, B_MEAN_LSB
    };
    static const unsigned int residual_lsb[ODC_CHANNELS] = {
        R_RESIDUAL_LSB, G_RESIDUAL_LSB, B_RESIDUAL_LSB
    };
    unsigned int channel;

    memset(compressed, 0, sizeof(*compressed));
    for (channel = 0; channel < ODC_CHANNELS; ++channel) {
        unsigned int sum = 0;
        unsigned int pixel_index;
        uint8_t mean;

        for (pixel_index = 0; pixel_index < ODC_BLOCK_PIXELS; ++pixel_index) {
            sum += channel_value(&block[pixel_index], channel);
        }
        mean = (uint8_t)((sum + 8U) >> 4);
        set_bits(compressed, mean_lsb[channel], 8, mean);

        for (pixel_index = 0; pixel_index < ODC_BLOCK_PIXELS; ++pixel_index) {
            int diff = (int)channel_value(&block[pixel_index], channel) - mean;
            uint8_t residual = encode_residual(diff);

            set_bits(compressed, residual_lsb[channel] + pixel_index * 2U,
                     2, residual);
        }
    }
}

void odc_decompress_block(const OdcCompressedBlock *compressed,
                          OdcPixel block[ODC_BLOCK_PIXELS])
{
    static const unsigned int mean_lsb[ODC_CHANNELS] = {
        R_MEAN_LSB, G_MEAN_LSB, B_MEAN_LSB
    };
    static const unsigned int residual_lsb[ODC_CHANNELS] = {
        R_RESIDUAL_LSB, G_RESIDUAL_LSB, B_RESIDUAL_LSB
    };
    unsigned int channel;

    memset(block, 0, sizeof(OdcPixel) * ODC_BLOCK_PIXELS);
    for (channel = 0; channel < ODC_CHANNELS; ++channel) {
        int mean = (int)get_bits(compressed, mean_lsb[channel], 8);
        unsigned int pixel_index;

        for (pixel_index = 0; pixel_index < ODC_BLOCK_PIXELS; ++pixel_index) {
            uint8_t residual = (uint8_t)get_bits(
                compressed, residual_lsb[channel] + pixel_index * 2U, 2);

            set_channel(&block[pixel_index], channel,
                        clamp_u8(mean + decode_residual(residual)));
        }
    }
}

int odc_model_init(OdcModel *model, size_t width, size_t height,
                   unsigned int gain_shift)
{
    size_t block_lines;

    if (model == NULL || width == 0 || height == 0 ||
        width % ODC_BLOCK_SIZE != 0 || height % ODC_BLOCK_SIZE != 0 ||
        height > SIZE_MAX / width ||
        gain_shift >= sizeof(unsigned int) * 8U - 1U) {
        return -1;
    }

    memset(model, 0, sizeof(*model));
    model->width = width;
    model->height = height;
    model->blocks_per_line = width / ODC_BLOCK_SIZE;
    block_lines = height / ODC_BLOCK_SIZE;
    if (block_lines > SIZE_MAX / model->blocks_per_line) {
        return -1;
    }
    model->total_blocks = model->blocks_per_line * block_lines;
    if (model->total_blocks > SIZE_MAX / sizeof(*model->memory)) {
        return -1;
    }
    model->gain_shift = gain_shift;
    model->memory = calloc(model->total_blocks, sizeof(*model->memory));
    model->current_frame = malloc(width * height * sizeof(*model->current_frame));

    if (model->memory == NULL || model->current_frame == NULL) {
        free(model->memory);
        free(model->current_frame);
        memset(model, 0, sizeof(*model));
        return -1;
    }
    return 0;
}

void odc_model_reset(OdcModel *model)
{
    if (model == NULL) {
        return;
    }

    if (model->memory != NULL) {
        memset(model->memory, 0,
               model->total_blocks * sizeof(*model->memory));
    }
    if (model->current_frame != NULL) {
        memset(model->current_frame, 0,
               model->width * model->height * sizeof(*model->current_frame));
    }
    model->has_previous_frame = 0;
}

void odc_model_destroy(OdcModel *model)
{
    if (model == NULL) {
        return;
    }

    free(model->memory);
    free(model->current_frame);
    memset(model, 0, sizeof(*model));
}

int odc_model_process_pixel(OdcModel *model, int input_de, size_t x, size_t y,
                            OdcPixel current, int odc_enable,
                            OdcPixelResult *result)
{
    size_t image_index;
    size_t block_x;
    size_t block_y;
    size_t block_addr;
    size_t local_x;
    size_t local_y;
    unsigned int pixel_index;

    if (model == NULL || model->memory == NULL || model->current_frame == NULL ||
        result == NULL) {
        return -1;
    }
    memset(result, 0, sizeof(*result));
    if (!input_de) {
        return 0;
    }
    if (x >= model->width || y >= model->height) {
        return -1;
    }

    image_index = y * model->width + x;
    block_x = x / ODC_BLOCK_SIZE;
    block_y = y / ODC_BLOCK_SIZE;
    block_addr = block_y * model->blocks_per_line + block_x;
    local_x = x % ODC_BLOCK_SIZE;
    local_y = y % ODC_BLOCK_SIZE;

    model->current_frame[image_index] = current;
    result->output_de = 1;
    result->output = current;

    if (model->has_previous_frame) {
        OdcPixel previous_block[ODC_BLOCK_PIXELS];
        OdcPixel previous;
        unsigned int channel;

        odc_decompress_block(&model->memory[block_addr], previous_block);
        previous = previous_block[local_y * ODC_BLOCK_SIZE + local_x];
        result->recon_de = 1;
        result->previous_reconstructed = previous;
        result->diff_de = 1;
        result->diff_r = pixel_diff_channel(&current, &previous, 0);
        result->diff_g = pixel_diff_channel(&current, &previous, 1);
        result->diff_b = pixel_diff_channel(&current, &previous, 2);

        if (odc_enable) {
            for (channel = 0; channel < ODC_CHANNELS; ++channel) {
                int current_value = channel_value(&current, channel);
                int diff = pixel_diff_channel(&current, &previous, channel);
                int compensated = current_value +
                    arithmetic_shift_right(diff, model->gain_shift);

                set_channel(&result->output, channel, clamp_u8(compensated));
            }
        }
    }

    if (local_x == ODC_BLOCK_SIZE - 1U &&
        local_y == ODC_BLOCK_SIZE - 1U) {
        OdcPixel current_block[ODC_BLOCK_PIXELS];

        for (pixel_index = 0; pixel_index < ODC_BLOCK_PIXELS; ++pixel_index) {
            size_t block_local_y = pixel_index / ODC_BLOCK_SIZE;
            size_t block_local_x = pixel_index % ODC_BLOCK_SIZE;
            size_t block_image_index =
                (block_y * ODC_BLOCK_SIZE + block_local_y) * model->width +
                block_x * ODC_BLOCK_SIZE + block_local_x;

            current_block[pixel_index] =
                model->current_frame[block_image_index];
        }
        odc_compress_block(current_block, &result->memory_write_data);
        result->memory_write_de = 1;
        result->memory_write_address = block_addr;
        model->memory[block_addr] = result->memory_write_data;
    }

    if (x == model->width - 1U && y == model->height - 1U) {
        model->has_previous_frame = 1;
    }
    return 0;
}

int odc_model_process_frame(OdcModel *model, const OdcPixel *input,
                            OdcPixel *output, int odc_enable)
{
    size_t y;

    if (model == NULL || input == NULL || output == NULL) {
        return -1;
    }
    for (y = 0; y < model->height; ++y) {
        size_t x;

        for (x = 0; x < model->width; ++x) {
            size_t image_index = y * model->width + x;
            OdcPixelResult result;

            if (odc_model_process_pixel(model, 1, x, y, input[image_index],
                                        odc_enable, &result) != 0) {
                return -1;
            }
            output[image_index] = result.output;
        }
    }
    return 0;
}
