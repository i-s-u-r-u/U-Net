module horizontal_comparator (
    //System Signals
    clk_i,
    rst_i,
    //input image
    in_vec_i,
    in_vec_valid_i,
    in_vec_rready_o,
    //output image
    out_vec_o,
    out_vec_valid_o,
    out_vec_wready_i
);
//---------------------------------------------------------------------------------------------------------------------
// Global constant headers
//---------------------------------------------------------------------------------------------------------------------
// None

//--------------------------------------------------------------------------------------------------------------------
// parameter definitions
//---------------------------------------------------------------------------------------------------------------------
parameter NUM_ELEMENTS     = 32;
parameter DATA_WIDTH       = 16;
parameter POOL_SIZE        = 2; 
parameter STRIDE           = 2;

//---------------------------------------------------------------------------------------------------------------------
// localparam definitions
//---------------------------------------------------------------------------------------------------------------------
localparam IN_WIDTH         = NUM_ELEMENTS * DATA_WIDTH;
localparam OUT_ELEMENTS     = ((NUM_ELEMENTS - POOL_SIZE) / STRIDE) +1;
localparam OUT_WIDTH        = OUT_ELEMENTS * DATA_WIDTH;

//---------------------------------------------------------------------------------------------------------------------
// type definitions
//---------------------------------------------------------------------------------------------------------------------

//---------------------------------------------------------------------------------------------------------------------
// I/O signals
//---------------------------------------------------------------------------------------------------------------------
//System Signals
input   logic                           clk_i;
input   logic                           rst_i;
//input image
input   logic [IN_WIDTH-1 : 0]          in_vec_i;
input   logic                           in_vec_valid_i;
output  logic                           in_vec_rready_o;
//output image
output  logic [OUT_WIDTH-1 : 0]         out_vec_o;
output  logic                           out_vec_valid_o;
input   logic                           out_vec_wready_i;

//---------------------------------------------------------------------------------------------------------------------
// Internal signals
//---------------------------------------------------------------------------------------------------------------------
logic [DATA_WIDTH-1 : 0]        in_vec                  [NUM_ELEMENTS];
logic [DATA_WIDTH-1 : 0]        max_result              [OUT_ELEMENTS];
logic [DATA_WIDTH-1 : 0]        max_result_r            [OUT_ELEMENTS];
logic                           max_result_valid                         ;

// ONLY for debugging
logic [NUM_ELEMENTS][DATA_WIDTH-1 : 0]                  in_vec_pkd;
logic [OUT_ELEMENTS][DATA_WIDTH-1 : 0]                  max_result_pkd;
logic [OUT_ELEMENTS][DATA_WIDTH-1 : 0]                  out_vec_o_pkd;

assign {>>{in_vec_pkd}}         = in_vec;
assign {>>{max_result_pkd}}        = max_result;
assign {>>{out_vec_o_pkd}}      = out_vec_o;
// End debugging

int i_c1, i_c2, i_f1, i_f2, i_f3;
int row_idx_1, seg_idx_1, seg_idx_2;
int max_seg_idx_p;

//---------------------------------------------------------------------------------------------------------------------
// Implementation
//---------------------------------------------------------------------------------------------------------------------
logic pipeline_enalble;

assign pipeline_enalble = out_vec_wready_i;
assign in_vec_rready_o  = pipeline_enalble;

//===== Pipeline stage 1 =====
// Compare each consecutive two elemnts in a segment 
// and produce max result for a segment
always_comb begin
    for (i_c1 = 0; i_c1 < OUT_ELEMENTS; i_c1 = i_c1 + 1) begin 
        max_result[i_c1] = (in_vec[2*i_c1] > in_vec[2*i_c1 + 1]) ? in_vec[2*i_c1] : in_vec[2*i_c1 + 1];
    end
end

// Unpack input vector for easy multi-dimensional use
assign in_vec           = {>>{in_vec_i}};
// Pack maxpool results to output vector
assign {>>{out_vec_o}}  = max_result_r;
assign out_vec_valid_o  = max_result_valid;

//===== Pipeline stage 1 =====
always_ff @(posedge clk_i) begin
    if (rst_i) begin
        max_result_valid   <= 0;
    end 
    else begin
        if (in_vec_valid_i && pipeline_enalble) begin
            for (i_f1 = 0; i_f1 < OUT_ELEMENTS; i_f1 = i_f1 + 1) begin
                max_result_r[i_f1] <= max_result[i_f1];
            end
            max_result_valid <= 1;
        end
        else if (pipeline_enalble) begin
            max_result_valid <= 0;
        end
    end
end
endmodule