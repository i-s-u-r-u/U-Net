`timescale 1ns/1ps

module conv3x3(
    //System Signals
    clk_i,
    rst_i,
    //input image
    in_vec_i,
    in_vec_valid_i,
    in_vec_rready_o,
    //convolution kernel
    ker_vec_i,
    ker_vec_valid_i,
    ker_vec_rready_o,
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
parameter KERNEL_WIDTH     = 3;

parameter CONV_SEGS        = 5;

//---------------------------------------------------------------------------------------------------------------------
// localparam definitions
//---------------------------------------------------------------------------------------------------------------------
localparam IN_WIDTH         = NUM_ELEMENTS * DATA_WIDTH;
localparam CONV_ELEMENTS    = NUM_ELEMENTS - KERNEL_WIDTH + 1;
localparam OUT_WIDTH        = CONV_ELEMENTS * DATA_WIDTH;
localparam KERNEL_VEC_WIDTH = KERNEL_WIDTH * KERNEL_WIDTH * DATA_WIDTH;

localparam MAX_CONV_SEGS    = 32;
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
//convolution kernel
input   logic [KERNEL_VEC_WIDTH-1 : 0]  ker_vec_i;
input   logic                           ker_vec_valid_i;
output  logic                           ker_vec_rready_o;
//output image
output  logic [OUT_WIDTH-1 : 0]         out_vec_o;
output  logic                           out_vec_valid_o;
input   logic                           out_vec_wready_i;

//---------------------------------------------------------------------------------------------------------------------
// Internal signals
//---------------------------------------------------------------------------------------------------------------------
logic [KERNEL_VEC_WIDTH-1 : 0]  ker_vec_r;
logic                           ker_vec_valid_r;
logic [DATA_WIDTH-1 : 0]        kernel              [KERNEL_WIDTH][KERNEL_WIDTH];
logic [DATA_WIDTH-1 : 0]        in_vec              [NUM_ELEMENTS];

logic [DATA_WIDTH-1 : 0]        mul_result          [KERNEL_WIDTH] [CONV_ELEMENTS];
logic [DATA_WIDTH-1 : 0]        mul_result_r        [KERNEL_WIDTH] [CONV_ELEMENTS];
logic                           mul_result_valid;
logic [DATA_WIDTH-1 : 0]        add_result_s1       [CONV_ELEMENTS];
logic [DATA_WIDTH-1 : 0]        add_result_s1_r     [CONV_ELEMENTS];
logic                           add_result_s1_valid;
logic [DATA_WIDTH-1 : 0]        mul2add_result_r    [CONV_ELEMENTS];
logic [DATA_WIDTH-1 : 0]        add_result_s2       [CONV_ELEMENTS];
logic [DATA_WIDTH-1 : 0]        add_result_s2_r     [CONV_ELEMENTS];
logic                           add_result_s2_valid;
logic [DATA_WIDTH-1 : 0]        conv_result         [CONV_ELEMENTS];
logic [DATA_WIDTH-1 : 0]        conv_result_r       [MAX_CONV_SEGS][CONV_ELEMENTS];
logic                           conv_result_valid;

// ONLY for debugging
logic [KERNEL_WIDTH][KERNEL_WIDTH][DATA_WIDTH-1 : 0]   kernel_pkd;              
logic [KERNEL_WIDTH][CONV_ELEMENTS][DATA_WIDTH-1 : 0]  mul_result_r_pkd;
logic [CONV_ELEMENTS][DATA_WIDTH-1 : 0]                add_result_s1_r_pkd;
logic [CONV_ELEMENTS][DATA_WIDTH-1 : 0]                add_result_s2_r_pkd;
logic [CONV_ELEMENTS][DATA_WIDTH-1 : 0]                conv_result_r_pkd;

assign {>>{kernel_pkd}}             = kernel;
assign {>>{mul_result_r_pkd}}       = mul_result_r;
assign {>>{add_result_s1_r_pkd}}    = add_result_s1_r;
assign {>>{add_result_s2_r_pkd}}    = add_result_s2_r;
assign {>>{conv_result_r_pkd}}      = conv_result_r;
// End debugging

int i_c1, i_c2, i_c3, i_c4, i_f1, i_f2, i_f3, i_f4, j_f1;
int ker_row_idx;
int ker_col_idx;
int ker_seg_idx;
int conv_row_idx;
int conv_seg_idx;
int conv_seg_idx_p;
//---------------------------------------------------------------------------------------------------------------------
// Implementation
//---------------------------------------------------------------------------------------------------------------------
// Pipeline enable: only advance when output is ready or not valid yet
logic pipeline_enable;
assign pipeline_enable = out_vec_wready_i;

assign ker_vec_rready_o = 1;
assign in_vec_rready_o  = ker_vec_valid_r & pipeline_enable;

//===== Pipeline stage 1 =====
// Multiply kernel and input vector elements
// Each kernel element in a given row, will be multiplied by
// all relevant elements of input vector
// eg: first kernel element is multiplied with input vector element 0 to size-2
// so, there will be KERNEL_WIDTH number of mul_result arrays
always_comb begin
    for (ker_col_idx = 0; ker_col_idx < KERNEL_WIDTH; ker_col_idx = ker_col_idx + 1) begin
        for (i_c1 = ker_col_idx; i_c1 < (CONV_ELEMENTS + ker_col_idx); i_c1 = i_c1 + 1) begin
            mul_result[ker_col_idx][i_c1-ker_col_idx] = kernel[ker_row_idx][ker_col_idx] * in_vec[i_c1];
        end
    end
end

//===== Pipeline stage 2 =====
// Each multiply result pair is added together and create add stage 1 results
always_comb begin
    for (i_c2 = 0; i_c2 < CONV_ELEMENTS; i_c2 = i_c2 + 1) begin
        add_result_s1[i_c2] = mul_result_r[0][i_c2] + mul_result_r[1][i_c2];
    end
end

//===== Pipeline stage 3 =====
// Each add stage 1 result is added with remaining multiply result element
// This completes accumulation of results of one kernel row
always_comb begin
    for (i_c3 = 0; i_c3 < CONV_ELEMENTS; i_c3 = i_c3 + 1) begin
        add_result_s2[i_c3] = add_result_s1_r[i_c3] + mul2add_result_r[i_c3];
    end
end

//===== Pipeline stage 4 =====
// Each add stage 2 result is accumulated to convolution results array element
// If it's the first row of result convolution, then accumulation carry forward 
// should be zero
always_comb begin
    for (i_c4 = 0; i_c4 < CONV_ELEMENTS; i_c4 = i_c4 + 1) begin
        conv_result[i_c4] = add_result_s2_r[i_c4] + ((conv_row_idx == 0) ? 0 : conv_result_r[conv_seg_idx][i_c4]);
    end
end

// Unpack kernel and input vector for easy multi-dimensional use
assign kernel           = {>>{ker_vec_r}};
assign in_vec           = {>>{in_vec_i}};
// Pack convolution results to output vector
assign conv_seg_idx_p   = (conv_seg_idx == 0) ? (CONV_SEGS - 1) : (conv_seg_idx - 1);
assign {>>{out_vec_o}}  = conv_result_r[conv_seg_idx_p];
assign out_vec_valid_o  = conv_result_valid;

// Save kernel at the beginning before rest of the pipeline begins
always_ff @(posedge clk_i) begin
    if (rst_i) begin
        ker_vec_r         <= 0;
        ker_vec_valid_r   <= 0;
    end 
    else begin
        if (ker_vec_valid_i) begin
            ker_vec_r       <= ker_vec_i;
            ker_vec_valid_r <= 1;
        end 
    end
end

//===== Pipeline stage 1 =====
// Produce the multiply result of kernel elem x in vec elem
// kernel row id should be updated
always_ff @(posedge clk_i) begin
    if (rst_i) begin
        ker_row_idx         <= 0;
        ker_seg_idx         <= 0;
        mul_result_valid    <= 0;
    end 
    else begin
        if (in_vec_valid_i && pipeline_enable) begin
            for (i_f1 = 0; i_f1 < KERNEL_WIDTH; i_f1 = i_f1 + 1) begin
                for (j_f1 = 0; j_f1 < CONV_ELEMENTS ; j_f1 = j_f1 + 1) begin
                    mul_result_r[i_f1][j_f1] <= mul_result[i_f1][j_f1];
                end
            end
            mul_result_valid   <= 1;
            if (ker_seg_idx < (CONV_SEGS - 1)) begin
                ker_seg_idx    <= ker_seg_idx + 1;
            end
            else begin
                ker_seg_idx    <= 0;
                ker_row_idx    <= (ker_row_idx < (KERNEL_WIDTH-1)) ? (ker_row_idx + 1) : 0;
            end
        end
        else if (pipeline_enable) begin
            mul_result_valid <= 0;
        end 
    end
end

//===== Pipeline stage 2 =====
// Produce add stage 1 results
// Shift remaining multiply results to mul2add array
always_ff @(posedge clk_i) begin
    if (rst_i) begin
        add_result_s1_valid  <= 0;
    end 
    else begin
        if (mul_result_valid && pipeline_enable) begin
            for (i_f2 = 0; i_f2 < CONV_ELEMENTS; i_f2 = i_f2 + 1) begin
                add_result_s1_r[i_f2]  <= add_result_s1[i_f2];
                mul2add_result_r[i_f2] <= mul_result_r[2][i_f2];
            end
            add_result_s1_valid <= 1;
        end
        else if (pipeline_enable) begin
            add_result_s1_valid <= 0;
        end 
    end
end

//===== Pipeline stage 3 =====
// Produce add stage 2 results
always_ff @(posedge clk_i) begin
    if (rst_i) begin
        add_result_s2_valid  <= 0;
    end 
    else begin
        if (add_result_s1_valid && pipeline_enable) begin
            for (i_f3 = 0; i_f3 < CONV_ELEMENTS; i_f3 = i_f3 + 1) begin
                add_result_s2_r[i_f3]     <= add_result_s2[i_f3];
            end
            add_result_s2_valid <= 1;
        end 
        else if (pipeline_enable) begin
            add_result_s2_valid <= 0;
        end 
    end
end

//===== Pipeline stage 4 =====
// Produce convolution results
// Update convolution row idx
always_ff @(posedge clk_i) begin
    if (rst_i) begin
        conv_result_valid    <= 0;
        conv_row_idx         <= 0;
        conv_seg_idx         <= 0;
    end 
    else begin
        if (add_result_s2_valid && pipeline_enable) begin
            for (i_f4 = 0; i_f4 < CONV_ELEMENTS; i_f4 = i_f4 + 1) begin
                conv_result_r[conv_seg_idx][i_f4]     <= conv_result[i_f4];
            end
            
            if (conv_seg_idx < (CONV_SEGS - 1)) begin
                conv_seg_idx    <= conv_seg_idx + 1;
            end
            else begin
                conv_seg_idx    <= 0;
                conv_row_idx    <= (conv_row_idx < (KERNEL_WIDTH-1)) ? (conv_row_idx + 1) : 0;
            end
            if (conv_row_idx == (KERNEL_WIDTH - 1)) begin
                conv_result_valid   <= 1;
            end
            else begin
                conv_result_valid   <= 0;
            end
        end 
        else if (pipeline_enable) begin
            conv_result_valid <= 0;
        end 
    end
end

endmodule