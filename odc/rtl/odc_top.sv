module odc_top #(
    parameter int IMG_WIDTH = 32,
    parameter int IMG_HEIGHT = 32,
    parameter int PIXEL_WIDTH = 8,
    parameter int BLOCK_SIZE = 4,
    parameter int SRAM_DATA_WIDTH = 128,
    parameter int ODC_GAIN_SHIFT = 2,
    parameter int MEMORY_ADDR_WIDTH =
        (((IMG_WIDTH/BLOCK_SIZE)*(IMG_HEIGHT/BLOCK_SIZE)) <= 1) ? 1 :
        $clog2((IMG_WIDTH/BLOCK_SIZE)*(IMG_HEIGHT/BLOCK_SIZE))
) (
    input  logic                       clk,
    input  logic                       reset_n,
    input  logic                       i_odc_en,
    input  logic                       i_vsync,
    input  logic                       i_hsync,
    input  logic                       i_de,
    input  logic [PIXEL_WIDTH-1:0]     i_rdata,
    input  logic [PIXEL_WIDTH-1:0]     i_gdata,
    input  logic [PIXEL_WIDTH-1:0]     i_bdata,
    output logic                       o_vsync,
    output logic                       o_hsync,
    output logic                       o_de,
    output logic [PIXEL_WIDTH-1:0]     o_rdata,
    output logic [PIXEL_WIDTH-1:0]     o_gdata,
    output logic [PIXEL_WIDTH-1:0]     o_bdata
);
    localparam int BLOCK_PIXELS = BLOCK_SIZE * BLOCK_SIZE;
    localparam int BLOCKS_PER_LINE = IMG_WIDTH / BLOCK_SIZE;
    localparam int TOTAL_BLOCKS =
        (IMG_WIDTH / BLOCK_SIZE) * (IMG_HEIGHT / BLOCK_SIZE);
    localparam int X_WIDTH = (IMG_WIDTH <= 1) ? 1 : $clog2(IMG_WIDTH);
    localparam int Y_WIDTH = (IMG_HEIGHT <= 1) ? 1 : $clog2(IMG_HEIGHT);
    localparam int PIXEL_INDEX_WIDTH = $clog2(BLOCK_PIXELS);
    localparam int BLOCK_BUFFER_PIXELS = BLOCKS_PER_LINE * BLOCK_PIXELS;

    logic [X_WIDTH-1:0] pixel_x;
    logic [Y_WIDTH-1:0] pixel_y;
    logic has_previous_frame;

    logic [3*PIXEL_WIDTH-1:0] current_block_buffer
        [0:BLOCK_BUFFER_PIXELS-1];
    logic [BLOCK_PIXELS*3*PIXEL_WIDTH-1:0] current_block;
    logic [SRAM_DATA_WIDTH-1:0] compressed_current_block;
    logic compression_de_comb;

    logic [MEMORY_ADDR_WIDTH-1:0] input_block_addr;
    logic [PIXEL_INDEX_WIDTH-1:0] input_pixel_index;
    logic block_segment_start;
    logic block_complete;
    logic memory_read_request;
    logic memory_write_request;
    logic memory_write_commit;
    logic memory_en;
    logic memory_we;
    logic [MEMORY_ADDR_WIDTH-1:0] memory_addr;
    logic [SRAM_DATA_WIDTH-1:0] memory_rdata;

    logic stage_vsync;
    logic stage_hsync;
    logic stage_de;
    logic stage_odc_en;
    logic stage_has_previous;
    logic [PIXEL_INDEX_WIDTH-1:0] stage_pixel_index;
    logic [PIXEL_WIDTH-1:0] stage_rdata;
    logic [PIXEL_WIDTH-1:0] stage_gdata;
    logic [PIXEL_WIDTH-1:0] stage_bdata;

    logic recon_de_comb;
    logic [PIXEL_WIDTH-1:0] recon_r_comb;
    logic [PIXEL_WIDTH-1:0] recon_g_comb;
    logic [PIXEL_WIDTH-1:0] recon_b_comb;
    logic compensation_de_comb;
    logic diff_de_comb;
    logic signed [9:0] diff_r_comb;
    logic signed [9:0] diff_g_comb;
    logic signed [9:0] diff_b_comb;
    logic [PIXEL_WIDTH-1:0] compensated_r_comb;
    logic [PIXEL_WIDTH-1:0] compensated_g_comb;
    logic [PIXEL_WIDTH-1:0] compensated_b_comb;

