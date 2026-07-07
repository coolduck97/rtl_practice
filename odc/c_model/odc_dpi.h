#ifndef ODC_DPI_H
#define ODC_DPI_H

#ifdef __cplusplus
extern "C" {
#endif

void *odc_dpi_create(int width, int height, int gain_shift);
void odc_dpi_reset(void *handle);
void odc_dpi_destroy(void *handle);

/*
 * Call on every RTL input cycle. Compare each result only when both the C
 * model result DE and the corresponding RTL module DE are asserted.
 */
int odc_dpi_step(void *handle, int input_de, int x, int y,
                 int current_r, int current_g, int current_b, int odc_enable,
                 int *recon_de, int *recon_r, int *recon_g, int *recon_b,
                 int *diff_de, int *diff_r, int *diff_g, int *diff_b,
                 int *memory_write_de, int *memory_write_address,
                 unsigned int *memory_word0, unsigned int *memory_word1,
                 unsigned int *memory_word2, unsigned int *memory_word3);

#ifdef __cplusplus
}
#endif

#endif
