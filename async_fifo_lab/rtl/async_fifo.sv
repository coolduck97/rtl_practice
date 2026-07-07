// -----------------------------------------------------------------------------
// Simple asynchronous FIFO
// -----------------------------------------------------------------------------
// This FIFO stores 16 entries of 8-bit data.  The write side and read side have
// independent clocks, so the design uses Gray-coded pointers and 2-flop
// synchronizers to safely pass pointer values between clock domains.
//
// Key idea:
// - Binary pointers are convenient for addressing the memory.
// - Gray pointers are safer to synchronize because only one bit changes at a
//   time when the pointer increments.
// -----------------------------------------------------------------------------

module async_fifo (
    input  logic       wr_clk,
    input  logic       wr_rst_n,
    input  logic       wr_en,
    input  logic [7:0] wr_data,
    output logic       full,

    input  logic       rd_clk,
    input  logic       rd_rst_n,
    input  logic       rd_en,
    output logic [7:0] rd_data,
    output logic       empty
);

    localparam int DATA_WIDTH = 8;
    localparam int DEPTH      = 16;
    localparam int ADDR_WIDTH = 4;  // log2(16)

    // The pointer has one extra bit beyond the memory address bits.  That extra
    // bit lets the FIFO distinguish "full" from "empty" when the address bits
    // are equal.
    localparam int PTR_WIDTH = ADDR_WIDTH + 1;

    logic [PTR_WIDTH-1:0] wr_bin;
    logic [PTR_WIDTH-1:0] wr_gray;
    logic [PTR_WIDTH-1:0] wr_gray_next;

    logic [PTR_WIDTH-1:0] rd_bin;
    logic [PTR_WIDTH-1:0] rd_gray;
    logic [PTR_WIDTH-1:0] rd_gray_next;

    logic wr_rst_n_sync;
    logic rd_rst_n_sync;

    // Synchronized read pointer in the write clock domain.
    logic [PTR_WIDTH-1:0] rd_gray_wr_sync2;

    // Synchronized write pointer in the read clock domain.
    logic [PTR_WIDTH-1:0] wr_gray_rd_sync2;

    logic [PTR_WIDTH-1:0] wr_bin_next;
    logic [PTR_WIDTH-1:0] rd_bin_next;

    logic wr_do_write;
    logic rd_do_read;

    // Convert a binary count into Gray code.
    function automatic logic [PTR_WIDTH-1:0] bin_to_gray(
        input logic [PTR_WIDTH-1:0] bin_value
    );
        bin_to_gray = (bin_value >> 1) ^ bin_value;
    endfunction

    assign wr_do_write = wr_en && !full;
    assign rd_do_read  = rd_en && !empty;

    assign wr_bin_next  = wr_bin + {{(PTR_WIDTH-1){1'b0}}, wr_do_write};
    assign rd_bin_next  = rd_bin + {{(PTR_WIDTH-1){1'b0}}, rd_do_read};
    assign wr_gray_next = bin_to_gray(wr_bin_next);
    assign rd_gray_next = bin_to_gray(rd_bin_next);

    // Release each external reset on the local clock edge.
    reset_sync u_wr_reset_sync (
        .clk         (wr_clk),
        .async_rst_n (wr_rst_n),
        .sync_rst_n  (wr_rst_n_sync)
    );

    reset_sync u_rd_reset_sync (
        .clk         (rd_clk),
        .async_rst_n (rd_rst_n),
        .sync_rst_n  (rd_rst_n_sync)
    );

    fifo_mem #(
        .DATA_WIDTH (DATA_WIDTH),
        .DEPTH      (DEPTH),
        .ADDR_WIDTH (ADDR_WIDTH)
    ) u_fifo_mem (
        .wr_clk  (wr_clk),
        .wr_en   (wr_do_write),
        .wr_addr (wr_bin[ADDR_WIDTH-1:0]),
        .wr_data (wr_data),

        .rd_clk  (rd_clk),
        .rd_rst_n(rd_rst_n_sync),
        .rd_en   (rd_do_read),
        .rd_addr (rd_bin[ADDR_WIDTH-1:0]),
        .rd_data (rd_data)
    );

    // -------------------------------------------------------------------------
    // Write clock domain
    // -------------------------------------------------------------------------
    // The write side owns:
    // - write pointer updates
    // - memory writes
    // - full flag generation
    // -------------------------------------------------------------------------
    always_ff @(posedge wr_clk or negedge wr_rst_n_sync) begin
        if (!wr_rst_n_sync) begin
            wr_bin  <= '0;
            wr_gray <= '0;
            full    <= 1'b0;
        end else begin
            wr_bin  <= wr_bin_next;
            wr_gray <= wr_gray_next;

            // Full happens when advancing the write pointer would make it equal
            // to the synchronized read pointer with the two MSBs inverted.
            full <= (wr_gray_next == {
                ~rd_gray_wr_sync2[PTR_WIDTH-1:PTR_WIDTH-2],
                 rd_gray_wr_sync2[PTR_WIDTH-3:0]
            });
        end
    end

    // Bring the read Gray pointer into the write clock domain.
    sync_2ff #(.WIDTH(PTR_WIDTH)) u_sync_rd_gray_to_wr (
        .clk   (wr_clk),
        .rst_n (wr_rst_n_sync),
        .d     (rd_gray),
        .q     (rd_gray_wr_sync2)
    );

    // -------------------------------------------------------------------------
    // Read clock domain
    // -------------------------------------------------------------------------
    // The read side owns:
    // - read pointer updates
    // - registered data output
    // - empty flag generation
    // -------------------------------------------------------------------------
    always_ff @(posedge rd_clk or negedge rd_rst_n_sync) begin
        if (!rd_rst_n_sync) begin
            rd_bin  <= '0;
            rd_gray <= '0;
            empty   <= 1'b1;
        end else begin
            rd_bin  <= rd_bin_next;
            rd_gray <= rd_gray_next;

            // Empty happens when the next read pointer equals the synchronized
            // write pointer.
            empty <= (rd_gray_next == wr_gray_rd_sync2);
        end
    end

    // Bring the write Gray pointer into the read clock domain.
    sync_2ff #(.WIDTH(PTR_WIDTH)) u_sync_wr_gray_to_rd (
        .clk   (rd_clk),
        .rst_n (rd_rst_n_sync),
        .d     (wr_gray),
        .q     (wr_gray_rd_sync2)
    );

endmodule
