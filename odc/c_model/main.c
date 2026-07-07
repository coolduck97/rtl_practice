#include "odc_model.h"

#include <errno.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>

_Static_assert(sizeof(OdcPixel) == ODC_CHANNELS,
               "OdcPixel must match packed raw RGB888 data");

static int parse_size(const char *text, size_t *value, int allow_zero)
{
    char *end;
    unsigned long parsed;

    errno = 0;
    parsed = strtoul(text, &end, 0);
    if (errno != 0 || *text == '\0' || *end != '\0' ||
        (!allow_zero && parsed == 0)) {
        return -1;
    }
    *value = (size_t)parsed;
    return 0;
}

static int read_frame(FILE *file, OdcPixel *pixels, size_t pixel_count)
{
    size_t count = fread(pixels, sizeof(*pixels), pixel_count, file);

    if (count == pixel_count) {
        return 1;
    }
    if (count == 0 && feof(file)) {
        return 0;
    }
    fprintf(stderr, "ERROR: incomplete RGB888 frame\n");
    return -1;
}

static int read_ppm_token(FILE *file, char *token, size_t token_size)
{
    int character;
    size_t length = 0;

    do {
        character = fgetc(file);
        if (character == '#') {
            do {
                character = fgetc(file);
            } while (character != '\n' && character != EOF);
        }
    } while (character == ' ' || character == '\t' ||
             character == '\r' || character == '\n');

    if (character == EOF) {
        return -1;
    }
    do {
        if (length + 1 >= token_size) {
            return -1;
        }
        token[length++] = (char)character;
        character = fgetc(file);
    } while (character != EOF && character != ' ' && character != '\t' &&
             character != '\r' && character != '\n');

    token[length] = '\0';
    return 0;
}

static int read_ppm(FILE *file, OdcPixel **pixels, size_t *width,
                    size_t *height)
{
    char token[64];
    size_t pixel_count;
    OdcPixel *image;

    if (read_ppm_token(file, token, sizeof(token)) != 0 ||
        strcmp(token, "P6") != 0 ||
        read_ppm_token(file, token, sizeof(token)) != 0 ||
        parse_size(token, width, 0) != 0 ||
        read_ppm_token(file, token, sizeof(token)) != 0 ||
        parse_size(token, height, 0) != 0 ||
        read_ppm_token(file, token, sizeof(token)) != 0 ||
        strcmp(token, "255") != 0) {
        fprintf(stderr, "ERROR: invalid binary PPM (P6) header\n");
        return -1;
    }
    if (*height > SIZE_MAX / *width) {
        fprintf(stderr, "ERROR: PPM image size overflow\n");
        return -1;
    }
    pixel_count = *width * *height;
    if (pixel_count > SIZE_MAX / sizeof(*image)) {
        fprintf(stderr, "ERROR: PPM allocation size overflow\n");
        return -1;
    }

    image = malloc(pixel_count * sizeof(*image));
    if (image == NULL ||
        fread(image, sizeof(*image), pixel_count, file) != pixel_count) {
        fprintf(stderr, "ERROR: incomplete PPM RGB data\n");
        free(image);
        return -1;
    }

    *pixels = image;
    return 0;
}

static int write_ppm(const char *path, const OdcPixel *pixels,
                     size_t width, size_t height)
{
    FILE *file = fopen(path, "wb");
    size_t pixel_count = width * height;
    int write_failed;

    if (file == NULL) {
        fprintf(stderr, "ERROR: could not write %s\n", path);
        return -1;
    }
    write_failed =
        fprintf(file, "P6\n%zu %zu\n255\n", width, height) < 0 ||
        fwrite(pixels, sizeof(*pixels), pixel_count, file) != pixel_count;
    if (fclose(file) != 0) {
        write_failed = 1;
    }
    if (write_failed) {
        fprintf(stderr, "ERROR: could not write %s\n", path);
        return -1;
    }
    return 0;
}

