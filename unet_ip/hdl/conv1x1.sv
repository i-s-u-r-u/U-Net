// PROJECT      :   ML hardware component library development Project
// PRODUCT      :   conv1x1
// FILE         :   conv1x1.sv
// AUTHOR       :   Yashmi Karunanayake
// DESCRIPTION  :   Convolution 1x1 operation implementation
//
// ************************************************************************************************************************
//
// REVISIONS:
//
//  Date           Developer               Description
//  -----------    --------------------    -----------
//  15-AUG-2025    Yashmi Karunanayake     Creation
//
//*************************************************************************************************************************
`timescale 1ns/1ps

module conv1x1(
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
parameter KERNEL_WIDTH     = 1;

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
logic [DATA_WIDTH-1 : 0]        kernel              [KERNEL_WIDTH];
logic [DATA_WIDTH-1 : 0]        in_vec              [NUM_ELEMENTS];

logic [DATA_WIDTH-1 : 0]        mul_result          [CONV_ELEMENTS];
logic [DATA_WIDTH-1 : 0]        conv_result_r       [MAX_CONV_SEGS][CONV_ELEMENTS];
logic                           conv_result_valid;

// ONLY for debugging
logic [KERNEL_WIDTH][DATA_WIDTH-1 : 0]                 kernel_pkd;   
logic [MAX_CONV_SEGS][CONV_ELEMENTS][DATA_WIDTH-1 : 0] conv_result_r_pkd;        

assign {>>{kernel_pkd}}             = kernel;
assign {>>{conv_result_r_pkd}}      = conv_result_r;
// End debugging

int i_c1, i_f1;
int seg_idx;
int conv_seg_idx_p;
//---------------------------------------------------------------------------------------------------------------------
// Implementation
//---------------------------------------------------------------------------------------------------------------------
logic pipeline_enable;

assign ker_vec_rready_o = 1;
assign pipeline_enable  = out_vec_wready_i;
assign in_vec_rready_o  = ker_vec_valid_r && pipeline_enable;

//===== Pipeline stage 1 =====
// Multiply kernel and input vector elements
// Kernel element will be multiplied by
// all relevant elements of input vector
always_comb begin
        for (i_c1 = 0; i_c1 < NUM_ELEMENTS; i_c1 = i_c1 + 1) begin
            mul_result[i_c1] = kernel[0] * in_vec[i_c1];
        end
end

// Unpack kernel and input vector for easy multi-dimensional use
assign kernel           = {>>{ker_vec_r}};
assign in_vec           = {>>{in_vec_i}};
// Pack convolution results to output vector
assign conv_seg_idx_p   = (seg_idx == 0) ? (CONV_SEGS - 1) : (seg_idx - 1);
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
// Copy the results to output vector
always_ff @(posedge clk_i) begin
    if (rst_i) begin
        conv_result_valid <= 0;
        seg_idx <= 0;
    end
    else begin
        if (in_vec_valid_i && pipeline_enable) begin
            for (i_f1 = 0; i_f1 < CONV_ELEMENTS; i_f1++) begin
                conv_result_r[seg_idx][i_f1] <= mul_result[i_f1];
            end
            if (seg_idx < (CONV_SEGS - 1)) begin
                seg_idx <= seg_idx + 1;
            end
            else begin
                seg_idx <= 0;
            end
            conv_result_valid <= 1;
        end else if (pipeline_enable) begin
            conv_result_valid <= 0;
        end
    end
end

endmodule