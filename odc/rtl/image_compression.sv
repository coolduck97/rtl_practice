module image_compression #(
    parameter int PIXEL_WIDTH = 8,
    parameter int BLOCK_SIZE = 4,
    parameter int SRAM_DATA_WIDTH = 128
) (
    input  logic                                                i_de,
    input  logic [BLOCK_SIZE*BLOCK_SIZE*3*PIXEL_WIDTH-1:0] i_block,
    output logic                                                o_de,
    output logic [SRAM_DATA_WIDTH-1:0]                      o_compressed
);
    localparam int BLOCK_PIXELS = BLOCK_SIZE * BLOCK_SIZE;

    integer channel;
    integer pixel_index;
    integer sum;
    integer mean;
    integer value;
    integer diff;
    integer residual;
    integer mean_lsb;
    integer residual_lsb;

    always_comb begin
        o_de = i_de;
        o_compressed = '0;

        for (channel = 0; channel < 3; channel = channel + 1) begin
            sum = 0;
            for (pixel_index = 0; pixel_index < BLOCK_PIXELS;
                 pixel_index = pixel_index + 1) begin
                value = i_block[pixel_index*3*PIXEL_WIDTH +
                                (2-channel)*PIXEL_WIDTH +: PIXEL_WIDTH];
                sum = sum + value;
            end

            mean = (sum + 8) >> 4;
            case (channel)
                0: begin mean_lsb = 112; residual_lsb = 80; end
                1: begin mean_lsb = 72;  residual_lsb = 40; end
                default: begin mean_lsb = 32; residual_lsb = 0; end
            endcase
            o_compressed[mean_lsb +: PIXEL_WIDTH] = mean[PIXEL_WIDTH-1:0];

            for (pixel_index = 0; pixel_index < BLOCK_PIXELS;
                 pixel_index = pixel_index + 1) begin
                value = i_block[pixel_index*3*PIXEL_WIDTH +
                                (2-channel)*PIXEL_WIDTH +: PIXEL_WIDTH];
                diff = value - mean;
                if (diff < -16)
                    residual = 0;
                else if (diff < 0)
                    residual = 1;
                else if (diff < 16)
                    residual = 2;
                else
                    residual = 3;
                o_compressed[residual_lsb + pixel_index*2 +: 2] =
                    residual[1:0];
            end
        end
    end
endmodule
