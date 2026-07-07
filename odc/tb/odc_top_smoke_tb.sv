`timescale 1ns/1ps

module odc_top_smoke_tb;
    localparam int IMG_WIDTH = 8;
    localparam int IMG_HEIGHT = 8;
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
    integer errors = 0;
    integer memory_writes = 0;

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

    task automatic check_equal(
        input string name,
        input integer actual,
        input integer expected
    );
        begin
            if (actual !== expected) begin
                $display("MISMATCH %s expected=%0d actual=%0d",
                         name, expected, actual);
                errors = errors + 1;
            end
        end
    endtask

    task automatic drive_pixel(
        input integer frame,
        input integer x,
        input integer y,
        input logic [7:0] r,
        input logic [7:0] g,
        input logic [7:0] b
    );
        logic block_complete;
        logic [127:0] captured_memory_write_data;
        begin
            block_complete = ((x % 4) == 3) && ((y % 4) == 3);
            @(negedge clk);
            i_de = 1'b1;
            i_odc_en = (frame != 2);
            i_vsync = (x == 0) && (y == 0);
            i_hsync = (x == 0);
            i_rdata = r;
            i_gdata = g;
            i_bdata = b;
            @(posedge clk);
            #1;

            check_equal("memory write de", dut.verify_memory_write_de,
                        block_complete);
            captured_memory_write_data = dut.verify_memory_write_data;
            if (dut.verify_memory_write_de)
                memory_writes = memory_writes + 1;

            @(negedge clk);
            i_de = 1'b0;
            i_vsync = 1'b0;
            i_hsync = 1'b0;
            @(posedge clk);
            #1;

            check_equal("output de", o_de, 1);
            if (frame == 0) begin
                check_equal("first frame R", o_rdata, r);
                check_equal("first frame G", o_gdata, g);
                check_equal("first frame B", o_bdata, b);
                check_equal("first frame recon de", dut.verify_recon_de, 0);
                check_equal("first frame diff de", dut.verify_diff_de, 0);
                if (block_complete) begin
                    check_equal("compressed reserved",
                                captured_memory_write_data[127:120], 0);
                    check_equal("compressed R mean",
                                captured_memory_write_data[119:112], r);
                    check_equal("compressed G mean",
                                captured_memory_write_data[79:72], g);
                    check_equal("compressed B mean",
                                captured_memory_write_data[39:32], b);
                    if (captured_memory_write_data[111:80] !== 32'haaaaaaaa ||
                        captured_memory_write_data[71:40] !== 32'haaaaaaaa ||
                        captured_memory_write_data[31:0] !== 32'haaaaaaaa) begin
                        $display("MISMATCH compressed residuals");
                        errors = errors + 1;
                    end
                end
            end else if (frame == 1) begin
                check_equal("second frame recon de", dut.verify_recon_de, 1);
                check_equal("second frame diff de", dut.verify_diff_de, 1);
                check_equal("reconstructed R", dut.verify_recon_r, 108);
                check_equal("reconstructed G", dut.verify_recon_g, 58);
                check_equal("reconstructed B", dut.verify_recon_b, 208);
                check_equal("diff R", dut.verify_diff_r, 12);
                check_equal("diff G", dut.verify_diff_g, -18);
                check_equal("diff B", dut.verify_diff_b, 12);
                check_equal("compensated R", o_rdata, 123);
                check_equal("compensated G", o_gdata, 35);
                check_equal("compensated B", o_bdata, 223);
            end else begin
                check_equal("bypass recon de", dut.verify_recon_de, 1);
                check_equal("bypass diff de", dut.verify_diff_de, 1);
                check_equal("bypass reconstructed R", dut.verify_recon_r, 128);
                check_equal("bypass reconstructed G", dut.verify_recon_g, 48);
                check_equal("bypass reconstructed B", dut.verify_recon_b, 228);
                check_equal("bypass diff R", dut.verify_diff_r, 2);
                check_equal("bypass diff G", dut.verify_diff_g, -18);
                check_equal("bypass diff B", dut.verify_diff_b, 2);
                check_equal("bypass R", o_rdata, r);
                check_equal("bypass G", o_gdata, g);
                check_equal("bypass B", o_bdata, b);
            end
        end
    endtask

    initial begin
        integer frame;
        integer x;
        integer y;

        repeat (3) @(posedge clk);
        reset_n = 1'b1;

        for (frame = 0; frame < 3; frame = frame + 1) begin
            for (y = 0; y < IMG_HEIGHT; y = y + 1) begin
                for (x = 0; x < IMG_WIDTH; x = x + 1) begin
                    if (frame == 0)
                        drive_pixel(frame, x, y, 8'd100, 8'd50, 8'd200);
                    else if (frame == 1)
                        drive_pixel(frame, x, y, 8'd120, 8'd40, 8'd220);
                    else
                        drive_pixel(frame, x, y, 8'd130, 8'd30, 8'd230);
                end
            end
        end

        @(negedge clk);
        i_de = 1'b0;
        i_vsync = 1'b0;
        i_hsync = 1'b0;
        repeat (2) @(posedge clk);

        check_equal("total memory writes", memory_writes, 12);
        if (errors == 0)
            $display("ODC RTL SMOKE TEST PASS");
        else
            $display("ODC RTL SMOKE TEST FAIL errors=%0d", errors);
        $finish;
    end
endmodule
