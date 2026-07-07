module memory_wrapper #(
    parameter int DATA_WIDTH = 128,
    parameter int DEPTH = 64,
    parameter int ADDR_WIDTH = (DEPTH <= 1) ? 1 : $clog2(DEPTH)
) (
    input  logic                  clk,
    input  logic                  i_en,
    input  logic                  i_we,
    input  logic [ADDR_WIDTH-1:0] i_addr,
    input  logic [DATA_WIDTH-1:0] i_wdata,
    output logic [DATA_WIDTH-1:0] o_rdata
);
    logic [DATA_WIDTH-1:0] memory [0:DEPTH-1];

    /*
     * Single-port synchronous SRAM behavior:
     *   i_en=1, i_we=0: read; o_rdata updates after this rising edge.
     *   i_en=1, i_we=1: write; o_rdata holds its previous value.
     *   i_en=0: no operation; o_rdata holds its previous value.
     */
    always_ff @(posedge clk) begin
        if (i_en) begin
            if (i_we)
                memory[i_addr] <= i_wdata;
            else
                o_rdata <= memory[i_addr];
        end
    end
endmodule
