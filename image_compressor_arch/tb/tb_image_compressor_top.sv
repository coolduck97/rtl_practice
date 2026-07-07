`timescale 1ns/1ps

module tb_image_compressor_top;

    localparam int IMG_WIDTH   = 4;
    localparam int IMG_HEIGHT  = 4;
    localparam int PIXEL_WIDTH = 8;
    localparam int NUM_PIXELS  = IMG_WIDTH * IMG_HEIGHT;
    localparam int NUM_BLOCKS  = (IMG_WIDTH / 2) * (IMG_HEIGHT / 2);

    logic                   clk;
    logic                   rst_n;
    logic                   in_valid;
    logic                   in_ready;
    logic [PIXEL_WIDTH-1:0] in_pixel;
    logic                   in_frame_start;
    logic                   in_frame_end;
    logic                   out_valid;
    logic                   out_ready;
    logic [PIXEL_WIDTH-1:0] out_data;
    logic                   out_frame_start;
    logic                   out_frame_end;

    logic [PIXEL_WIDTH-1:0] image    [0:NUM_PIXELS-1];
    logic [PIXEL_WIDTH-1:0] expected [0:NUM_BLOCKS-1];
    logic [PIXEL_WIDTH-1:0] observed [0:NUM_BLOCKS-1];

    int observed_count;
    int errors;
    int output_backpressure_en;
    int out_ready_cycle;

    image_compressor_top #(
        .IMG_WIDTH(IMG_WIDTH),
        .IMG_HEIGHT(IMG_HEIGHT),
        .PIXEL_WIDTH(PIXEL_WIDTH)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .in_valid(in_valid),
        .in_ready(in_ready),
        .in_pixel(in_pixel),
        .in_frame_start(in_frame_start),
        .in_frame_end(in_frame_end),
        .out_valid(out_valid),
        .out_ready(out_ready),
        .out_data(out_data),
        .out_frame_start(out_frame_start),
        .out_frame_end(out_frame_end)
    );

    initial begin
        $dumpfile("waves/image_compressor_4x4.vcd");
        $dumpvars(0, tb_image_compressor_top);
    end

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    task automatic apply_reset;
        begin
            rst_n          = 1'b0;
            in_valid       = 1'b0;
            in_pixel       = '0;
            in_frame_start = 1'b0;
            in_frame_end   = 1'b0;
            out_ready      = 1'b1;
            observed_count = 0;
            out_ready_cycle = 0;
            repeat (4) @(posedge clk);
            rst_n = 1'b1;
            repeat (2) @(posedge clk);
        end
    endtask

    task automatic load_known_4x4;
        begin
            image[0]  = 8'd10; image[1]  = 8'd20; image[2]  = 8'd30; image[3]  = 8'd40;
            image[4]  = 8'd50; image[5]  = 8'd60; image[6]  = 8'd70; image[7]  = 8'd80;
            image[8]  = 8'd11; image[9]  = 8'd21; image[10] = 8'd31; image[11] = 8'd41;
            image[12] = 8'd51; image[13] = 8'd61; image[14] = 8'd71; image[15] = 8'd81;
        end
    endtask

    task automatic load_generated_4x4;
        int i;
        begin
            for (i = 0; i < NUM_PIXELS; i++) begin
                image[i] = (i * 17 + 3) & 8'hff;
            end
        end
    endtask

    task automatic build_expected;
        int bx;
        int by;
        int idx;
        int base;
        int sum;
        begin
            idx = 0;
            for (by = 0; by < IMG_HEIGHT; by += 2) begin
                for (bx = 0; bx < IMG_WIDTH; bx += 2) begin
                    base = by * IMG_WIDTH + bx;
                    sum = image[base] +
                          image[base + 1] +
                          image[base + IMG_WIDTH] +
                          image[base + IMG_WIDTH + 1];
                    expected[idx] = sum >> 2;
                    idx++;
                end
            end
        end
    endtask

    task automatic drive_pixel(
        input logic [PIXEL_WIDTH-1:0] pixel,
        input logic                   frame_start,
        input logic                   frame_end,
        input int                     stall_cycles
    );
        int s;
        begin
            for (s = 0; s < stall_cycles; s++) begin
                in_valid       <= 1'b0;
                in_frame_start <= 1'b0;
                in_frame_end   <= 1'b0;
                @(posedge clk);
            end

            in_pixel       <= pixel;
            in_frame_start <= frame_start;
            in_frame_end   <= frame_end;
            in_valid       <= 1'b1;

            do begin
                @(posedge clk);
            end while (!in_ready);

            in_valid       <= 1'b0;
            in_frame_start <= 1'b0;
            in_frame_end   <= 1'b0;
            in_pixel       <= '0;
        end
    endtask

    task automatic drive_frame(input int input_stalls, input int frame_end_mode);
        int i;
        int stall_cycles;
        logic frame_end_bit;
        begin
            for (i = 0; i < NUM_PIXELS; i++) begin
                stall_cycles = (input_stalls && ((i % 5) == 2)) ? 2 : 0;
                frame_end_bit = 1'b0;
                case (frame_end_mode)
                    0: frame_end_bit = (i == NUM_PIXELS-1);
                    1: frame_end_bit = (i == NUM_PIXELS/2);
                    2: frame_end_bit = 1'b0;
                    default: frame_end_bit = (i == NUM_PIXELS-1);
                endcase
                drive_pixel(image[i], (i == 0), frame_end_bit, stall_cycles);
            end
        end
    endtask

    task automatic wait_for_outputs;
        int timeout;
        begin
            timeout = 0;
            while (observed_count < NUM_BLOCKS && timeout < 1000) begin
                @(posedge clk);
                timeout++;
            end
            if (timeout >= 1000) begin
                $display("ERROR: timed out waiting for output blocks");
                errors++;
            end
            repeat (3) @(posedge clk);
        end
    endtask

    task automatic compare_outputs(input string test_name);
        int i;
        begin
            if (observed_count != NUM_BLOCKS) begin
                $display("ERROR %s: expected %0d blocks, observed %0d",
                         test_name, NUM_BLOCKS, observed_count);
                errors++;
            end

            for (i = 0; i < NUM_BLOCKS; i++) begin
                if (observed[i] !== expected[i]) begin
                    $display("ERROR %s: block %0d expected %0d observed %0d",
                             test_name, i, expected[i], observed[i]);
                    errors++;
                end
            end
        end
    endtask

    task automatic run_test(
        input string test_name,
        input int    use_generated_image,
        input int    input_stalls,
        input int    output_backpressure,
        input int    frame_end_mode
    );
        begin
            $display("Running %s", test_name);
            apply_reset();
            if (use_generated_image) begin
                load_generated_4x4();
            end else begin
                load_known_4x4();
            end
            build_expected();
            observed_count = 0;
            output_backpressure_en = output_backpressure;

            drive_frame(input_stalls, frame_end_mode);
            wait_for_outputs();
            output_backpressure_en = 0;
            out_ready <= 1'b1;
            compare_outputs(test_name);
        end
    endtask

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            out_ready       <= 1'b1;
            out_ready_cycle <= 0;
        end else if (output_backpressure_en && out_valid && ((out_ready_cycle % 3) == 0)) begin
            out_ready       <= 1'b0;
            out_ready_cycle <= out_ready_cycle + 1;
        end else begin
            out_ready       <= 1'b1;
            out_ready_cycle <= out_ready_cycle + 1;
        end
    end

    always @(posedge clk) begin
        if (rst_n && out_valid && out_ready) begin
            if (observed_count < NUM_BLOCKS) begin
                observed[observed_count] <= out_data;
            end

            if ((observed_count == 0) && !out_frame_start) begin
                $display("ERROR: missing out_frame_start on first block");
                errors++;
            end
            if ((observed_count != 0) && out_frame_start) begin
                $display("ERROR: unexpected out_frame_start on block %0d", observed_count);
                errors++;
            end
            if ((observed_count == NUM_BLOCKS-1) && !out_frame_end) begin
                $display("ERROR: missing out_frame_end on final block");
                errors++;
            end
            if ((observed_count != NUM_BLOCKS-1) && out_frame_end) begin
                $display("ERROR: unexpected out_frame_end on block %0d", observed_count);
                errors++;
            end

            observed_count++;
        end
    end

    initial begin
        errors = 0;
        output_backpressure_en = 0;
        out_ready_cycle = 0;

        run_test("known_4x4", 0, 0, 0, 0);
        run_test("generated_4x4_with_input_stalls", 1, 1, 0, 0);
        run_test("known_4x4_with_output_backpressure", 0, 0, 1, 0);
        run_test("early_frame_end_ignored", 1, 1, 1, 1);
        run_test("missing_frame_end_ignored", 0, 0, 1, 2);

        if (errors == 0) begin
            $display("PASS: all tests completed successfully");
        end else begin
            $display("FAIL: %0d errors detected", errors);
            $fatal;
        end

        $finish;
    end

endmodule
