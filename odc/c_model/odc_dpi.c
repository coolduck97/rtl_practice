#include "odc_dpi.h"

#include "odc_model.h"

#include <stdlib.h>

typedef struct {
    OdcModel model;
} OdcDpiHandle;

void *odc_dpi_create(int width, int height, int gain_shift)
{
    OdcDpiHandle *handle;

    if (width <= 0 || height <= 0 || gain_shift < 0) {
        return NULL;
    }
    handle = malloc(sizeof(*handle));
    if (handle == NULL ||
        odc_model_init(&handle->model, (size_t)width, (size_t)height,
                       (unsigned int)gain_shift) != 0) {
        free(handle);
        return NULL;
    }
    return handle;
}

void odc_dpi_reset(void *opaque_handle)
{
    OdcDpiHandle *handle = opaque_handle;

    if (handle != NULL) {
        odc_model_reset(&handle->model);
    }
}

void odc_dpi_destroy(void *opaque_handle)
{
    OdcDpiHandle *handle = opaque_handle;

    if (handle != NULL) {
        odc_model_destroy(&handle->model);
        free(handle);
    }
}

int odc_dpi_step(void *opaque_handle, int input_de, int x, int y,
                 int current_r, int current_g, int current_b, int odc_enable,
                 int *recon_de, int *recon_r, int *recon_g, int *recon_b,
                 int *diff_de, int *diff_r, int *diff_g, int *diff_b,
                 int *memory_write_de, int *memory_write_address,
                 unsigned int *memory_word0, unsigned int *memory_word1,
                 unsigned int *memory_word2, unsigned int *memory_word3)
{
    OdcDpiHandle *handle = opaque_handle;
    OdcPixel current;
    OdcPixelResult result;

    if (handle == NULL ||
        (input_de && (x < 0 || y < 0 ||
                      current_r < 0 || current_r > 255 ||
                      current_g < 0 || current_g > 255 ||
                      current_b < 0 || current_b > 255)) ||
        recon_de == NULL || recon_r == NULL || recon_g == NULL ||
        recon_b == NULL || diff_de == NULL || diff_r == NULL ||
        diff_g == NULL || diff_b == NULL || memory_write_de == NULL ||
        memory_write_address == NULL || memory_word0 == NULL ||
        memory_word1 == NULL || memory_word2 == NULL || memory_word3 == NULL) {
        return -1;
    }

    current.r = (uint8_t)current_r;
    current.g = (uint8_t)current_g;
    current.b = (uint8_t)current_b;
    if (odc_model_process_pixel(&handle->model, input_de, (size_t)x, (size_t)y,
                                current, odc_enable, &result) != 0) {
        return -1;
    }

    *recon_de = result.recon_de;
    *recon_r = result.previous_reconstructed.r;
    *recon_g = result.previous_reconstructed.g;
    *recon_b = result.previous_reconstructed.b;
    *diff_de = result.diff_de;
    *diff_r = result.diff_r;
    *diff_g = result.diff_g;
    *diff_b = result.diff_b;
    *memory_write_de = result.memory_write_de;
    *memory_write_address = (int)result.memory_write_address;
    *memory_word0 = result.memory_write_data.word[0];
    *memory_word1 = result.memory_write_data.word[1];
    *memory_word2 = result.memory_write_data.word[2];
    *memory_word3 = result.memory_write_data.word[3];
    return 0;
}
