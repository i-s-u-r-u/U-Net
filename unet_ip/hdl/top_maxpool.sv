`timescale 1ns/1ps

module top_maxpool #(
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
parameter POOL_SIZE         = 2; 
parameter STRIDE            = 2;

localparam IN_WIDTH         = NUM_ELEMENTS * DATA_WIDTH;
localparam OUT_ELEMENTS     = ((NUM_ELEMENTS - POOL_SIZE) / STRIDE) +1;
localparam OUT_WIDTH        = OUT_ELEMENTS * DATA_WIDTH;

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
logic [OUT_WIDTH-1 : 0]     maxpool_out_data;
logic                       maxpool_out_valid;
logic                       maxpool_out_ready;

logic [IN_WIDTH-1 : 0]      skid_to_repack_data;
logic                       skid_to_repack_valid;
logic                       skid_to_repack_ready;

logic                       maxpool_done_o;

// Register reset
always @(posedge clk) begin
  areset <= ~rst_n;
end

// Pulse generation for sequencer start
always @(posedge clk) begin
  master_start_r     <= master_start;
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

// Overall done/idle/ready
assign done  = maxpool_done_o;
assign ready = done;

// Maxpool Instance
maxpool2x2_axis  #(
    .NUM_ELEMENTS           ( NUM_ELEMENTS           ),
    .DATA_WIDTH             ( DATA_WIDTH             ),
    .NUM_IN_ROWS            ( NUM_IN_ROWS            ),
    .NUM_IN_COLS            ( NUM_IN_COLS            ),
    .POOL_SIZE              ( POOL_SIZE              ),
    .STRIDE                 ( STRIDE                 ),
    .SEGMENTS               ( 5                      )
)
inst_maxpool2x2_axis
(
    .clk_i                  ( clk                    ),
    .rst_i                  ( areset                 ),
    .start_i                ( master_start_pulse     ),
    .done_o                 ( maxpool_done_o         ),
    .in_mem_req_o           ( in_mem_req_o           ),
    .in_mem_req_done_i      ( in_mem_req_done_i      ),
    .s_axis_tdata_i         ( s_axis_in_tdata_i      ),
    .s_axis_tvalid_i        ( s_axis_in_tvalid_i     ),
    .s_axis_tready_o        ( s_axis_in_tready_o     ),
    .out_mem_req_o          ( out_mem_req_o          ),
    .out_mem_req_done_i     ( out_mem_req_done_i     ),
    .m_axis_tdata_o         ( maxpool_out_data       ),
    .m_axis_tvalid_o        ( maxpool_out_valid      ),
    .m_axis_tready_i        ( maxpool_out_ready      )
);

skid_buffer #(
    .DATA_WIDTH             ( OUT_WIDTH              )
) inst_maxpool_to_relu_skid (
    .clk                    ( clk                    ),
    .rstn                   ( ~areset                ),
    .s_data                 ( maxpool_out_data       ),
    .s_valid                ( maxpool_out_valid      ),
    .s_ready                ( maxpool_out_ready      ),
    .m_data                 ( skid_to_repack_data    ),
    .m_valid                ( skid_to_repack_valid   ),
    .m_ready                ( skid_to_repack_ready   )
);

// Data Repack Instance
data_repack #(
    .DATA_WIDTH             ( DATA_WIDTH             ),
    .INPUT_ELEMENTS         ( OUT_ELEMENTS           ),
    .OUTPUT_ELEMENTS        ( NUM_ELEMENTS           ),
    .NUM_INPUT_SEGMENTS     ( 5                      )
)
inst_conv_data_repack (
    .clk_i                  ( clk                    ),
    .rst_i                  ( areset                 ),
    .s_axis_tdata_i         ( skid_to_repack_data    ),
    .s_axis_tvalid_i        ( skid_to_repack_valid   ),
    .s_axis_tready_o        ( skid_to_repack_ready   ),
    .m_axis_tdata_o         ( m_axis_tdata_o         ),
    .m_axis_tvalid_o        ( m_axis_tvalid_o        ),
    .m_axis_tready_i        ( m_axis_tready_i        )
);

endmodule : top_maxpool