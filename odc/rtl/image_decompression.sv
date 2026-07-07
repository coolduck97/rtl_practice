module image_decompression #(
    parameter int PIXEL_WIDTH = 8,
    parameter int SRAM_DATA_WIDTH = 128
) (
    input  logic                       i_de,
    input  logic [SRAM_DATA_WIDTH-1:0] i_compressed,
    input  logic [3:0]                 i_pixel_index,
    output logic                       o_de,
    output logic [PIXEL_WIDTH-1:0]     o_rdata,
    output logic [PIXEL_WIDTH-1:0]     o_gdata,
    output logic [PIXEL_WIDTH-1:0]     o_bdata
);
    function automatic logic [PIXEL_WIDTH-1:0] reconstruct_channel(
        input logic [PIXEL_WIDTH-1:0] mean,
        input logic [1:0] residual
    );
        integer value;
        integer delta;
        begin
            case (residual)
                2'd0: delta = -24;
                2'd1: delta = -8;
                2'd2: delta = 8;
                default: delta = 24;
            endcase
            value = mean + delta;
            if (value < 0)
                reconstruct_channel = '0;
            else if (value > 255)
                reconstruct_channel = {PIXEL_WIDTH{1'b1}};
            else
                reconstruct_channel = value[PIXEL_WIDTH-1:0];
        end
    endfunction

    always_comb begin
        o_de = i_de;
        o_rdata = reconstruct_channel(
            i_compressed[119:112],
            i_compressed[80 + i_pixel_index*2 +: 2]);
        o_gdata = reconstruct_channel(
            i_compressed[79:72],
            i_compressed[40 + i_pixel_index*2 +: 2]);
        o_bdata = reconstruct_channel(
            i_compressed[39:32],
            i_compressed[i_pixel_index*2 +: 2]);
    end
endmodule
