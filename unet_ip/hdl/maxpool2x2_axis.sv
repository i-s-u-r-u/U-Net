// PROJECT      :   ML hardware component library development Project
// PRODUCT      :   maxpool2x2_axis
// FILE         :   maxpool2x2_axis.sv
// AUTHOR       :   Yashmi Karunanayake
// DESCRIPTION  :   Maxpool 2x2 AXI Streaming interface wrapper implementation
//
// ************************************************************************************************************************
//
// REVISIONS:
//
//  Date           Developer               Description
//  -----------    --------------------    -----------
//  22-MAY-2025    Yashmi Karunanayake     Creation
//
//*************************************************************************************************************************
`timescale 1ns/1ps

module maxpool2x2_axis(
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
parameter POOL_SIZE         = 2; 
parameter STRIDE            = 2; 

parameter ADDR_WIDTH        = 64;
parameter MEM_SZ_WIDTH      = 32;

parameter NUM_IN_ROWS       = 128;
parameter NUM_IN_COLS       = 128;

//---------------------------------------------------------------------------------------------------------------------
// localparam definitions
//---------------------------------------------------------------------------------------------------------------------
localparam IN_WIDTH          = NUM_ELEMENTS * DATA_WIDTH;
localparam OUT_ELEMENTS      = ((NUM_ELEMENTS - POOL_SIZE) / STRIDE) +1;
localparam OUT_WIDTH         = OUT_ELEMENTS * DATA_WIDTH;
localparam POOL_VEC_WIDTH    = POOL_SIZE * POOL_SIZE * DATA_WIDTH;
parameter SEGMENTS           = 4;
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

logic [OUT_WIDTH-1:0]                   horizontal_out_vec;
logic                                   horizontal_out_vec_valid;
logic                                   horizontal_out_vec_wready;
//---------------------------------------------------------------------------------------------------------------------
// Implementation
//---------------------------------------------------------------------------------------------------------------------
assign s_axis_tready_o = in_vec_rready;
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
            IDLE: begin
                in_mem_req_o <= 0;
                done_o <= 0;
                if (start_i) begin
                    // Request input image data
                    in_mem_req_o    <= 1;  
                    // Request output feature map data
                    out_mem_req_o   <= 1;

                    state           <= STREAM_DATA;
                end
            end
            STREAM_DATA : begin
                in_mem_req_o    <= 0;
                out_mem_req_o   <= 0;
                //forward input image data to maxpool2x2 module
                if (s_axis_tvalid_i && in_vec_rready) begin
                    in_vec          <= s_axis_tdata_i;
                    in_vec_valid    <= 1;
                end
                else if (in_vec_rready) begin
                    in_vec_valid    <= 0;
                end
                //send the output from maxpool2x2 outside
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

horizontal_comparator #(
    .NUM_ELEMENTS      (NUM_ELEMENTS),
    .DATA_WIDTH        (DATA_WIDTH),
    .POOL_SIZE         (POOL_SIZE),
    .STRIDE            (STRIDE)
) horizontal_comp_inst (
    .clk_i                  (clk_i),
    .rst_i                  (rst_i),
    .in_vec_i               (in_vec),
    .in_vec_valid_i         (in_vec_valid),
    .in_vec_rready_o        (in_vec_rready),
    .out_vec_o              (horizontal_out_vec),
    .out_vec_valid_o        (horizontal_out_vec_valid),
    .out_vec_wready_i       (horizontal_out_vec_wready)
);

vertical_comparator #(
    .DATA_WIDTH         (DATA_WIDTH                     ),
    .NUM_ELEMENTS       (OUT_ELEMENTS                   ),
    .IMAGE_WIDTH        (OUT_ELEMENTS* SEGMENTS         )
) vertical_comp_inst (
    .clk                    (clk_i                      ),
    .rst_n                  (~rst_i                     ),
    .s_axis_tdata           (horizontal_out_vec         ),
    .s_axis_tvalid          (horizontal_out_vec_valid   ),
    .s_axis_tready          (horizontal_out_vec_wready  ),
    .m_axis_tdata           (out_vec                    ),
    .m_axis_tvalid          (out_vec_valid              ),
    .m_axis_tready          (out_vec_wready             )
);

endmodule