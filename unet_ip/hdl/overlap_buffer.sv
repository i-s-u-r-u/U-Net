`timescale 1ns/1ps

module overlap_buffer(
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
parameter NUM_ELEMENTS      = 30;
parameter DATA_WIDTH        = 16;
parameter SEGMENTS          = 5;

//---------------------------------------------------------------------------------------------------------------------
// localparam definitions
//---------------------------------------------------------------------------------------------------------------------
localparam IN_WIDTH         = NUM_ELEMENTS * DATA_WIDTH;
localparam OUT_ELEMENTS     = NUM_ELEMENTS;
localparam OUT_WIDTH        = OUT_ELEMENTS * DATA_WIDTH;

//---------------------------------------------------------------------------------------------------------------------
// type definitions
//---------------------------------------------------------------------------------------------------------------------

//---------------------------------------------------------------------------------------------------------------------
// I/O signals
//---------------------------------------------------------------------------------------------------------------------
//System Signals
input   logic                   clk_i;
input   logic                   rst_i;
//input image
input   logic [IN_WIDTH-1 : 0]  in_vec_i;
input   logic                   in_vec_valid_i;
output  logic                   in_vec_rready_o;
//output image
output  logic [IN_WIDTH-1 : 0]  out_vec_o;
output  logic                   out_vec_valid_o;
input   logic                   out_vec_wready_i;

//---------------------------------------------------------------------------------------------------------------------
// Internal signals
//---------------------------------------------------------------------------------------------------------------------
logic [DATA_WIDTH-1 : 0]        in_vec               [NUM_ELEMENTS];
logic [DATA_WIDTH-1 : 0]        in_vec_seg           [NUM_ELEMENTS];
logic [DATA_WIDTH-1 : 0]        in_vec_row           [SEGMENTS * NUM_ELEMENTS];
logic                           row_result_valid;
logic                           out_result_valid;
logic [DATA_WIDTH-1 : 0]        out_vec             [SEGMENTS][OUT_ELEMENTS];
logic [DATA_WIDTH-1 : 0]        out_vec_cp          [SEGMENTS][OUT_ELEMENTS];


int out_seg_idx_p, seg_idx_1, seg_idx_2;

//---------------------------------------------------------------------------------------------------------------------
// Implementation
//---------------------------------------------------------------------------------------------------------------------
logic pipeline_enable;
assign pipeline_enable  = out_vec_wready_i;
assign in_vec_rready_o  = pipeline_enable;

// //===== Pipeline stage 1 =====
// ReLU operation
always_comb begin
    for (int i_c1 = 0; i_c1 < NUM_ELEMENTS; i_c1++) begin
        in_vec_seg[i_c1] = in_vec[i_c1];
    end
end

always_comb begin
    for (int i_c2 = 0; i_c2 < SEGMENTS; i_c2++) begin
        for (int j_c2 = 0; j_c2 < NUM_ELEMENTS; j_c2++) begin
            out_vec[i_c2][j_c2] = in_vec_row[i_c2 * (NUM_ELEMENTS -2) + j_c2];
        end
    end
end

// Unpack input vector for easy multi-dimensional use
assign in_vec           = {>>{in_vec_i}};
// Pack relu results to output vector
assign out_seg_idx_p    = (seg_idx_2 == 0) ? (SEGMENTS - 1) : (seg_idx_2 - 1);
assign {>>{out_vec_o}}  = out_vec_cp[out_seg_idx_p];
assign out_vec_valid_o  = out_result_valid;


//===== Pipeline stage 1 =====
// Copy the results to output vector
always_ff @(posedge clk_i) begin
    if (rst_i) begin
        row_result_valid <= 0;
        seg_idx_1 <= 0;
    end
    else begin
        if (in_vec_valid_i && pipeline_enable) begin
            for (int i_f1 = 0; i_f1 < NUM_ELEMENTS; i_f1++) begin
                in_vec_row[i_f1 + seg_idx_1 * NUM_ELEMENTS] <= in_vec_seg[i_f1];
            end
            if (seg_idx_1 < (SEGMENTS - 1)) begin
                seg_idx_1 <= seg_idx_1 + 1;
            end
            else begin
                seg_idx_1 <= 0;
            end
            row_result_valid <= 1;
        end else if (pipeline_enable) begin
            row_result_valid <= 0;
        end
    end
end

always_ff @(posedge clk_i) begin
    if (rst_i) begin
        out_result_valid <= 0;
        seg_idx_2 <= 0;
    end
    else begin
        if (row_result_valid && pipeline_enable) begin
            for (int i_f2 = 0; i_f2 < NUM_ELEMENTS; i_f2++) begin
                    out_vec_cp[seg_idx_2][i_f2] <= out_vec[seg_idx_2][i_f2];
                end
                if (seg_idx_2 < (SEGMENTS - 1)) begin
                    seg_idx_2 <= seg_idx_2 + 1;
                end
                else begin
                    seg_idx_2 <= 0;
                end
                out_result_valid <= 1;
        end else if (pipeline_enable) begin
            out_result_valid <= 0;
        end
    end
end

endmodule