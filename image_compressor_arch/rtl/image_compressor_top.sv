module image_compressor_top #(
    parameter int IMG_WIDTH   = 16,
    parameter int IMG_HEIGHT  = 16,
    parameter int PIXEL_WIDTH = 8
) (
    input  logic                   clk,
    input  logic                   rst_n,

    input  logic                   in_valid,
    output logic                   in_ready,
    input  logic [PIXEL_WIDTH-1:0] in_pixel,
    input  logic                   in_frame_start,
    input  logic                   in_frame_end,

    output logic                   out_valid,
    input  logic                   out_ready,
    output logic [PIXEL_WIDTH-1:0] out_data,
    output logic                   out_frame_start,
    output logic                   out_frame_end
);

    localparam int BLOCK_WIDTH  = IMG_WIDTH / 2;
    localparam int BLOCK_HEIGHT = IMG_HEIGHT / 2;
    localparam int X_COUNT_W    = (IMG_WIDTH <= 1) ? 1 : $clog2(IMG_WIDTH);
    localparam int Y_COUNT_W    = (IMG_HEIGHT <= 1) ? 1 : $clog2(IMG_HEIGHT);
    localparam int BX_COUNT_W   = (BLOCK_WIDTH <= 1) ? 1 : $clog2(BLOCK_WIDTH);
    localparam int BY_COUNT_W   = (BLOCK_HEIGHT <= 1) ? 1 : $clog2(BLOCK_HEIGHT);
    localparam int SUM_WIDTH    = PIXEL_WIDTH + 2;

    typedef enum logic [2:0] {
        IDLE,
        COLLECT_BLOCK,
        COMPUTE_AVG,
        OUTPUT_BLOCK,
        FRAME_DONE
    } state_t;

    state_t state;

    logic [X_COUNT_W-1:0]  x_count;
    logic [Y_COUNT_W-1:0]  y_count;
    logic [BX_COUNT_W-1:0] block_x_count;
    logic [BY_COUNT_W-1:0] block_y_count;

    logic [PIXEL_WIDTH-1:0] p00_reg;
    logic [PIXEL_WIDTH-1:0] p01_reg;
    logic [PIXEL_WIDTH-1:0] p10_reg;
    logic [PIXEL_WIDTH-1:0] p11_reg;
    logic [SUM_WIDTH-1:0]   sum_reg;
    logic [PIXEL_WIDTH-1:0] avg_reg;

    logic first_block_reg;
    logic last_block_reg;
    logic block_ready_reg;

    logic [PIXEL_WIDTH-1:0] line_buffer [0:IMG_WIDTH-1];

    logic input_fire;
    logic output_fire;
    logic lower_row;
    logic odd_column;
    logic block_complete_pixel;
    logic last_input_pixel;
    logic last_output_block;
    logic [SUM_WIDTH-1:0] sum_wire;

    assign in_ready = (state == IDLE) || (state == COLLECT_BLOCK);

    assign out_valid       = (state == OUTPUT_BLOCK);
    assign out_data        = avg_reg;
    assign out_frame_start = (state == OUTPUT_BLOCK) && first_block_reg;
    assign out_frame_end   = (state == OUTPUT_BLOCK) && last_block_reg;

    assign input_fire  = in_valid && in_ready;
    assign output_fire = out_valid && out_ready;

    assign lower_row            = y_count[0];
    assign odd_column           = x_count[0];
    assign block_complete_pixel = input_fire && lower_row && odd_column;
    assign last_input_pixel     = (x_count == IMG_WIDTH-1) && (y_count == IMG_HEIGHT-1);
    assign last_output_block    = (block_x_count == BLOCK_WIDTH-1) &&
                                  (block_y_count == BLOCK_HEIGHT-1);

    assign sum_wire = {{2{1'b0}}, p00_reg} +
                      {{2{1'b0}}, p01_reg} +
                      {{2{1'b0}}, p10_reg} +
                      {{2{1'b0}}, p11_reg};

    initial begin
        if (PIXEL_WIDTH != 8) begin
            $error("PIXEL_WIDTH must be 8 for the first version.");
        end
        if ((IMG_WIDTH % 2) != 0 || (IMG_HEIGHT % 2) != 0) begin
            $error("IMG_WIDTH and IMG_HEIGHT must be even.");
        end
        if (IMG_WIDTH < 2 || IMG_HEIGHT < 2) begin
            $error("IMG_WIDTH and IMG_HEIGHT must be at least 2.");
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state           <= IDLE;
            x_count         <= '0;
            y_count         <= '0;
            block_x_count   <= '0;
            block_y_count   <= '0;
            p00_reg         <= '0;
            p01_reg         <= '0;
            p10_reg         <= '0;
            p11_reg         <= '0;
            sum_reg         <= '0;
            avg_reg         <= '0;
            first_block_reg <= 1'b0;
            last_block_reg  <= 1'b0;
            block_ready_reg <= 1'b0;
        end else begin
            case (state)
                IDLE: begin
                    x_count         <= '0;
                    y_count         <= '0;
                    block_x_count   <= '0;
                    block_y_count   <= '0;
                    first_block_reg <= 1'b0;
                    last_block_reg  <= 1'b0;
                    block_ready_reg <= 1'b0;

                    if (input_fire && in_frame_start) begin
                        line_buffer[0] <= in_pixel;
                        if (IMG_WIDTH == 1) begin
                            x_count <= '0;
                            y_count <= y_count + 1'b1;
                        end else begin
                            x_count <= 1;
                        end
                        state <= COLLECT_BLOCK;
                    end
                end

                COLLECT_BLOCK: begin
                    if (input_fire) begin
                        if (!lower_row) begin
                            line_buffer[x_count] <= in_pixel;
                        end else if (!odd_column) begin
                            p00_reg <= line_buffer[x_count];
                            p10_reg <= in_pixel;
                        end else begin
                            p01_reg         <= line_buffer[x_count];
                            p11_reg         <= in_pixel;
                            first_block_reg <= (block_x_count == '0) && (block_y_count == '0);
                            last_block_reg  <= last_output_block;
                            block_ready_reg <= 1'b1;
                        end

                        if (x_count == IMG_WIDTH-1) begin
                            x_count <= '0;
                            if (y_count != IMG_HEIGHT-1) begin
                                y_count <= y_count + 1'b1;
                            end
                        end else begin
                            x_count <= x_count + 1'b1;
                        end

                        if (block_complete_pixel) begin
                            state <= COMPUTE_AVG;
                        end
                    end
                end

                COMPUTE_AVG: begin
                    sum_reg         <= sum_wire;
                    avg_reg         <= sum_wire[SUM_WIDTH-1:2];
                    block_ready_reg <= 1'b0;
                    state           <= OUTPUT_BLOCK;
                end

                OUTPUT_BLOCK: begin
                    if (output_fire) begin
                        first_block_reg <= 1'b0;

                        if (last_block_reg) begin
                            state <= FRAME_DONE;
                        end else begin
                            if (block_x_count == BLOCK_WIDTH-1) begin
                                block_x_count <= '0;
                                block_y_count <= block_y_count + 1'b1;
                            end else begin
                                block_x_count <= block_x_count + 1'b1;
                            end
                            state <= COLLECT_BLOCK;
                        end
                    end
                end

                FRAME_DONE: begin
                    x_count         <= '0;
                    y_count         <= '0;
                    block_x_count   <= '0;
                    block_y_count   <= '0;
                    first_block_reg <= 1'b0;
                    last_block_reg  <= 1'b0;
                    block_ready_reg <= 1'b0;
                    state           <= IDLE;
                end

                default: begin
                    state <= IDLE;
                end
            endcase
        end
    end

endmodule
