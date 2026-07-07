module image_compensation #(
    parameter int PIXEL_WIDTH = 8,
    parameter int ODC_GAIN_SHIFT = 2
) (
    input  logic                       i_de,
    input  logic                       i_odc_en,
    input  logic                       i_has_previous,
    input  logic [PIXEL_WIDTH-1:0]     i_current_r,
    input  logic [PIXEL_WIDTH-1:0]     i_current_g,
    input  logic [PIXEL_WIDTH-1:0]     i_current_b,
    input  logic [PIXEL_WIDTH-1:0]     i_previous_r,
    input  logic [PIXEL_WIDTH-1:0]     i_previous_g,
    input  logic [PIXEL_WIDTH-1:0]     i_previous_b,
    output logic                       o_de,
    output logic                       o_diff_de,
    output logic signed [9:0]          o_diff_r,
    output logic signed [9:0]          o_diff_g,
    output logic signed [9:0]          o_diff_b,
    output logic [PIXEL_WIDTH-1:0]     o_rdata,
    output logic [PIXEL_WIDTH-1:0]     o_gdata,
    output logic [PIXEL_WIDTH-1:0]     o_bdata
);
    logic signed [10:0] compensated_r;
    logic signed [10:0] compensated_g;
    logic signed [10:0] compensated_b;

    function automatic logic [PIXEL_WIDTH-1:0] saturate(
        input logic signed [10:0] value
    );
        begin
            if (value < 0)
                saturate = '0;
            else if (value > 255)
                saturate = {PIXEL_WIDTH{1'b1}};
            else
                saturate = value[PIXEL_WIDTH-1:0];
        end
    endfunction

    always_comb begin
        o_de = i_de;
        o_diff_de = i_de && i_has_previous;
        o_diff_r = $signed({1'b0, i_current_r}) -
                   $signed({1'b0, i_previous_r});
        o_diff_g = $signed({1'b0, i_current_g}) -
                   $signed({1'b0, i_previous_g});
        o_diff_b = $signed({1'b0, i_current_b}) -
                   $signed({1'b0, i_previous_b});

        compensated_r = $signed({1'b0, i_current_r}) +
                        (o_diff_r >>> ODC_GAIN_SHIFT);
        compensated_g = $signed({1'b0, i_current_g}) +
                        (o_diff_g >>> ODC_GAIN_SHIFT);
        compensated_b = $signed({1'b0, i_current_b}) +
                        (o_diff_b >>> ODC_GAIN_SHIFT);

        o_rdata = i_current_r;
        o_gdata = i_current_g;
        o_bdata = i_current_b;
        if (i_has_previous && i_odc_en) begin
            o_rdata = saturate(compensated_r);
            o_gdata = saturate(compensated_g);
            o_bdata = saturate(compensated_b);
        end
    end
endmodule
