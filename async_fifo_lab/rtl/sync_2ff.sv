// -----------------------------------------------------------------------------
// Two-flop synchronizer
// -----------------------------------------------------------------------------
// Use this for simple multi-bit values that are safe to sample bit-by-bit, such
// as Gray-coded FIFO pointers.  Gray code is important here because only one bit
// changes at a time when the pointer increments.
// -----------------------------------------------------------------------------

module sync_2ff #(
    parameter int WIDTH = 1
) (
    input  logic             clk,
    input  logic             rst_n,
    input  logic [WIDTH-1:0] d,
    output logic [WIDTH-1:0] q
);

    logic [WIDTH-1:0] sync1;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            sync1 <= '0;
            q     <= '0;
        end else begin
            sync1 <= d;
            q     <= sync1;
        end
    end

endmodule
