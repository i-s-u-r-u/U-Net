`timescale 1ns/1ps

module top_reorder #(
  parameter integer S_AXIS_DATA_WIDTH = 256,
  parameter integer M_AXIS_DATA_WIDTH = 256
)(
  input  wire                              clk,
  input  wire                              rst_n,
  // S_AXIS slave interface - Input Data
  input  wire [S_AXIS_DATA_WIDTH-1:0]      s_axis_in_tdata_i,
  input  wire                              s_axis_in_tvalid_i,
  output wire                              s_axis_in_tready_o,
  input  wire                              s_axis_in_tlast_i,
  // M_AXIS master interface - Output Data
  output wire [M_AXIS_DATA_WIDTH-1:0]      m_axis_tdata_o,
  output wire                              m_axis_tvalid_o,
  input  wire                              m_axis_tready_i,
  output wire                              m_axis_tlast_o,

  // Control Signals
  output wire                              in_mem_req_o,
  input  wire                              in_mem_req_done_i,

  output wire                              out_mem_req_o,
  input  wire                              out_mem_req_done_i,

  input  wire                              master_start,
  output wire                              idle,
  output wire                              ready,
  output wire                              done
);

timeunit 1ps;
timeprecision 1ps;

// Parameters
parameter NUM_ELEMENTS      = 16;
parameter DATA_WIDTH        = 16;
parameter NUM_IN_ROWS       = 64;
parameter NUM_IN_COLS       = 64;
// Overlap buffer output parameters
parameter NUM_OUT_ROWS      = (NUM_IN_ROWS - 2) * 3;
// Sliding FIFO parameters
parameter FIFO_DEPTH        = 32;
parameter FIFO_WIN          = 15;
parameter FIFO_STRIDE       = 5;

localparam integer LP_NUM_EXAMPLES = 1;

// Internal signals
logic                       areset = 1'b0;
logic [LP_NUM_EXAMPLES-1:0] done_i;
logic [LP_NUM_EXAMPLES-1:0] done_r = {LP_NUM_EXAMPLES{1'b0}};

// Pulse generation
logic                       master_start_r = 1'b0;
logic                       master_start_pulse;

// Skid Buffer Signals
// Signals between conv3x3 and relu
logic [NUM_ELEMENTS*DATA_WIDTH-1 : 0]       overlap_out_data;
logic                                       overlap_out_valid;
logic                                       overlap_out_ready;

logic [NUM_ELEMENTS*DATA_WIDTH-1 : 0]       skid_to_sliding_fifo_data;
logic                                       skid_to_sliding_fifo_valid;
logic                                       skid_to_sliding_fifo_ready;

// Sliding FIFO Signals
logic                                       fifo_full;
logic                                       fifo_empty;
logic                                       overlap_done;

logic                                       overlap_mem_req_done;
logic                                       sliding_fifo_mem_req_done;

// Register reset
always @(posedge clk) begin
  areset <= ~rst_n;
end

// Pulse generation for sequencer start
always @(posedge clk) begin
  master_start_r   <= master_start;
end
assign master_start_pulse     = master_start & ~master_start_r;

// Done logic
always @(posedge clk) begin
  if (areset) begin
    done_r <= '0;
  end
  else begin
    done_r <= (master_start_pulse | done) ? '0 : done_r | done;
  end
end

// Overlap Buffer Instance
overlap_buffer_axis #(
    .NUM_ELEMENTS           ( NUM_ELEMENTS          ),
    .DATA_WIDTH             ( DATA_WIDTH            ),
    .NUM_IN_ROWS            ( NUM_IN_ROWS           ),
    .NUM_IN_COLS            ( NUM_IN_COLS           )
) inst_overlap_buffer (
    .clk_i                  ( clk                   ),
    .rst_i                  ( areset                ),
    .start_i                ( master_start_pulse    ),
    .done_o                 ( overlap_done          ),
    .in_mem_req_o           ( in_mem_req_o          ),
    .in_mem_req_done_i      ( in_mem_req_done_i     ),
    .s_axis_tdata_i         ( s_axis_in_tdata_i     ),
    .s_axis_tvalid_i        ( s_axis_in_tvalid_i    ),
    .s_axis_tready_o        ( s_axis_in_tready_o    ),
    .out_mem_req_o          ( out_mem_req_o         ),
    .out_mem_req_done_i     ( overlap_mem_req_done  ),  
    .m_axis_tdata_o         ( overlap_out_data      ),
    .m_axis_tvalid_o        ( overlap_out_valid     ),
    .m_axis_tready_i        ( overlap_out_ready     )
);

skid_buffer #(
    .DATA_WIDTH             ( NUM_ELEMENTS*DATA_WIDTH        )
) inst_overlap_to_sliding_fifo_skid (
    .clk                    ( clk                            ),
    .rstn                   ( ~areset                        ),
    .s_data                 ( overlap_out_data               ),
    .s_valid                ( overlap_out_valid              ),
    .s_ready                ( overlap_out_ready              ),
    .m_data                 ( skid_to_sliding_fifo_data      ),
    .m_valid                ( skid_to_sliding_fifo_valid     ),
    .m_ready                ( skid_to_sliding_fifo_ready     )
);

// Sliding FIFO Instance
sliding_fifo #(
    .DATA_WIDTH             ( NUM_ELEMENTS*DATA_WIDTH           ),
    .NUM_ROWS               ( NUM_OUT_ROWS                      ),
    .DEPTH                  ( FIFO_DEPTH                        ),      
    .WIN                    ( FIFO_WIN                          ),
    .STRIDE                 ( FIFO_STRIDE                       )
) inst_sliding_fifo (
    .clk_i                  ( clk                               ),
    .rst_i                  ( areset | sliding_fifo_mem_req_done),
    .wr_data                ( skid_to_sliding_fifo_data         ),
    .wr_en                  ( skid_to_sliding_fifo_valid & skid_to_sliding_fifo_ready),
    .full_o                 ( fifo_full                         ),
    .rd_data                ( m_axis_tdata_o                    ),
    .rd_en                  ( m_axis_tready_i & m_axis_tvalid_o ),
    .empty_o                ( fifo_empty                        )
);

// Output assignments
assign skid_to_sliding_fifo_ready    = ~fifo_full;
assign m_axis_tvalid_o               = ~fifo_empty;

// Overall done/idle/ready
assign done  = overlap_done & fifo_empty;
assign ready = done;

assign overlap_mem_req_done      = out_mem_req_done_i;
assign sliding_fifo_mem_req_done = out_mem_req_done_i;

endmodule : top_reorder