static void reconstruct_model_frame(const OdcModel *model, OdcPixel *frame)
{
    size_t block_y;

    for (block_y = 0; block_y < model->height / ODC_BLOCK_SIZE; ++block_y) {
        size_t block_x;

        for (block_x = 0; block_x < model->blocks_per_line; ++block_x) {
            size_t block_addr = block_y * model->blocks_per_line + block_x;
            OdcPixel block[ODC_BLOCK_PIXELS];
            unsigned int pixel_index;

            odc_decompress_block(&model->memory[block_addr], block);
            for (pixel_index = 0; pixel_index < ODC_BLOCK_PIXELS;
                 ++pixel_index) {
                size_t local_y = pixel_index / ODC_BLOCK_SIZE;
                size_t local_x = pixel_index % ODC_BLOCK_SIZE;
                size_t image_index =
                    (block_y * ODC_BLOCK_SIZE + local_y) * model->width +
                    block_x * ODC_BLOCK_SIZE + local_x;

                frame[image_index] = block[pixel_index];
            }
        }
    }
}

static uint8_t visualize_diff(int current, int previous)
{
    int mapped = current - previous + 128;

    if (mapped < 0) {
        return 0;
    }
    if (mapped > 255) {
        return 255;
    }
    return (uint8_t)mapped;
}

static void create_diff_frame(const OdcPixel *current,
                              const OdcPixel *previous,
                              OdcPixel *diff_frame, size_t pixel_count,
                              int has_previous_frame)
{
    size_t index;

    for (index = 0; index < pixel_count; ++index) {
        if (!has_previous_frame) {
            diff_frame[index].r = 128;
            diff_frame[index].g = 128;
            diff_frame[index].b = 128;
            continue;
        }

        diff_frame[index].r =
            visualize_diff(current[index].r, previous[index].r);
        diff_frame[index].g =
            visualize_diff(current[index].g, previous[index].g);
        diff_frame[index].b =
            visualize_diff(current[index].b, previous[index].b);
    }
}

static int read_frame_enable(FILE *file, size_t frame_index, int *odc_enable)
{
    char line[64];
    char extra;
    int parsed;

    if (file == NULL) {
        return 0;
    }
    if (fgets(line, sizeof(line), file) == NULL ||
        sscanf(line, " %d %c", &parsed, &extra) != 1 ||
        (parsed != 0 && parsed != 1)) {
        fprintf(stderr,
                "ERROR: enable file needs 0 or 1 for frame %zu\n",
                frame_index);
        return -1;
    }
    *odc_enable = parsed;
    return 0;
}

static int paths_refer_to_same_file(const char *input_path,
                                    const char *output_path)
{
    struct stat input_stat;
    struct stat output_stat;

    if (strcmp(input_path, output_path) == 0) {
        return 1;
    }
    if (stat(input_path, &input_stat) != 0 ||
        stat(output_path, &output_stat) != 0) {
        return 0;
    }
    return input_stat.st_dev == output_stat.st_dev &&
           input_stat.st_ino == output_stat.st_ino;
}

static int make_indexed_output_path(const char *output_path, size_t frame_index,
                                    char *indexed_path, size_t path_size)
{
    const char *slash = strrchr(output_path, '/');
    const char *extension = strrchr(output_path, '.');
    size_t stem_length;
    int length;

    if (extension == NULL || (slash != NULL && extension < slash)) {
        extension = output_path + strlen(output_path);
    }
    stem_length = (size_t)(extension - output_path);
    length = snprintf(indexed_path, path_size, "%.*s_%02zu%s",
                      (int)stem_length, output_path, frame_index, extension);
    if (length < 0 || (size_t)length >= path_size) {
        fprintf(stderr, "ERROR: indexed output path is too long\n");
        return -1;
    }
    return 0;
}

