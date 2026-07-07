`timescale 1ns/1ps

module tb_async_fifo;

    localparam int FIFO_DEPTH = 16;

    logic       wr_clk;
    logic       wr_rst_n;
    logic       wr_en;
    logic [7:0] wr_data;
    logic       full;

    logic       rd_clk;
    logic       rd_rst_n;
    logic       rd_en;
    logic [7:0] rd_data;
    logic       empty;

    int error_count;

    // Different clock periods make this an asynchronous FIFO test.
    // Write clock: 10 ns period
    // Read clock : 14 ns period
    initial begin
        wr_clk = 1'b0;
        forever #5 wr_clk = ~wr_clk;
    end

    initial begin
        rd_clk = 1'b0;
        forever #7 rd_clk = ~rd_clk;
    end

    async_fifo dut (
        .wr_clk   (wr_clk),
        .wr_rst_n (wr_rst_n),
        .wr_en    (wr_en),
        .wr_data  (wr_data),
        .full     (full),

        .rd_clk   (rd_clk),
        .rd_rst_n (rd_rst_n),
        .rd_en    (rd_en),
        .rd_data  (rd_data),
        .empty    (empty)
    );

    task automatic write_one(input logic [7:0] data);
        begin
            @(posedge wr_clk);
            while (full) begin
                @(posedge wr_clk);
            end

            wr_en   <= 1'b1;
            wr_data <= data;

            @(posedge wr_clk);
            wr_en   <= 1'b0;
            wr_data <= '0;
        end
    endtask

    task automatic read_one(input logic [7:0] expected);
        begin
            @(posedge rd_clk);
            while (empty) begin
                @(posedge rd_clk);
            end

            rd_en <= 1'b1;

            // rd_data is registered inside the FIFO, so check it just after the
            // clock edge that performs the read.
            @(posedge rd_clk);
            #1;
            rd_en <= 1'b0;

            if (rd_data !== expected) begin
                $display("ERROR: expected 0x%02h, got 0x%02h at time %0t",
                         expected, rd_data, $time);
                error_count++;
            end else begin
                $display("READ OK: 0x%02h at time %0t", rd_data, $time);
            end
        end
    endtask

    task automatic try_write_when_full(input logic [7:0] data);
        begin
            @(posedge wr_clk);
            wr_en   <= 1'b1;
            wr_data <= data;

            @(posedge wr_clk);
            #1;
            wr_en   <= 1'b0;
            wr_data <= '0;

            if (full !== 1'b1) begin
                $display("ERROR: full should stay high during blocked write");
                error_count++;
            end else begin
                $display("FULL OK: extra write 0x%02h was blocked", data);
            end
        end
    endtask

    task automatic try_read_when_empty;
        logic [7:0] saved_rd_data;
        begin
            saved_rd_data = rd_data;

            @(posedge rd_clk);
            rd_en <= 1'b1;

            @(posedge rd_clk);
            #1;
            rd_en <= 1'b0;

            if (empty !== 1'b1) begin
                $display("ERROR: empty should stay high during blocked read");
                error_count++;
            end

            if (rd_data !== saved_rd_data) begin
                $display("ERROR: rd_data changed during empty read");
                error_count++;
            end else begin
                $display("EMPTY OK: extra read was blocked");
            end
        end
    endtask

    initial begin
        $dumpfile("wave.vcd");
        $dumpvars(0, tb_async_fifo);

        error_count = 0;

        wr_rst_n = 1'b0;
        rd_rst_n = 1'b0;
        wr_en    = 1'b0;
        wr_data  = '0;
        rd_en    = 1'b0;

        // Hold reset for several cycles in both clock domains.
        repeat (4) @(posedge wr_clk);
        repeat (4) @(posedge rd_clk);
        wr_rst_n = 1'b1;
        rd_rst_n = 1'b1;

        // Give the empty flag a moment to settle after reset.
        repeat (3) @(posedge rd_clk);

        if (empty !== 1'b1) begin
            $display("ERROR: FIFO should be empty after reset");
            error_count++;
        end else begin
            $display("EMPTY OK: FIFO is empty after reset");
        end

        if (full !== 1'b0) begin
            $display("ERROR: FIFO should not be full after reset");
            error_count++;
        end else begin
            $display("FULL OK: FIFO is not full after reset");
        end

        // Fill the FIFO completely.  A depth-16 FIFO should assert full after
        // accepting exactly 16 writes.
        for (int i = 0; i < FIFO_DEPTH; i++) begin
            write_one(8'hA0 + i[7:0]);
        end

        #1;
        if (full !== 1'b1) begin
            $display("ERROR: FIFO should be full after %0d writes", FIFO_DEPTH);
            error_count++;
        end else begin
            $display("FULL OK: FIFO is full after %0d writes", FIFO_DEPTH);
        end

        // Try one extra write while full.  This value must not enter the FIFO.
        try_write_when_full(8'hFF);

        // Allow the write pointer to cross into the read clock domain.
        repeat (4) @(posedge rd_clk);

        // Read the FIFO back.  If the blocked 0xFF write incorrectly entered
        // the FIFO, one of these order checks will fail.
        for (int i = 0; i < FIFO_DEPTH; i++) begin
            read_one(8'hA0 + i[7:0]);
        end

        // The read pointer must cross back into the write clock domain before
        // the write side can see that full should deassert.
        repeat (4) @(posedge wr_clk);

        if (full !== 1'b0) begin
            $display("ERROR: FIFO should not be full after reads");
            error_count++;
        end else begin
            $display("FULL OK: FIFO is not full after reads");
        end

        // Allow the read pointer to catch up and empty to assert again.
        repeat (4) @(posedge rd_clk);

        if (empty !== 1'b1) begin
            $display("ERROR: FIFO should be empty after all reads");
            error_count++;
        end else begin
            $display("EMPTY OK: FIFO is empty after all reads");
        end

        // Try one extra read while empty.  The read pointer should not move and
        // rd_data should keep its previous value.
        try_read_when_empty();

        if (error_count == 0) begin
            $display("PASS");
        end else begin
            $display("FAIL: %0d error(s)", error_count);
        end

        $finish;
    end

endmodule
