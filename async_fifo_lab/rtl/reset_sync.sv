// -----------------------------------------------------------------------------
// Reset synchronizer
// -----------------------------------------------------------------------------
// The input reset can assert asynchronously, but it is released synchronously to
// the given clock.  This keeps each clock domain from leaving reset halfway
// between clock edges.
// -----------------------------------------------------------------------------

module reset_sync (
    input  logic clk,
    input  logic async_rst_n,
    output logic sync_rst_n
);

    logic sync_stage;

    always_ff @(posedge clk or negedge async_rst_n) begin
        if (!async_rst_n) begin
            sync_stage <= 1'b0;
            sync_rst_n <= 1'b0;
        end else begin
            sync_stage <= 1'b1;
            sync_rst_n <= sync_stage;
        end
    end

endmodule
