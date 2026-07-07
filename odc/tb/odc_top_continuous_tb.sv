`timescale 1ns/1ps

module odc_top_continuous_tb;
    localparam int IMG_WIDTH = 8;
    localparam int IMG_HEIGHT = 8;
    localparam int FRAME_PIXELS = IMG_WIDTH * IMG_HEIGHT;
    localparam int TOTAL_BLOCKS = 4;
    localparam int ADDR_WIDTH = $clog2(TOTAL_BLOCKS);

    logic clk = 1'b0;
    logic reset_n = 1'b0;
    logic i_odc_en = 1'b1;
    logic i_vsync = 1'b0;
    logic i_hsync = 1'b0;
    logic i_de = 1'b0;
    logic [7:0] i_rdata = '0;
    logic [7:0] i_gdata = '0;
    logic [7:0] i_bdata = '0;
    logic o_vsync;
    logic o_hsync;
    logic o_de;
    logic [7:0] o_rdata;
    logic [7:0] o_gdata;
    logic [7:0] o_bdata;
    integer output_count = 0;
    integer memory_write_count = 0;
    integer errors = 0;

    always #5 clk = ~clk;

    odc_top #(
        .IMG_WIDTH(IMG_WIDTH),
        .IMG_HEIGHT(IMG_HEIGHT)
    ) dut (
        .clk(clk),
        .reset_n(reset_n),
        .i_odc_en(i_odc_en),
        .i_vsync(i_vsync),
        .i_hsync(i_hsync),
        .i_de(i_de),
        .i_rdata(i_rdata),
        .i_gdata(i_gdata),
        .i_bdata(i_bdata),
        .o_vsync(o_vsync),
        .o_hsync(o_hsync),
        .o_de(o_de),
        .o_rdata(o_rdata),
        .o_gdata(o_gdata),
        .o_bdata(o_bdata)
    );

    task automatic mismatch(
        input string name,
        input integer expected,
        input integer actual
    );
        begin
            $display("MISMATCH %s expected=%0d actual=%0d",
                     name, expected, actual);
            errors = errors + 1;
        end
    endtask

    always @(posedge clk) begin
        integer output_frame;

        #1;
        if (dut.memory_read_request && dut.memory_write_request) begin
            $display("MISMATCH simultaneous SRAM read and write");
            errors = errors + 1;
        end
        if (dut.verify_memory_write_de)
            memory_write_count = memory_write_count + 1;

        if (o_de) begin
            output_frame = output_count / FRAME_PIXELS;
            case (output_frame)
                0: begin
                    if (o_rdata !== 100) mismatch("frame0 R", 100, o_rdata);
                    if (o_gdata !== 50) mismatch("frame0 G", 50, o_gdata);
                    if (o_bdata !== 200) mismatch("frame0 B", 200, o_bdata);
                    if (dut.verify_recon_de || dut.verify_diff_de)
                        mismatch("frame0 intermediate DE", 0, 1);
                end
                1: begin
                    if (o_rdata !== 123) mismatch("frame1 R", 123, o_rdata);
                    if (o_gdata !== 35) mismatch("frame1 G", 35, o_gdata);
                    if (o_bdata !== 223) mismatch("frame1 B", 223, o_bdata);
                    if (!dut.verify_recon_de || !dut.verify_diff_de)
                        mismatch("frame1 intermediate DE", 1, 0);
                    if (dut.verify_recon_r !== 108)
                        mismatch("frame1 recon R", 108, dut.verify_recon_r);
                    if (dut.verify_recon_g !== 58)
                        mismatch("frame1 recon G", 58, dut.verify_recon_g);
                    if (dut.verify_recon_b !== 208)
                        mismatch("frame1 recon B", 208, dut.verify_recon_b);
                end
                default: begin
                    if (o_rdata !== 130) mismatch("frame2 bypass R", 130, o_rdata);
                    if (o_gdata !== 30) mismatch("frame2 bypass G", 30, o_gdata);
                    if (o_bdata !== 230) mismatch("frame2 bypass B", 230, o_bdata);
                    if (!dut.verify_recon_de || !dut.verify_diff_de)
                        mismatch("frame2 intermediate DE", 1, 0);
                end
            endcase
            output_count = output_count + 1;
        end
    end

    initial begin
        integer frame;
        integer x;
        integer y;

        repeat (3) @(posedge clk);
        reset_n = 1'b1;

        for (frame = 0; frame < 3; frame = frame + 1) begin
            for (y = 0; y < IMG_HEIGHT; y = y + 1) begin
                for (x = 0; x < IMG_WIDTH; x = x + 1) begin
                    @(negedge clk);
                    i_de = 1'b1;
                    i_odc_en = (frame != 2);
                    i_vsync = (x == 0) && (y == 0);
                    i_hsync = (x == 0);
                    case (frame)
                        0: begin i_rdata = 100; i_gdata = 50; i_bdata = 200; end
                        1: begin i_rdata = 120; i_gdata = 40; i_bdata = 220; end
                        default: begin i_rdata = 130; i_gdata = 30; i_bdata = 230; end
                    endcase
                end
            end
        end

        @(negedge clk);
        i_de = 1'b0;
        i_vsync = 1'b0;
        i_hsync = 1'b0;
        repeat (4) @(posedge clk);

        if (output_count != 3 * FRAME_PIXELS)
            mismatch("output count", 3 * FRAME_PIXELS, output_count);
        if (memory_write_count != 3 * TOTAL_BLOCKS)
            mismatch("memory write count", 3 * TOTAL_BLOCKS,
                     memory_write_count);

        if (errors == 0)
            $display("ODC RTL CONTINUOUS TEST PASS");
        else
            $display("ODC RTL CONTINUOUS TEST FAIL errors=%0d", errors);
        $finish;
    end
endmodule