`ifndef SYNTHESIS
    /* Verification-only probes. Testbenches access these hierarchically. */
    logic verify_recon_de;
    logic [PIXEL_WIDTH-1:0] verify_recon_r;
    logic [PIXEL_WIDTH-1:0] verify_recon_g;
    logic [PIXEL_WIDTH-1:0] verify_recon_b;
    logic verify_diff_de;
    logic signed [9:0] verify_diff_r;
    logic signed [9:0] verify_diff_g;
    logic signed [9:0] verify_diff_b;
    logic verify_memory_write_de;
    logic [MEMORY_ADDR_WIDTH-1:0] verify_memory_write_address;
    logic [SRAM_DATA_WIDTH-1:0] verify_memory_write_data;
`endif

    integer block_pixel;
    integer source_index;

`ifndef SYNTHESIS
    initial begin
        if (BLOCK_SIZE != 4)
            $error("odc_top currently requires BLOCK_SIZE=4");
        if ((IMG_WIDTH % BLOCK_SIZE) != 0 ||
            (IMG_HEIGHT % BLOCK_SIZE) != 0)
            $error("IMG_WIDTH and IMG_HEIGHT must be multiples of BLOCK_SIZE");
        if (PIXEL_WIDTH != 8 || SRAM_DATA_WIDTH != 128)
            $error("odc_top currently requires RGB888 and 128-bit memory");
    end
`endif

    always_comb begin
        input_block_addr = (pixel_y / BLOCK_SIZE) * BLOCKS_PER_LINE +
                           (pixel_x / BLOCK_SIZE);
        input_pixel_index =
            (pixel_y % BLOCK_SIZE) * BLOCK_SIZE + (pixel_x % BLOCK_SIZE);
        block_segment_start = i_de && ((pixel_x % BLOCK_SIZE) == 0);
        block_complete = i_de &&
                         ((pixel_x % BLOCK_SIZE) == BLOCK_SIZE-1) &&
                         ((pixel_y % BLOCK_SIZE) == BLOCK_SIZE-1);

        current_block = '0;
        for (block_pixel = 0; block_pixel < BLOCK_PIXELS;
             block_pixel = block_pixel + 1) begin
            source_index = (pixel_x / BLOCK_SIZE) * BLOCK_PIXELS +
                           block_pixel;
            current_block[block_pixel*3*PIXEL_WIDTH +: 3*PIXEL_WIDTH] =
                current_block_buffer[source_index];
        end
        if (i_de)
            current_block[input_pixel_index*3*PIXEL_WIDTH +:
                          3*PIXEL_WIDTH] = {i_rdata, i_gdata, i_bdata};

        memory_read_request =
            block_segment_start && has_previous_frame;
        memory_write_request = compression_de_comb;
        memory_write_commit = memory_write_request && !memory_read_request;
        memory_en = memory_read_request || memory_write_request;
        memory_we = memory_write_commit;
        memory_addr = input_block_addr;
    end

    memory_wrapper #(
        .DATA_WIDTH(SRAM_DATA_WIDTH),
        .DEPTH(TOTAL_BLOCKS),
        .ADDR_WIDTH(MEMORY_ADDR_WIDTH)
    ) u_memory_wrapper (
        .clk(clk),
        .i_en(memory_en),
        .i_we(memory_we),
        .i_addr(memory_addr),
        .i_wdata(compressed_current_block),
        .o_rdata(memory_rdata)
    );

    image_compression #(
        .PIXEL_WIDTH(PIXEL_WIDTH),
        .BLOCK_SIZE(BLOCK_SIZE),
        .SRAM_DATA_WIDTH(SRAM_DATA_WIDTH)
    ) u_image_compression (
        .i_de(block_complete),
        .i_block(current_block),
        .o_de(compression_de_comb),
        .o_compressed(compressed_current_block)
    );

    image_decompression #(
        .PIXEL_WIDTH(PIXEL_WIDTH),
        .SRAM_DATA_WIDTH(SRAM_DATA_WIDTH)
    ) u_image_decompression (
        .i_de(stage_de && stage_has_previous),
        .i_compressed(memory_rdata),
        .i_pixel_index(stage_pixel_index),
        .o_de(recon_de_comb),
        .o_rdata(recon_r_comb),
        .o_gdata(recon_g_comb),
        .o_bdata(recon_b_comb)
    );

    image_compensation #(
        .PIXEL_WIDTH(PIXEL_WIDTH),
        .ODC_GAIN_SHIFT(ODC_GAIN_SHIFT)
    ) u_image_compensation (
        .i_de(stage_de),
        .i_odc_en(stage_odc_en),
        .i_has_previous(stage_has_previous),
        .i_current_r(stage_rdata),
        .i_current_g(stage_gdata),
        .i_current_b(stage_bdata),
        .i_previous_r(recon_r_comb),
        .i_previous_g(recon_g_comb),
        .i_previous_b(recon_b_comb),
        .o_de(compensation_de_comb),
        .o_diff_de(diff_de_comb),
        .o_diff_r(diff_r_comb),
        .o_diff_g(diff_g_comb),
        .o_diff_b(diff_b_comb),
        .o_rdata(compensated_r_comb),
        .o_gdata(compensated_g_comb),
        .o_bdata(compensated_b_comb)
    );

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            pixel_x <= '0;
            pixel_y <= '0;
            has_previous_frame <= 1'b0;
            stage_vsync <= 1'b0;
            stage_hsync <= 1'b0;
            stage_de <= 1'b0;
            stage_odc_en <= 1'b0;
            stage_has_previous <= 1'b0;
            stage_pixel_index <= '0;
            stage_rdata <= '0;
            stage_gdata <= '0;
            stage_bdata <= '0;
            o_vsync <= 1'b0;
            o_hsync <= 1'b0;
            o_de <= 1'b0;
            o_rdata <= '0;
            o_gdata <= '0;
            o_bdata <= '0;
