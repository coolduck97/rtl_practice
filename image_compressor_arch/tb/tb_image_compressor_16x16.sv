`timescale 1ns/1ps

module tb_image_compressor_16x16;

    localparam int IMG_WIDTH   = 16;
    localparam int IMG_HEIGHT  = 16;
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
        $dumpfile("waves/image_compressor_16x16.vcd");
        $dumpvars(0, tb_image_compressor_16x16);
    end

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            out_ready       <= 1'b1;
            out_ready_cycle <= 0;
        end else begin
            out_ready       <= !(out_valid && ((out_ready_cycle % 5) == 0));
            out_ready_cycle <= out_ready_cycle + 1;
        end
    end

    task automatic apply_reset;
        begin
            rst_n          = 1'b0;
            in_valid       = 1'b0;
            in_pixel       = '0;
            in_frame_start = 1'b0;
            in_frame_end   = 1'b0;
            observed_count = 0;
            repeat (4) @(posedge clk);
            rst_n = 1'b1;
            repeat (2) @(posedge clk);
        end
    endtask

    task automatic load_generated_image;
        int i;
        begin
            for (i = 0; i < NUM_PIXELS; i++) begin
                image[i] = ((i * 29) + (i / IMG_WIDTH) + 7) & 8'hff;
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

    task automatic drive_pixel(input int idx);
        begin
            in_pixel       <= image[idx];
            in_frame_start <= (idx == 0);
            in_frame_end   <= (idx == NUM_PIXELS-1);
            in_valid       <= 1'b1;

            do begin
                @(posedge clk);
            end while (!in_ready);

            in_valid       <= 1'b0;
            in_frame_start <= 1'b0;
            in_frame_end   <= 1'b0;
            in_pixel       <= '0;

            if ((idx % 11) == 3) begin
                repeat (2) @(posedge clk);
            end
        end
    endtask

    task automatic drive_frame;
        int i;
        begin
            for (i = 0; i < NUM_PIXELS; i++) begin
                drive_pixel(i);
            end
        end
    endtask

    task automatic wait_for_outputs;
        int timeout;
        begin
            timeout = 0;
            while (observed_count < NUM_BLOCKS && timeout < 10000) begin
                @(posedge clk);
                timeout++;
            end
            if (timeout >= 10000) begin
                $display("ERROR 16x16: timed out waiting for output blocks");
                errors++;
            end
            repeat (3) @(posedge clk);
        end
    endtask

    always @(posedge clk) begin
        if (rst_n && out_valid && out_ready) begin
            if (observed_count < NUM_BLOCKS) begin
                observed[observed_count] <= out_data;
            end

            if ((observed_count == 0) && !out_frame_start) begin
                $display("ERROR 16x16: missing out_frame_start");
                errors++;
            end
            if ((observed_count != 0) && out_frame_start) begin
                $display("ERROR 16x16: unexpected out_frame_start at block %0d",
                         observed_count);
                errors++;
            end
            if ((observed_count == NUM_BLOCKS-1) && !out_frame_end) begin
                $display("ERROR 16x16: missing out_frame_end");
                errors++;
            end
            if ((observed_count != NUM_BLOCKS-1) && out_frame_end) begin
                $display("ERROR 16x16: unexpected out_frame_end at block %0d",
                         observed_count);
                errors++;
            end

            observed_count++;
        end
    end

    initial begin
        errors = 0;
        $display("Running generated_16x16_with_stalls_and_backpressure");
        apply_reset();
        load_generated_image();
        build_expected();
        observed_count = 0;
        drive_frame();
        wait_for_outputs();

        for (int i = 0; i < NUM_BLOCKS; i++) begin
            if (observed[i] !== expected[i]) begin
                $display("ERROR 16x16: block %0d expected %0d observed %0d",
                         i, expected[i], observed[i]);
                errors++;
            end
        end

        if (errors == 0) begin
            $display("PASS: 16x16 test completed successfully");
        end else begin
            $display("FAIL: 16x16 test detected %0d errors", errors);
            $fatal;
        end

        $finish;
    end

endmodule