static int process_ref_sequence(const char *output_path, int odc_enable,
                                unsigned int gain_shift)
{
    static const char *input_paths[] = {
        "ref/img_00.ppm",
        "ref/img_01.ppm",
        "ref/img_02.ppm",
        "ref/img_03.ppm"
    };
    static const char *reconstructed_paths[] = {
        "ref/compen_00.ppm",
        "ref/compen_01.ppm",
        "ref/compen_02.ppm",
        "ref/compen_03.ppm"
    };
    static const char *diff_paths[] = {
        "ref/diff_00.ppm",
        "ref/diff_01.ppm",
        "ref/diff_02.ppm",
        "ref/diff_03.ppm"
    };
    OdcModel model;
    OdcPixel *output = NULL;
    OdcPixel *reconstructed = NULL;
    OdcPixel *diff_frame = NULL;
    size_t expected_width = 0;
    size_t expected_height = 0;
    size_t pixel_count = 0;
    size_t frame_index;
    int model_initialized = 0;
    int status = 1;

    for (frame_index = 0;
         frame_index < sizeof(input_paths) / sizeof(input_paths[0]);
         ++frame_index) {
        char indexed_output_path[FILENAME_MAX];

        if (make_indexed_output_path(output_path, frame_index,
                                     indexed_output_path,
                                     sizeof(indexed_output_path)) != 0) {
            return 1;
        }
        if (paths_refer_to_same_file(input_paths[frame_index],
                                     indexed_output_path)) {
            fprintf(stderr,
                    "ERROR: sequence input and output must be different files\n");
            return 1;
        }
    }

    for (frame_index = 0;
         frame_index < sizeof(input_paths) / sizeof(input_paths[0]);
         ++frame_index) {
        char indexed_output_path[FILENAME_MAX];
        OdcPixel *input = NULL;
        FILE *input_file = fopen(input_paths[frame_index], "rb");
        size_t width;
        size_t height;

        if (make_indexed_output_path(output_path, frame_index,
                                     indexed_output_path,
                                     sizeof(indexed_output_path)) != 0) {
            goto cleanup;
        }
        if (input_file == NULL) {
            fprintf(stderr, "ERROR: could not open %s\n",
                    input_paths[frame_index]);
            goto cleanup;
        }
        if (read_ppm(input_file, &input, &width, &height) != 0) {
            fclose(input_file);
            goto cleanup;
        }
        fclose(input_file);

        if (frame_index == 0) {
            if (width % ODC_BLOCK_SIZE != 0 ||
                height % ODC_BLOCK_SIZE != 0) {
                fprintf(stderr,
                        "ERROR: PPM width and height must be multiples of 4\n");
                free(input);
                goto cleanup;
            }
            expected_width = width;
            expected_height = height;
            pixel_count = width * height;
            output = malloc(pixel_count * sizeof(*output));
            reconstructed = malloc(pixel_count * sizeof(*reconstructed));
            diff_frame = malloc(pixel_count * sizeof(*diff_frame));
            if (output == NULL || reconstructed == NULL || diff_frame == NULL ||
                odc_model_init(&model, width, height, gain_shift) != 0) {
                fprintf(stderr,
                        "ERROR: sequence allocation or model init failed\n");
                free(input);
                goto cleanup;
            }
            model_initialized = 1;
        } else if (width != expected_width || height != expected_height) {
            fprintf(stderr,
                    "ERROR: %s size %zux%zu does not match %zux%zu\n",
                    input_paths[frame_index], width, height,
                    expected_width, expected_height);
            free(input);
            goto cleanup;
        }

        if (model.has_previous_frame) {
            reconstruct_model_frame(&model, reconstructed);
        }
        create_diff_frame(input, reconstructed, diff_frame, pixel_count,
                          model.has_previous_frame);
        if (write_ppm(diff_paths[frame_index], diff_frame, width, height) != 0) {
            free(input);
            goto cleanup;
        }

        if (odc_model_process_frame(&model, input, output, odc_enable) != 0 ||
            write_ppm(indexed_output_path, output, width, height) != 0) {
            fprintf(stderr, "ERROR: failed to process sequence frame %zu\n",
                    frame_index);
            free(input);
            goto cleanup;
        }
        reconstruct_model_frame(&model, reconstructed);
        if (write_ppm(reconstructed_paths[frame_index], reconstructed,
                      width, height) != 0) {
            free(input);
            goto cleanup;
        }

        printf("Processed frame %zu: %s -> %s, %s, %s\n", frame_index,
               input_paths[frame_index], indexed_output_path,
               reconstructed_paths[frame_index], diff_paths[frame_index]);
        free(input);
    }

    printf("Generated 4 individual golden frames from: %s (%zux%zu)\n",
           output_path, expected_width, expected_height);
    status = 0;

cleanup:
    if (model_initialized) {
        odc_model_destroy(&model);
    }
    free(output);
    free(reconstructed);
    free(diff_frame);
    return status;
}

