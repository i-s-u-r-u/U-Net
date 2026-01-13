`timescale 1ns/1ps

module top_upconv2x2 #(
  parameter integer S_AXIS_DATA_WIDTH = 256,
  parameter integer M_AXIS_DATA_WIDTH = 256
)(
  input  wire                              clk,
  input  wire                              rst_n,
  // S_AXIS slave interface - Weight Data
  input  wire [S_AXIS_DATA_WIDTH-1:0]      s_axis_ker_tdata_i,
  input  wire                              s_axis_ker_tvalid_i,
  output wire                              s_axis_ker_tready_o,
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
  input  wire                              in_ker_req_o,
  input  wire                              in_ker_req_done_i,
  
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
parameter NUM_IN_ROWS       = 32;
parameter NUM_IN_COLS       = 32;
parameter KERNEL_WIDTH      = 2;
parameter STRIDE            = 2;
parameter SEGEMENTS         = 5;

localparam REPACK_IN_WIDTH      = NUM_ELEMENTS * DATA_WIDTH;
localparam REPACK_OUT_ELEMENTS  = NUM_ELEMENTS / 2;
localparam REPACK_OUT_WIDTH     = REPACK_OUT_ELEMENTS * DATA_WIDTH;

localparam UPCONV_OUT_ELEMENTS  = REPACK_OUT_ELEMENTS * KERNEL_WIDTH;
localparam UPCONV_OUT_WIDTH     = UPCONV_OUT_ELEMENTS * DATA_WIDTH;

localparam integer LP_NUM_EXAMPLES = 1;

// Internal signals
logic                       areset = 1'b0;
logic [LP_NUM_EXAMPLES-1:0] done_i;
logic [LP_NUM_EXAMPLES-1:0] done_r = {LP_NUM_EXAMPLES{1'b0}};

// Pulse generation
logic                       master_start_r = 1'b0;
logic                       master_start_pulse; 

// Data Repack to Skid Buffer signals
logic [REPACK_OUT_WIDTH-1 : 0]     repack_out_data;
logic                              repack_out_valid;
logic                              repack_out_ready;

// Skid Buffer to Upconv signals
logic [REPACK_OUT_WIDTH-1 : 0]     skid_to_upconv_data;
logic                              skid_to_upconv_valid;
logic                              skid_to_upconv_ready;

logic                              repack_mem_req_done;
logic                              upconv_mem_req_done;
logic                              upconv_done_o;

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
assign done  = upconv_done_o;
assign ready = done;

// Data Repack Instance - reduces bus width from 32 to 16 elements
data_repack_up #(
    .DATA_WIDTH             ( DATA_WIDTH             ),
    .INPUT_ELEMENTS         ( NUM_ELEMENTS           ),
    .OUTPUT_ELEMENTS        ( REPACK_OUT_ELEMENTS    ),
    .NUM_INPUT_SEGMENTS     ( SEGEMENTS              )
)
inst_upconv_data_repack (
    .clk_i                  ( clk                    ),
    .rst_i                  ( areset || repack_mem_req_done ),
    .s_axis_tdata_i         ( s_axis_in_tdata_i      ),
    .s_axis_tvalid_i        ( s_axis_in_tvalid_i     ),
    .s_axis_tready_o        ( s_axis_in_tready_o     ),
    .m_axis_tdata_o         ( repack_out_data        ),
    .m_axis_tvalid_o        ( repack_out_valid       ),
    .m_axis_tready_i        ( repack_out_ready       )
);

// Skid Buffer between repack and upconv
skid_buffer #(
    .DATA_WIDTH             ( REPACK_OUT_WIDTH       )
) inst_repack_to_upconv_skid (
    .clk                    ( clk                    ),
    .rstn                   ( ~areset                ),
    .s_data                 ( repack_out_data        ),
    .s_valid                ( repack_out_valid       ),
    .s_ready                ( repack_out_ready       ),
    .m_data                 ( skid_to_upconv_data    ),
    .m_valid                ( skid_to_upconv_valid   ),
    .m_ready                ( skid_to_upconv_ready   )
);

// Upconv2x2 Instance - expands bus width from 16 to 32 elements
upconv2x2_axis #(
    .NUM_ELEMENTS           ( REPACK_OUT_ELEMENTS    ),
    .DATA_WIDTH             ( DATA_WIDTH             ),
    .KERNEL_WIDTH           ( KERNEL_WIDTH           ),
    .STRIDE                 ( STRIDE                 ),
    .NUM_IN_ROWS            ( NUM_IN_ROWS            ),
    .NUM_IN_COLS            ( NUM_IN_COLS            )
)
inst_upconv2x2_axis
(
    .clk_i                  ( clk                    ),
    .rst_i                  ( areset                 ),
    .start_i                ( master_start_pulse     ),
    .done_o                 ( upconv_done_o          ),
    .in_ker_req_o           ( in_ker_req_o           ),
    .in_ker_req_done_i      ( in_ker_req_done_i      ),
    .s_axis_kernel_tdata_i  ( s_axis_ker_tdata_i     ),
    .s_axis_kernel_tvalid_i ( s_axis_ker_tvalid_i    ),
    .s_axis_kernel_tready_o ( s_axis_ker_tready_o    ),
    .in_mem_req_o           ( in_mem_req_o           ),
    .in_mem_req_done_i      ( in_mem_req_done_i      ),
    .s_axis_tdata_i         ( skid_to_upconv_data    ),
    .s_axis_tvalid_i        ( skid_to_upconv_valid   ),
    .s_axis_tready_o        ( skid_to_upconv_ready   ),
    .out_mem_req_o          ( out_mem_req_o          ),
    .out_mem_req_done_i     ( upconv_mem_req_done    ),
    .m_axis_tdata_o         ( m_axis_tdata_o         ),
    .m_axis_tvalid_o        ( m_axis_tvalid_o        ),
    .m_axis_tready_i        ( m_axis_tready_i        )
);

assign repack_mem_req_done  = out_mem_req_done_i;
assign upconv_mem_req_done  = out_mem_req_done_i;

endmodule : top_upconv2x2
