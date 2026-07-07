`timescale 1ns/1ps

module tb_counter;

    logic        clk;
    logic        rst_n;
    logic        en;
    logic [15:0] count;

    logic [15:0] expected_count;
    int          error_count;

    counter dut (
        .clk   (clk),
        .rst_n (rst_n),
        .en    (en),
        .count (count)
    );

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    initial begin
        $dumpfile("wave.vcd");
        $dumpvars(0, tb_counter);
    end

    task automatic check_count(input logic [15:0] expected);
        begin
            #1;
            if (count !== expected) begin
                $error("count mismatch at time %0t: expected=0x%04h actual=0x%04h",
                       $time, expected, count);
                error_count++;
            end
        end
    endtask

    task automatic apply_reset;
        begin
            rst_n = 1'b0;
            en = 1'b0;
            expected_count = 16'h0000;
            repeat (2) @(posedge clk);
            check_count(expected_count);

            rst_n = 1'b1;
            @(posedge clk);
            check_count(expected_count);
        end
    endtask

    task automatic step_counter(input logic en_value);
        begin
            en = en_value;
            @(posedge clk);
            if (en_value) begin
                expected_count = expected_count + 16'h0001;
            end
            check_count(expected_count);
        end
    endtask

    task automatic step_counter_n(input int num_steps);
        int i;
        begin
            for (i = 0; i < num_steps; i++) begin
                step_counter(1'b1);
            end
        end
    endtask

    initial begin
        rst_n = 1'b1;
        en = 1'b0;
        expected_count = 16'h0000;
        error_count = 0;

        apply_reset();

        repeat (4) step_counter(1'b0);
        repeat (12) step_counter(1'b1);
        repeat (3) step_counter(1'b0);
        repeat (250) step_counter(1'b1);

        // Verify async reset behavior while counting.
        en = 1'b1;
        @(negedge clk);
        rst_n = 1'b0;
        expected_count = 16'h0000;
        check_count(expected_count);
        rst_n = 1'b1;
        repeat (2) step_counter(1'b1);

        // Verify 16-bit rollover: 0xFFFF + 1 -> 0x0000.
        apply_reset();
        step_counter_n(16'hffff);
        check_count(16'hffff);
        step_counter(1'b1);
        check_count(16'h0000);

        if (error_count == 0) begin
            $display("PASS: tb_counter completed successfully");
        end else begin
            $fatal(1, "FAIL: tb_counter found %0d error(s)", error_count);
        end

        $finish;
    end

endmodule