static int test_compressed_format(void)
{
    const uint32_t expected[4] = {
        UINT32_C(0xaaaaaaaa), UINT32_C(0xaaaaaa1e),
        UINT32_C(0xaaaa14aa), UINT32_C(0x000aaaaa)
    };
    OdcPixel block[ODC_BLOCK_PIXELS];
    OdcCompressedBlock compressed;
    unsigned int index;

    for (index = 0; index < ODC_BLOCK_PIXELS; ++index) {
        block[index].r = 10;
        block[index].g = 20;
        block[index].b = 30;
    }
    odc_compress_block(block, &compressed);
    if (memcmp(compressed.word, expected, sizeof(expected)) != 0) {
        fprintf(stderr, "SELF TEST FAIL: compressed block format\n");
        return -1;
    }
    return 0;
}

static int test_residual_boundaries(void)
{
    static const int diff[ODC_BLOCK_PIXELS] = {
        -17, -16, -1, 0, 15, 16, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    };
    static const uint8_t expected[6] = {0, 1, 1, 2, 2, 3};
    OdcPixel block[ODC_BLOCK_PIXELS];
    OdcCompressedBlock compressed;
    unsigned int index;

    for (index = 0; index < ODC_BLOCK_PIXELS; ++index) {
        block[index].r = (uint8_t)(100 + diff[index]);
        block[index].g = 100;
        block[index].b = 100;
    }
    odc_compress_block(block, &compressed);
    if (((compressed.word[3] >> 16) & UINT32_C(0xff)) != 100) {
        fprintf(stderr, "SELF TEST FAIL: residual boundary mean\n");
        return -1;
    }
    for (index = 0; index < 6; ++index) {
        uint8_t actual =
            (uint8_t)((compressed.word[2] >> (16 + index * 2)) & 3U);

        if (actual != expected[index]) {
            fprintf(stderr,
                    "SELF TEST FAIL: residual boundary index=%u "
                    "expected=%u actual=%u\n",
                    index, expected[index], actual);
            return -1;
        }
    }
    return 0;
}

static int test_decompression_saturation(void)
{
    OdcPixel low[ODC_BLOCK_PIXELS];
    OdcPixel high[ODC_BLOCK_PIXELS];
    OdcPixel reconstructed[ODC_BLOCK_PIXELS];
    OdcCompressedBlock compressed;
    unsigned int index;

    for (index = 0; index < ODC_BLOCK_PIXELS; ++index) {
        low[index].r = low[index].g = low[index].b = 0;
        high[index].r = high[index].g = high[index].b = 255;
    }
    odc_compress_block(low, &compressed);
    odc_decompress_block(&compressed, reconstructed);
    if (reconstructed[0].r != 8) {
        fprintf(stderr, "SELF TEST FAIL: low decompression result\n");
        return -1;
    }
    odc_compress_block(high, &compressed);
    odc_decompress_block(&compressed, reconstructed);
    if (reconstructed[0].r != 255) {
        fprintf(stderr, "SELF TEST FAIL: high decompression saturation\n");
        return -1;
    }
    return 0;
}

