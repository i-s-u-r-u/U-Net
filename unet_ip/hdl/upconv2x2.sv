`timescale 1ns/1ps

module upconv2x2(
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

//---------------------------------------------------------------------------------------------------------------------
// parameter definitions
//---------------------------------------------------------------------------------------------------------------------

parameter NUM_ELEMENTS     = 8;
parameter DATA_WIDTH       = 16;
parameter KERNEL_WIDTH     = 2;
parameter STRIDE           = 2;

parameter CONV_SEGS        = 5;

//---------------------------------------------------------------------------------------------------------------------
// localparam definitions
//---------------------------------------------------------------------------------------------------------------------

localparam IN_WIDTH         = NUM_ELEMENTS * DATA_WIDTH;
localparam CONV_ELEMENTS    = NUM_ELEMENTS * KERNEL_WIDTH;
localparam OUT_WIDTH        = CONV_ELEMENTS * DATA_WIDTH;
localparam KERNEL_VEC_WIDTH = KERNEL_WIDTH * KERNEL_WIDTH * DATA_WIDTH;

//---------------------------------------------------------------------------------------------------------------------
// type definitions
//---------------------------------------------------------------------------------------------------------------------
typedef enum logic [1:0] {
    STAGE_IDLE,
    STAGE_ROW1,
    STAGE_ROW2
} stage_t;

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
stage_t                                 current_stage;
logic                                   stage_0_valid;
logic                                   stage_1_valid;
logic [KERNEL_VEC_WIDTH-1 : 0]          ker_vec_r;
logic                                   ker_vec_valid_r;
logic [DATA_WIDTH-1 : 0]                kernel              [KERNEL_WIDTH][KERNEL_WIDTH];
logic [DATA_WIDTH-1 : 0]                in_vec              [NUM_ELEMENTS];

logic [DATA_WIDTH-1 : 0]                mul_result_r1       [CONV_ELEMENTS];
logic [DATA_WIDTH-1 : 0]                mul_result_r2       [CONV_ELEMENTS];
logic [DATA_WIDTH-1 : 0]                upconv_row1         [CONV_SEGS][CONV_ELEMENTS];
logic [DATA_WIDTH-1 : 0]                upconv_row2         [CONV_SEGS][CONV_ELEMENTS];

logic [4:0]                             seg_idx;

// ONLY for debugging
logic [KERNEL_WIDTH][KERNEL_WIDTH][DATA_WIDTH-1 : 0]   kernel_pkd;  
logic [CONV_ELEMENTS][DATA_WIDTH-1 : 0]                mul_result_r1_pkd;
logic [CONV_ELEMENTS][DATA_WIDTH-1 : 0]                mul_result_r2_pkd;
logic [CONV_SEGS][CONV_ELEMENTS][DATA_WIDTH-1 : 0]     upconv_row1_pkd;
logic [CONV_SEGS][CONV_ELEMENTS][DATA_WIDTH-1 : 0]     upconv_row2_pkd;

assign {>>{kernel_pkd}}                 = kernel;
assign {>>{mul_result_r1_pkd}}          = mul_result_r1;
assign {>>{mul_result_r2_pkd}}          = mul_result_r2;
assign {>>{upconv_row1_pkd}}            = upconv_row1;
assign {>>{upconv_row2_pkd}}            = upconv_row2;
// End debugging

int i_c1, i_f1, upconv_seg_idx_p;

//---------------------------------------------------------------------------------------------------------------------
// Implementation
//---------------------------------------------------------------------------------------------------------------------

assign ker_vec_rready_o = 1;

// Ready to accept input only in STAGE_ROW1 and when output is ready
assign in_vec_rready_o  = ker_vec_valid_r && (current_stage == STAGE_ROW1) && out_vec_wready_i;

//===== Combinational Logic: Multiply kernel and input vector elements =====
always_comb begin
    for (i_c1 = 0; i_c1 < NUM_ELEMENTS; i_c1 = i_c1 + 1) begin
        mul_result_r1[2 * i_c1    ] = kernel[0][0] * in_vec[i_c1];
        mul_result_r1[2 * i_c1 + 1] = kernel[0][1] * in_vec[i_c1];
        mul_result_r2[2 * i_c1    ] = kernel[1][0] * in_vec[i_c1];
        mul_result_r2[2 * i_c1 + 1] = kernel[1][1] * in_vec[i_c1];
    end
end

// Unpack kernel and input vector for easy multi-dimensional use
assign kernel           = {>>{ker_vec_r}};
assign in_vec           = {>>{in_vec_i}};

// Pack convolution results to output vector based on current stage
always_comb begin
    if (stage_0_valid) begin
        upconv_seg_idx_p  = (seg_idx == 0) ? (CONV_SEGS - 1) : (seg_idx - 1);
        {>>{out_vec_o}}   = upconv_row1[upconv_seg_idx_p];
    end
    else if (stage_1_valid) begin
        upconv_seg_idx_p  = (seg_idx == 0) ? (CONV_SEGS - 1) : (seg_idx - 1);
        {>>{out_vec_o}}   = upconv_row2[upconv_seg_idx_p];
    end
end

// Output valid signal
assign out_vec_valid_o = stage_0_valid || stage_1_valid;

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

//===== Stage Control and Processing =====
always_ff @(posedge clk_i) begin
    if (rst_i) begin
        current_stage     <= STAGE_IDLE;
        stage_0_valid     <= 0;
        stage_1_valid     <= 0;
        seg_idx           <= 0;
    end 
    else begin
        case (current_stage)
            STAGE_IDLE: begin
                seg_idx <= 0;
                if (ker_vec_valid_r) begin
                    current_stage <= STAGE_ROW1;
                end
            end
            
            STAGE_ROW1: begin
                // Accept input segments and process them
                if (in_vec_valid_i && out_vec_wready_i) begin
                    // Store both rows of results
                    for (i_f1 = 0; i_f1 < CONV_ELEMENTS; i_f1 = i_f1 + 1) begin
                        upconv_row1[seg_idx][i_f1] <= mul_result_r1[i_f1];
                        upconv_row2[seg_idx][i_f1] <= mul_result_r2[i_f1];
                    end
                    
                    if (seg_idx < CONV_SEGS) begin
                        seg_idx <= seg_idx + 1;
                    end
                    stage_0_valid <= 1;
                    stage_1_valid <= 0;
                    // Move to STAGE_ROW2 when all segments are processed
                    if (seg_idx == (CONV_SEGS - 1)) begin
                        current_stage <= STAGE_ROW2;
                        seg_idx       <= 0;
                    end
                end else if (out_vec_wready_i) begin
                    stage_0_valid <= 0;
                    stage_1_valid <= 0;
                end
            end
            
            STAGE_ROW2: begin
                // Output row2 segments (no input accepted)
                if (out_vec_wready_i) begin
                    if (seg_idx < (CONV_SEGS - 1)) begin
                        seg_idx <= seg_idx + 1;
                    end
                    else begin
                        // All segments of row2 are sent, go back to STAGE_ROW1
                        current_stage <= STAGE_ROW1;
                        seg_idx       <= 0;
                    end
                    stage_0_valid     <= 0;
                    stage_1_valid     <= 1;
                end
            end
            
            default: begin
                current_stage <= STAGE_IDLE;
            end
        endcase
    end
end

endmodule