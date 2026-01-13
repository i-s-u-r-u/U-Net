// ************************************************************************************************************************
//
// Copyright(C) 2025 ACCELR
// All rights reserved.
//
// THIS IS UNPUBLISHED PROPRIETARY SOURCE CODE OF
// ACCELER LOGIC (PVT) LTD, SRI LANKA.
//
// This copy of the Source Code is intended for ACCELR's internal use only and is
// intended for view by persons duly authorized by the management of ACCELR. No
// part of this file may be reproduced or distributed in any form or by any
// means without the written approval of the Management of ACCELR.
//
// ACCELR, Sri Lanka            https://accelr.lk
// No 175/95, John Rodrigo Mw,  info@accelr.net
// Katubedda, Sri Lanka         +94 77 3166850
//
// ************************************************************************************************************************
//
// PROJECT      :   ML hardware component library development Project
// PRODUCT      :   conv3x3
// FILE         :   conv3x3.sv
// AUTHOR       :   Upul Ekanayaka
// DESCRIPTION  :   Convolution(2D) 3x3 operation implementation
//
// ************************************************************************************************************************
//
// REVISIONS:
//
//  Date           Developer               Description
//  -----------    --------------------    -----------
//  27-MAR-2025    Upul Ekanayaka          Creation
//
//*************************************************************************************************************************
`timescale 1ns/1ps

module conv3x3_dsp(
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
parameter CONV_SEGS        = 5;

//---------------------------------------------------------------------------------------------------------------------
// localparam definitions
//---------------------------------------------------------------------------------------------------------------------
localparam KERNEL_WIDTH     = 3;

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

logic                           mul_in_ready        [KERNEL_WIDTH] [CONV_ELEMENTS];
logic [DATA_WIDTH-1 : 0]        mul_result_r        [KERNEL_WIDTH] [CONV_ELEMENTS];
logic                           mul_result_valid    [KERNEL_WIDTH] [CONV_ELEMENTS];
logic                           add_result_s1_ready [CONV_ELEMENTS];
logic [DATA_WIDTH-1 : 0]        add_result_s1_r     [CONV_ELEMENTS];
logic                           add_result_s1_valid [CONV_ELEMENTS];
logic [DATA_WIDTH-1 : 0]        mul2add_result_r    [CONV_ELEMENTS];
logic                           add_result_s2_ready [CONV_ELEMENTS];
// logic [DATA_WIDTH-1 : 0]        add_result_s2       [CONV_ELEMENTS];
logic [DATA_WIDTH-1 : 0]        add_result_s2_r     [CONV_ELEMENTS];
logic                           add_result_s2_valid [CONV_ELEMENTS];
logic                           conv_result_ready   [CONV_ELEMENTS];
logic [DATA_WIDTH-1 : 0]        conv_result         [CONV_ELEMENTS];
logic [DATA_WIDTH-1 : 0]        conv_result_seg     [CONV_ELEMENTS];
logic [DATA_WIDTH-1 : 0]        conv_result_r       [MAX_CONV_SEGS][CONV_ELEMENTS];
logic                           conv_result_valid   [CONV_ELEMENTS];
logic                           out_result_valid;

// ONLY for debugging
//logic [KERNEL_WIDTH][KERNEL_WIDTH][DATA_WIDTH-1 : 0]   kernel_pkd;  
//logic [KERNEL_WIDTH][CONV_ELEMENTS]                    mul_in_ready_pkd;            
//logic [KERNEL_WIDTH][CONV_ELEMENTS][DATA_WIDTH-1 : 0]  mul_result_r_pkd;
//logic [KERNEL_WIDTH][CONV_ELEMENTS]                    mul_result_valid_pkd;
//logic [CONV_ELEMENTS]                                  add_result_s1_ready_pkd;
//logic [CONV_ELEMENTS][DATA_WIDTH-1 : 0]                add_result_s1_r_pkd;
//logic [CONV_ELEMENTS]                                  add_result_s1_valid_pkd;
//logic [CONV_ELEMENTS][DATA_WIDTH-1 : 0]                add_result_s2_r_pkd;

// assign {>>{kernel_pkd}}                 = kernel;
// assign {>>{mul_in_ready_pkd}}           = mul_in_ready;
// assign {>>{mul_result_r_pkd}}           = mul_result_r;
// assign {>>{mul_result_valid_pkd}}       = mul_result_valid;
// assign {>>{add_result_s1_ready_pkd}}    = add_result_s1_ready;
// assign {>>{add_result_s1_r_pkd}}        = add_result_s1_r;
// assign {>>{add_result_s1_valid_pkd}}    = add_result_s1_valid;
// assign {>>{add_result_s2_r_pkd}}        = add_result_s2_r;
// End debugging

int i_c4, i_f1, i_f2, i_f3, i_f4, j_f1;
int ker_row_idx;
int ker_seg_idx;
int conv_row_idx;
int conv_seg_idx;
int conv_seg_idx_p;
//---------------------------------------------------------------------------------------------------------------------
// Implementation
//---------------------------------------------------------------------------------------------------------------------
assign ker_vec_rready_o = 1;
assign in_vec_rready_o  = ker_vec_valid_r & mul_in_ready[0][0];

//===== Pipeline stage 1 =====
// Multiply kernel and input vector elements
// Each kernel element in a given row, will be multiplied by
// all relevant elements of input vector
// eg: first kernel element is multiplied with input vector element 0 to size-2
// so, there will be KERNEL_WIDTH number of mul_result arrays
generate
    genvar ker_col_idx, i_g1;
    for (ker_col_idx = 0; ker_col_idx < KERNEL_WIDTH; ker_col_idx = ker_col_idx + 1) begin : gen_mul_k
        for (i_g1 = ker_col_idx; i_g1 < (CONV_ELEMENTS + ker_col_idx); i_g1 = i_g1 + 1) begin : gen_mul_i
            dsp_unit #(
                .DATA_WIDTH(DATA_WIDTH),
                .LATENCY(4),
                .OP_TYPE("MUL")
            ) mul_inst (
                .clk_i      (clk_i),
                .rst_i      (rst_i),
                .in_valid   (in_vec_valid_i),
                .in_ready   (mul_in_ready[ker_col_idx][i_g1-ker_col_idx]),
                .in_a       (kernel[ker_row_idx][ker_col_idx]),
                .in_b       (in_vec[i_g1]),
                .out_valid  (mul_result_valid[ker_col_idx][i_g1-ker_col_idx]),
                .out_ready  (1'b1),
                .out_c      (mul_result_r[ker_col_idx][i_g1-ker_col_idx])
            );
        end
    end
endgenerate

//===== Pipeline stage 2 =====
// Each multiply result pair is added together and create add stage 1 results
generate
    genvar i_g2;
    for (i_g2 = 0; i_g2 < CONV_ELEMENTS; i_g2 = i_g2 + 1) begin : gen_add_s1
        dsp_unit #(
            .DATA_WIDTH(DATA_WIDTH),
            .LATENCY(4),
            .OP_TYPE("ADD")
        ) add_s1_inst (
            .clk_i      (clk_i),
            .rst_i      (rst_i),
            .in_valid   (mul_result_valid[0][0]),
            .in_ready   (add_result_s1_ready[i_g2]),
            .in_a       (mul_result_r[0][i_g2]),
            .in_b       (mul_result_r[1][i_g2]),
            .out_valid  (add_result_s1_valid[i_g2]),
            .out_ready  (1'b1),
            .out_c      (add_result_s1_r[i_g2])
        );
    end
endgenerate

//===== Pipeline stage 3 =====
// Each add stage 1 result is added with remaining multiply result element
// This completes accumulation of results of one kernel row
generate
    genvar i_g3;
    for (i_g3 = 0; i_g3 < CONV_ELEMENTS; i_g3 = i_g3 + 1) begin : gen_add_s2
        dsp_unit #(
            .DATA_WIDTH(DATA_WIDTH),
            .LATENCY(4),
            .OP_TYPE("ADD")
        ) add_s2_inst (
            .clk_i      (clk_i),
            .rst_i      (rst_i),
            .in_valid   (add_result_s1_valid[0]),
            .in_ready   (add_result_s2_ready[i_g3]),
            .in_a       (add_result_s1_r[i_g3]),
            .in_b       (mul2add_result_r[i_g3]),
            .out_valid  (add_result_s2_valid[i_g3]),
            .out_ready  (1'b1),
            .out_c      (add_result_s2_r[i_g3])
        );
    end
endgenerate

//===== Pipeline stage 4 =====
// Each add stage 2 result is accumulated to convolution results array element
// If it's the first row of result convolution, then accumulation carry forward 
// should be zero
always_comb begin
    for (i_c4 = 0; i_c4 < CONV_ELEMENTS; i_c4 = i_c4 + 1) begin
        conv_result_seg[i_c4] = (conv_row_idx == 0) ? 0 : conv_result_r[conv_seg_idx][i_c4];
    end
end
generate
    genvar i_g4;
    for (i_g4 = 0; i_g4 < CONV_ELEMENTS; i_g4 = i_g4 + 1) begin : gen_add_conv
        dsp_unit #(
            .DATA_WIDTH(DATA_WIDTH),
            .LATENCY(4),
            .OP_TYPE("ADD")
        ) add_conv_inst (
            .clk_i      (clk_i),
            .rst_i      (rst_i),
            .in_valid   (add_result_s2_valid[0]),
            .in_ready   (conv_result_ready[i_g4]),
            .in_a       (add_result_s2_r[i_g4]),
            .in_b       (conv_result_seg[i_g4]),
            .out_valid  (conv_result_valid[i_g4]),
            .out_ready  (1'b1),
            .out_c      (conv_result[i_g4])
        );
    end
endgenerate

// Unpack kernel and input vector for easy multi-dimensional use
assign kernel           = {>>{ker_vec_r}};
assign in_vec           = {>>{in_vec_i}};
// Pack convolution results to output vector
assign conv_seg_idx_p   = (conv_seg_idx == 0) ? (CONV_SEGS - 1) : (conv_seg_idx - 1);
assign {>>{out_vec_o}}  = conv_result_r[conv_seg_idx_p];
assign out_vec_valid_o  = out_result_valid;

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
    end 
    else begin
        if (mul_result_valid[0][0]) begin
            if (ker_seg_idx < (CONV_SEGS - 1)) begin
                ker_seg_idx    <= ker_seg_idx + 1;
            end
            else begin
                ker_seg_idx    <= 0;
                ker_row_idx    <= (ker_row_idx < (KERNEL_WIDTH-1)) ? (ker_row_idx + 1) : 0;
            end
        end
    end
end

//===== Pipeline stage 2 =====
// Produce add stage 1 results
// Shift remaining multiply results to mul2add array
always_ff @(posedge clk_i) begin
    if (rst_i) begin

    end 
    else begin
        if (mul_result_valid[0][0]) begin
            for (i_f2 = 0; i_f2 < CONV_ELEMENTS; i_f2 = i_f2 + 1) begin
                mul2add_result_r[i_f2] <= mul_result_r[2][i_f2];
            end
        end 
    end
end

//===== Pipeline stage 3 =====
// Produce add stage 2 results
// dsp unit output gives stage 2 results

//===== Pipeline stage 4 =====
// Produce convolution results
// Update convolution row idx
always_ff @(posedge clk_i) begin
    if (rst_i) begin
        out_result_valid     <= 0;
        conv_row_idx         <= 0;
        conv_seg_idx         <= 0;
    end 
    else begin
        if (conv_result_valid[0]) begin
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
                out_result_valid   <= 1;
            end
            else begin
                out_result_valid   <= 0;
            end
        end 
        else begin
            out_result_valid <= 0;
        end 
    end
end

endmodule