static int test_pixel_verification_api(void)
{
    OdcModel model;
    OdcPixel frame0[ODC_BLOCK_PIXELS];
    OdcPixel frame1[ODC_BLOCK_PIXELS];
    OdcPixel reconstructed[ODC_BLOCK_PIXELS];
    OdcCompressedBlock expected_compressed;
    OdcPixelResult result;
    unsigned int index;

    for (index = 0; index < ODC_BLOCK_PIXELS; ++index) {
        frame0[index].r = (uint8_t)(index * 8);
        frame0[index].g = 100;
        frame0[index].b = 200;
        frame1[index].r = (uint8_t)(frame0[index].r + 4);
        frame1[index].g = 90;
        frame1[index].b = 210;
    }
    odc_compress_block(frame0, &expected_compressed);
    odc_decompress_block(&expected_compressed, reconstructed);

    if (odc_model_init(&model, 4, 4, ODC_GAIN_SHIFT_DEFAULT) != 0) {
        fprintf(stderr, "SELF TEST FAIL: pixel API model init\n");
        return -1;
    }
    if (odc_model_process_pixel(&model, 0, 0, 0, frame0[0], 1,
                                &result) != 0 ||
        result.output_de || result.recon_de || result.diff_de ||
        result.memory_write_de) {
        fprintf(stderr, "SELF TEST FAIL: pixel API input DE gating\n");
        odc_model_destroy(&model);
        return -1;
    }

    for (index = 0; index < ODC_BLOCK_PIXELS; ++index) {
        size_t x = index % ODC_BLOCK_SIZE;
        size_t y = index / ODC_BLOCK_SIZE;

        if (odc_model_process_pixel(&model, 1, x, y, frame0[index], 1,
                                    &result) != 0 ||
            !result.output_de || result.recon_de || result.diff_de ||
            result.memory_write_de != (index == ODC_BLOCK_PIXELS - 1U)) {
            fprintf(stderr, "SELF TEST FAIL: pixel API first frame DE\n");
            odc_model_destroy(&model);
            return -1;
        }
    }
    if (result.memory_write_address != 0 ||
        memcmp(&result.memory_write_data, &expected_compressed,
               sizeof(expected_compressed)) != 0) {
        fprintf(stderr, "SELF TEST FAIL: pixel API memory write\n");
        odc_model_destroy(&model);
        return -1;
    }

    if (odc_model_process_pixel(&model, 1, 0, 0, frame1[0], 1,
                                &result) != 0 ||
        !result.recon_de || !result.diff_de || result.memory_write_de ||
        memcmp(&result.previous_reconstructed, &reconstructed[0],
               sizeof(result.previous_reconstructed)) != 0 ||
        result.diff_r != (int)frame1[0].r - reconstructed[0].r ||
        result.diff_g != (int)frame1[0].g - reconstructed[0].g ||
        result.diff_b != (int)frame1[0].b - reconstructed[0].b) {
        fprintf(stderr, "SELF TEST FAIL: pixel API recon/diff\n");
        odc_model_destroy(&model);
        return -1;
    }

    odc_model_destroy(&model);
    return 0;
}

static int run_self_test(void)
{
    OdcModel model;
    OdcPixel frame0[ODC_BLOCK_PIXELS];
    OdcPixel frame1[ODC_BLOCK_PIXELS];
    OdcPixel frame2[ODC_BLOCK_PIXELS];
    OdcPixel output[ODC_BLOCK_PIXELS];
    OdcPixel reconstructed[ODC_BLOCK_PIXELS];
    OdcCompressedBlock compressed;
    unsigned int index;

    for (index = 0; index < ODC_BLOCK_PIXELS; ++index) {
        frame0[index].r = (uint8_t)(index * 16);
        frame0[index].g = 100;
        frame0[index].b = 250;
        frame1[index].r = (uint8_t)(frame0[index].r + 4);
        frame1[index].g = 96;
        frame1[index].b = 255;
        frame2[index].r = frame1[index].r;
        frame2[index].g = frame1[index].g;
        frame2[index].b = frame1[index].b;
    }

    if (test_compressed_format() != 0 || test_residual_boundaries() != 0 ||
        test_decompression_saturation() != 0 ||
        test_pixel_verification_api() != 0) {
        return 1;
    }

    odc_compress_block(frame0, &compressed);
    odc_decompress_block(&compressed, reconstructed);
    if (compressed.word[3] >> 24 != 0) {
        fprintf(stderr, "SELF TEST FAIL: reserved bits are not zero\n");
        return 1;
    }

    if (odc_model_init(&model, 4, 4, ODC_GAIN_SHIFT_DEFAULT) != 0) {
        fprintf(stderr, "SELF TEST FAIL: model init\n");
        return 1;
    }
    if (odc_model_process_frame(&model, frame0, output, 1) != 0 ||
        memcmp(frame0, output, sizeof(frame0)) != 0) {
        fprintf(stderr, "SELF TEST FAIL: first frame bypass\n");
        odc_model_destroy(&model);
        return 1;
    }
    if (odc_model_process_frame(&model, frame1, output, 0) != 0 ||
        memcmp(frame1, output, sizeof(frame1)) != 0) {
        fprintf(stderr, "SELF TEST FAIL: ODC bypass\n");
        odc_model_destroy(&model);
        return 1;
    }
    if (odc_model_process_frame(&model, frame2, output, 1) != 0) {
        fprintf(stderr, "SELF TEST FAIL: enabled frame processing\n");
        odc_model_destroy(&model);
        return 1;
    }
    /*
     * A pixel equal to its block mean encodes residual +8. Therefore the
     * repeated constant G channel reconstructs as 104 and compensates to 94:
     * 96 + ((96 - 104) >>> 2) = 94.
     */
    if (output[0].g != 94) {
        fprintf(stderr,
                "SELF TEST FAIL: signed compensation expected=94 actual=%u\n",
                output[0].g);
        odc_model_destroy(&model);
        return 1;
    }
    if (output[0].b != 255 || output[0].r > frame2[0].r ||
        output[15].r < frame2[15].r) {
        fprintf(stderr, "SELF TEST FAIL: compensation saturation/direction\n");
        odc_model_destroy(&model);
        return 1;
    }

    odc_model_destroy(&model);
    printf("SELF TEST PASS\n");
    return 0;
}