`ifndef SYNTHESIS
            verify_recon_de <= 1'b0;
            verify_recon_r <= '0;
            verify_recon_g <= '0;
            verify_recon_b <= '0;
            verify_diff_de <= 1'b0;
            verify_diff_r <= '0;
            verify_diff_g <= '0;
            verify_diff_b <= '0;
            verify_memory_write_de <= 1'b0;
            verify_memory_write_address <= '0;
            verify_memory_write_data <= '0;
`endif
        end else begin
            stage_vsync <= i_vsync;
            stage_hsync <= i_hsync;
            stage_de <= i_de;
            stage_odc_en <= i_odc_en;
            stage_has_previous <= has_previous_frame;
            stage_pixel_index <= input_pixel_index;
            stage_rdata <= i_rdata;
            stage_gdata <= i_gdata;
            stage_bdata <= i_bdata;

            o_vsync <= stage_vsync;
            o_hsync <= stage_hsync;
            o_de <= compensation_de_comb;
            o_rdata <= compensated_r_comb;
            o_gdata <= compensated_g_comb;
            o_bdata <= compensated_b_comb;
`ifndef SYNTHESIS
            verify_recon_de <= recon_de_comb;
            verify_recon_r <= recon_r_comb;
            verify_recon_g <= recon_g_comb;
            verify_recon_b <= recon_b_comb;
            verify_diff_de <= diff_de_comb;
            verify_diff_r <= diff_r_comb;
            verify_diff_g <= diff_g_comb;
            verify_diff_b <= diff_b_comb;
            verify_memory_write_de <= memory_write_commit;
            verify_memory_write_address <= input_block_addr;
            verify_memory_write_data <= compressed_current_block;
`endif

            if (i_de) begin
                current_block_buffer[
                    (pixel_x / BLOCK_SIZE) * BLOCK_PIXELS +
                    input_pixel_index
                ] <= {i_rdata, i_gdata, i_bdata};

                if (pixel_x == IMG_WIDTH-1) begin
                    pixel_x <= '0;
                    if (pixel_y == IMG_HEIGHT-1) begin
                        pixel_y <= '0;
                        has_previous_frame <= 1'b1;
                    end else begin
                        pixel_y <= pixel_y + 1'b1;
                    end
                end else begin
                    pixel_x <= pixel_x + 1'b1;
                end
            end
        end
    end

`ifndef SYNTHESIS
    always_ff @(posedge clk) begin
        if (reset_n && memory_read_request && memory_write_request)
            $error("single-port SRAM read/write request conflict");
    end
`endif
endmodule
