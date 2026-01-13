`timescale 1ns/1ps

module v_adder_axis(
    //System Signals
    clk_i,
    rst_i,
    //Control Signals
    start_i,
    done_o,
    //Input AXI-S control
    in_mem_A_req_o,
    in_mem_A_req_done_i,
    //Input AXI-S data
    s_A_axis_tdata_i,
    s_A_axis_tvalid_i,
    s_A_axis_tready_o,
    //Input AXI-S control
    in_mem_B_req_o,
    in_mem_B_req_done_i,
    //Input AXI-S data
    s_B_axis_tdata_i,
    s_B_axis_tvalid_i,
    s_B_axis_tready_o,
    //Output AXI-S control
    out_mem_req_o,
    out_mem_req_done_i,
    //Output AXI-S data
    m_axis_tdata_o,
    m_axis_tvalid_o,
    m_axis_tready_i
);

//---------------------------------------------------------------------------------------------------------------------
// parameter definitions
//---------------------------------------------------------------------------------------------------------------------
parameter C_AXIS_TDATA_WIDTH = 512; // Data width of both input and output data
parameter C_ADDER_BIT_WIDTH  = 16;

//---------------------------------------------------------------------------------------------------------------------
// localparam definitions
//---------------------------------------------------------------------------------------------------------------------

localparam integer NUM_ELEMENTS = C_AXIS_TDATA_WIDTH / C_ADDER_BIT_WIDTH;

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
output  logic                           in_mem_A_req_o;
input   logic                           in_mem_A_req_done_i;
//Input AXI-S data
input   logic [C_AXIS_TDATA_WIDTH-1 : 0] s_A_axis_tdata_i;
input   logic                           s_A_axis_tvalid_i;
output  logic                           s_A_axis_tready_o;
//Input AXI-S control
output  logic                           in_mem_B_req_o;
input   logic                           in_mem_B_req_done_i;
//Input AXI-S data
input   logic [C_AXIS_TDATA_WIDTH-1 : 0] s_B_axis_tdata_i;
input   logic                           s_B_axis_tvalid_i;
output  logic                           s_B_axis_tready_o;
//Output AXI-S control
output  logic                           out_mem_req_o;
input   logic                           out_mem_req_done_i;
//Output AXI-S data
output  logic [C_AXIS_TDATA_WIDTH-1 : 0] m_axis_tdata_o;
output  logic                           m_axis_tvalid_o;
input   logic                           m_axis_tready_i;
//---------------------------------------------------------------------------------------------------------------------
// Internal signals
//---------------------------------------------------------------------------------------------------------------------
state_t                                 state;
logic [C_AXIS_TDATA_WIDTH-1:0]          in_vec_A;
logic                                   in_vec_A_valid;
logic                                   in_vec_rready;
logic [C_AXIS_TDATA_WIDTH-1:0]          in_vec_B;
logic                                   in_vec_B_valid;
logic [C_AXIS_TDATA_WIDTH-1:0]          out_vec;
logic                                   out_vec_valid;
logic                                   out_vec_wready;
logic                                   s_B_axis_tready_o_reg;

logic [C_AXIS_TDATA_WIDTH-1:0]          buffered_A_tdata;
logic                                   buffered_A_tvalid;
logic                                   ready_to_buffer_A;

logic [C_AXIS_TDATA_WIDTH-1:0]          buffered_B_tdata;
logic                                   buffered_B_tvalid;
logic                                   ready_to_buffer_B;
//---------------------------------------------------------------------------------------------------------------------
// Implementation
//---------------------------------------------------------------------------------------------------------------------

assign s_A_axis_tready_o = ready_to_buffer_A;
assign s_B_axis_tready_o = ready_to_buffer_B;
assign out_vec_wready    = m_axis_tready_i;

always_ff @(posedge clk_i) begin
    if (rst_i) begin
        done_o              <= 0;
        in_mem_A_req_o      <= 0;
        in_mem_B_req_o      <= 0;
        out_mem_req_o       <= 0;
        m_axis_tdata_o      <= 0;
        m_axis_tvalid_o     <= 0;

        state               <= IDLE;
    end
    else begin
        unique case (state)
            IDLE : begin
                in_mem_A_req_o <= 0;
                in_mem_B_req_o <= 0;
                done_o         <= 0;

                if (start_i) begin
                    //request input image data
                    in_mem_A_req_o  <= 1;  
                    in_mem_B_req_o  <= 1; 
                    //request output feature map data at the same time
                    out_mem_req_o   <= 1;

                    state           <= STREAM_DATA;
                end
            end
            STREAM_DATA : begin
                in_mem_A_req_o  <= 0;
                in_mem_B_req_o  <= 0;
                out_mem_req_o   <= 0;

                if (s_A_axis_tvalid_i && ready_to_buffer_A) begin
                    in_vec_A          <= s_A_axis_tdata_i;
                    in_vec_A_valid    <= 1;
                end else if (ready_to_buffer_A) begin
                    in_vec_A_valid    <= 0;
                end
                
                if (s_B_axis_tvalid_i && ready_to_buffer_B) begin
                    in_vec_B          <= s_B_axis_tdata_i;
                    in_vec_B_valid    <= 1;
                end else if (ready_to_buffer_B) begin
                    in_vec_B_valid    <= 0;
                end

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

axis_fifo #(
    .DATA_WIDTH(C_AXIS_TDATA_WIDTH),
    .FIFO_DEPTH(16)
) relu_to_vadd_fifo (
    .aclk                   ( clk_i                  ),
    .aresetn                ( ~rst_i                 ),
    .s_axis_tdata           ( in_vec_A               ),
    .s_axis_tvalid          ( in_vec_A_valid         ),
    .s_axis_tready          ( ready_to_buffer_A      ),
    .m_axis_tdata           ( buffered_A_tdata       ),
    .m_axis_tvalid          ( buffered_A_tvalid      ),
    .m_axis_tready          ( in_vec_rready          )
);

axis_fifo #(
    .DATA_WIDTH(C_AXIS_TDATA_WIDTH),
    .FIFO_DEPTH(16)
) mem_to_vadd_fifo (
    .aclk                   ( clk_i                  ),
    .aresetn                ( ~rst_i                 ),
    .s_axis_tdata           ( in_vec_B               ),
    .s_axis_tvalid          ( in_vec_B_valid         ),
    .s_axis_tready          ( ready_to_buffer_B     ),
    .m_axis_tdata           ( buffered_B_tdata       ),
    .m_axis_tvalid          ( buffered_B_tvalid      ),
    .m_axis_tready          ( in_vec_rready          )
);

// DUT Instantiation
v_adder  #(
    .NUM_ELEMENTS   (NUM_ELEMENTS),
    .DATA_WIDTH     (C_ADDER_BIT_WIDTH)
)
inst_v_adder
(
    .clk_i            (clk_i),
    .rst_i            (rst_i),
    .in_vec_A_i       (buffered_A_tdata),
    .in_vec_A_valid_i (buffered_A_tvalid),
    .in_vec_rready_o  (in_vec_rready),
    .in_vec_B_i       (buffered_B_tdata),
    .in_vec_B_valid_i (buffered_B_tvalid),
    .out_vec_o        (out_vec),
    .out_vec_valid_o  (out_vec_valid),
    .out_vec_wready_i (out_vec_wready)
);

endmodule