static void print_usage(const char *program)
{
    fprintf(stderr,
            "Usage: %s <width> <height> <odc_enable> <input.rgb> "
            "<golden.rgb> [gain_shift] [enable.txt]\n"
            "       %s --ppm <input.ppm> <odc_enable> <golden.rgb> "
            "[gain_shift]\n"
            "       %s --ref-sequence <odc_enable> <golden.ppm> [gain_shift]\n"
            "       %s --self-test\n"
            "\n"
            "input.rgb contains consecutive raw RGB888 frames.\n"
            "input.ppm is one binary PPM (P6) RGB frame.\n"
            "ref-sequence creates golden_00.ppm through golden_03.ppm.\n"
            "enable.txt optionally contains one 0 or 1 line per frame.\n",
            program, program, program, program);
}

int main(int argc, char **argv)
{
    OdcModel model;
    OdcPixel *input;
    OdcPixel *output;
    FILE *input_file;
    FILE *output_file;
    FILE *enable_file = NULL;
    size_t width;
    size_t height;
    size_t pixel_count;
    size_t frame_count = 0;
    size_t gain_shift = ODC_GAIN_SHIFT_DEFAULT;
    int odc_enable;
    int read_result;
    int ppm_mode = 0;
    int status = 1;

    if (argc == 2 && strcmp(argv[1], "--self-test") == 0) {
        return run_self_test();
    }
    if (argc >= 2 && strcmp(argv[1], "--ref-sequence") == 0) {
        if ((argc != 4 && argc != 5) ||
            (strcmp(argv[2], "0") != 0 && strcmp(argv[2], "1") != 0) ||
            (argc == 5 && parse_size(argv[4], &gain_shift, 1) != 0) ||
            gain_shift > UINT_MAX) {
            print_usage(argv[0]);
            return 1;
        }
        return process_ref_sequence(argv[3], argv[2][0] == '1',
                                    (unsigned int)gain_shift);
    }
    if (argc >= 2 && strcmp(argv[1], "--ppm") == 0) {
        ppm_mode = 1;
    }
    if ((!ppm_mode && (argc < 6 || argc > 8)) ||
        (ppm_mode && (argc < 5 || argc > 6))) {
        print_usage(argv[0]);
        return 1;
    }
    if (ppm_mode) {
        if ((argc == 6 && parse_size(argv[5], &gain_shift, 1) != 0) ||
            gain_shift > UINT_MAX) {
            fprintf(stderr, "ERROR: invalid gain shift\n");
            return 1;
        }
    } else if (parse_size(argv[1], &width, 0) != 0 ||
               parse_size(argv[2], &height, 0) != 0 ||
               (argc >= 7 && parse_size(argv[6], &gain_shift, 1) != 0) ||
               gain_shift > UINT_MAX) {
        fprintf(stderr, "ERROR: invalid dimension or gain shift\n");
        return 1;
    }
    if (strcmp(argv[3], "0") != 0 && strcmp(argv[3], "1") != 0) {
        fprintf(stderr, "ERROR: odc_enable must be 0 or 1\n");
        return 1;
    }
    odc_enable = argv[3][0] == '1';

    if (ppm_mode) {
        input_file = fopen(argv[2], "rb");
        if (input_file == NULL) {
            fprintf(stderr, "ERROR: could not open PPM input file\n");
            return 1;
        }
        if (read_ppm(input_file, &input, &width, &height) != 0) {
            fclose(input_file);
            return 1;
        }
        fclose(input_file);
        if (width % ODC_BLOCK_SIZE != 0 || height % ODC_BLOCK_SIZE != 0) {
            fprintf(stderr, "ERROR: PPM width and height must be multiples of 4\n");
            free(input);
            return 1;
        }
        pixel_count = width * height;
        output = malloc(pixel_count * sizeof(*output));
        if (output == NULL ||
            odc_model_init(&model, width, height,
                           (unsigned int)gain_shift) != 0) {
            fprintf(stderr, "ERROR: allocation or model initialization failed\n");
            free(input);
            free(output);
            return 1;
        }
        if (paths_refer_to_same_file(argv[2], argv[4])) {
            fprintf(stderr, "ERROR: input and output must be different files\n");
            goto cleanup;
        }
        output_file = fopen(argv[4], "wb");
        if (output_file == NULL ||
            odc_model_process_frame(&model, input, output, odc_enable) != 0 ||
            fwrite(output, sizeof(*output), pixel_count, output_file) !=
                pixel_count) {
            fprintf(stderr, "ERROR: PPM frame processing or output write failed\n");
            if (output_file != NULL) {
                fclose(output_file);
            }
            goto cleanup;
        }
        fclose(output_file);
        printf("Loaded PPM %zux%zu into RGB array and generated 1 golden frame\n",
               width, height);
        status = 0;
        goto cleanup;
    }

    if (height > SIZE_MAX / width) {
        fprintf(stderr, "ERROR: image size overflow\n");
        return 1;
    }
    pixel_count = width * height;
    if (pixel_count > SIZE_MAX / sizeof(*input)) {
        fprintf(stderr, "ERROR: image allocation size overflow\n");
        return 1;
    }
    input = malloc(pixel_count * sizeof(*input));
    output = malloc(pixel_count * sizeof(*output));
    if (input == NULL || output == NULL ||
        odc_model_init(&model, width, height, (unsigned int)gain_shift) != 0) {
        fprintf(stderr, "ERROR: allocation or model initialization failed\n");
        free(input);
        free(output);
        return 1;
    }

    if (paths_refer_to_same_file(argv[4], argv[5])) {
        fprintf(stderr, "ERROR: input and output must be different files\n");
        goto cleanup;
    }
    if (argc == 8 && paths_refer_to_same_file(argv[7], argv[5])) {
        fprintf(stderr, "ERROR: enable and output must be different files\n");
        goto cleanup;
    }

    input_file = fopen(argv[4], "rb");
    output_file = fopen(argv[5], "wb");
    if (argc == 8) {
        enable_file = fopen(argv[7], "r");
    }
    if (input_file == NULL || output_file == NULL ||
        (argc == 8 && enable_file == NULL)) {
        fprintf(stderr, "ERROR: could not open input, output, or enable file\n");
        if (input_file != NULL) {
            fclose(input_file);
        }
        if (output_file != NULL) {
            fclose(output_file);
        }
        if (enable_file != NULL) {
            fclose(enable_file);
        }
        goto cleanup;
    }

    while ((read_result = read_frame(input_file, input, pixel_count)) == 1) {
        if (read_frame_enable(enable_file, frame_count, &odc_enable) != 0) {
            goto close_files;
        }
        if (odc_model_process_frame(&model, input, output, odc_enable) != 0 ||
            fwrite(output, sizeof(*output), pixel_count, output_file) !=
                pixel_count) {
            fprintf(stderr, "ERROR: frame processing or output write failed\n");
            goto close_files;
        }
        ++frame_count;
    }
    if (read_result < 0 || ferror(output_file)) {
        goto close_files;
    }

    printf("Generated %zu golden frame(s)\n", frame_count);
    status = 0;

close_files:
    fclose(input_file);
    fclose(output_file);
    if (enable_file != NULL) {
        fclose(enable_file);
    }
cleanup:
    odc_model_destroy(&model);
    free(input);
    free(output);
    return status;
}
