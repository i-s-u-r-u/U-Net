// PROJECT      :   ML hardware component library development Project
// PRODUCT      :   relu_axis
// FILE         :   relu_axis.sv
// AUTHOR       :   Yashmi Karunanayake
// DESCRIPTION  :   Relu function AXI Streaming interface wrapper implementation
//
// ************************************************************************************************************************
//
// REVISIONS:
//
//  Date           Developer               Description
//  -----------    --------------------    -----------
//  24-Jul-2025    Yashmi Karunanayake     Creation
//
//*************************************************************************************************************************
`timescale 1ns/1ps

module relu_axis(
    //System Signals
    clk_i,
    rst_i,
    //Control Signals
    start_i,
    done_o,
    //Input AXI-S control
    in_mem_req_o,
    in_mem_req_done_i,
    //Input AXI-S data
    s_axis_tdata_i,
    s_axis_tvalid_i,
    s_axis_tready_o,
    //Output AXI-S control
    out_mem_req_o,
    out_mem_req_done_i,
    //Output AXI-S data
    m_axis_tdata_o,
    m_axis_tvalid_o,
    m_axis_tready_i
);

//---------------------------------------------------------------------------------------------------------------------
// Global constant headers
//---------------------------------------------------------------------------------------------------------------------
// None

//---------------------------------------------------------------------------------------------------------------------
// parameter definitions
//---------------------------------------------------------------------------------------------------------------------
parameter NUM_ELEMENTS      = 32;
parameter DATA_WIDTH        = 16;

parameter NUM_IN_ROWS       = 126;
parameter NUM_IN_COLS       = 128;

parameter THRESHOLD          = 32767;   // ReLU threshold

// parameter int Q_MIN         = 1;             // Quantized minimum
// parameter int Q_MAX         = 2625;              // Quantized maximum

//---------------------------------------------------------------------------------------------------------------------
// localparam definitions
//---------------------------------------------------------------------------------------------------------------------
localparam IN_WIDTH          = NUM_ELEMENTS * DATA_WIDTH;
localparam OUT_ELEMENTS      = NUM_ELEMENTS;
localparam OUT_WIDTH         = OUT_ELEMENTS * DATA_WIDTH;
parameter NUM_OUT_ROWS       = NUM_IN_ROWS;
parameter NUM_OUT_COLS       = NUM_IN_COLS;
parameter SEGMENTS          = $ceil(real'(NUM_OUT_COLS)/real'(OUT_ELEMENTS));

localparam BYTES_PER_ELEM    = DATA_WIDTH/8;
localparam IN_IMAGE_SIZE     = NUM_IN_ROWS * NUM_IN_COLS * BYTES_PER_ELEM;
localparam OUT_FM_SIZE       = NUM_OUT_ROWS * NUM_OUT_COLS * BYTES_PER_ELEM;
//---------------------------------------------------------------------------------------------------------------------
// type definitions
//---------------------------------------------------------------------------------------------------------------------
typedef enum logic [0:0] {
    IDLE,
    STREAM_DATA
} state_t;
//---------------------------------------------------------------------------------------------------------------------
// I/O signals
//---------------------------------------------------------------------------------------------------------------------
//System Signals
input   logic                           clk_i;
input   logic                           rst_i;
//Control Signals
input   logic                           start_i;
output  logic                           done_o;
//Input AXI-S control
output  logic                           in_mem_req_o;
input   logic                           in_mem_req_done_i;
//Input AXI-S data
input   logic [IN_WIDTH-1 : 0]          s_axis_tdata_i;
input   logic                           s_axis_tvalid_i;
output  logic                           s_axis_tready_o;
//Output AXI-S control
output  logic                           out_mem_req_o;
input   logic                           out_mem_req_done_i;
//Output AXI-S data
output  logic [OUT_WIDTH-1 : 0]         m_axis_tdata_o;
output  logic                           m_axis_tvalid_o;
input   logic                           m_axis_tready_i;
//---------------------------------------------------------------------------------------------------------------------
// Internal signals
//---------------------------------------------------------------------------------------------------------------------
state_t                                 state;
logic [IN_WIDTH-1:0]                    in_vec;
logic                                   in_vec_valid;
logic                                   in_vec_rready;
logic [OUT_WIDTH-1:0]                   out_vec;
logic                                   out_vec_valid;
logic                                   out_vec_wready;
//---------------------------------------------------------------------------------------------------------------------
// Implementation
//---------------------------------------------------------------------------------------------------------------------
// assign s_axis_tready_o = in_vec_rready & m_axis_tready_i & s_axis_tvalid_i;
assign s_axis_tready_o = in_vec_rready & m_axis_tready_i;
assign out_vec_wready  = m_axis_tready_i;

always_ff @(posedge clk_i) begin
    if (rst_i) begin
        done_o              <= 0;
        in_mem_req_o        <= 0;
        out_mem_req_o       <= 0;
        m_axis_tdata_o      <= 0;
        m_axis_tvalid_o     <= 0;

        state               <= IDLE;
    end
    else begin
        unique case (state)
            // IDLE: begin
            //     done_o <= 0;
            //     if (start_i) begin
            //         //request kernel data
            //         in_mem_addr_o   <= KERNEL_MEM_BASE;
            //         in_mem_size_o   <= KERNEL_SIZE;
            //         in_mem_req_o    <= 1;  

            //         state <= LOAD_KERNEL;
            //     end
            // end
            IDLE : begin
                in_mem_req_o <= 0;
                done_o <= 0;
                if (start_i) begin
                    //request input image data
                    in_mem_req_o    <= 1;  
                    //request output feature map data at the same time
                    out_mem_req_o   <= 1;

                    state           <= STREAM_DATA;
                end
            end
            STREAM_DATA : begin
                in_mem_req_o    <= 0;
                out_mem_req_o   <= 0;
                //forward input image data to conv3x3 module
                if (s_axis_tvalid_i && in_vec_rready) begin
                    in_vec          <= s_axis_tdata_i;
                    in_vec_valid    <= 1;
                end
                else if (in_vec_rready) begin
                    in_vec_valid    <= 0;
                end
                //send the output from conv3x3 outside
                if (out_vec_valid && m_axis_tready_i) begin
                    m_axis_tdata_o  <= out_vec;
                    m_axis_tvalid_o <= 1;
                end
                else if (m_axis_tready_i) begin
                    m_axis_tvalid_o <= 0;
                end
                //complete at the output send is done
                if (out_mem_req_done_i) begin
                    done_o          <= 1;

                    state           <= IDLE;
                end
            end
            default : begin
                state <= IDLE;
            end
        endcase
    end
end

    // DUT Instantiation

relu  #(
    .NUM_ELEMENTS   (NUM_ELEMENTS),
    .DATA_WIDTH     (DATA_WIDTH),
    .SEGMENTS       (SEGMENTS),
    .THRESHOLD      (THRESHOLD)
)
inst_relu
(
    .clk_i(clk_i),
    .rst_i(rst_i),
    .in_vec_i(in_vec),
    .in_vec_valid_i(in_vec_valid),
    .in_vec_rready_o(in_vec_rready),
    .out_vec_o(out_vec),
    .out_vec_valid_o(out_vec_valid),
    .out_vec_wready_i(out_vec_wready)
);

endmodule