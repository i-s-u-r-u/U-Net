`timescale 1ns/1ps

module top_conv3x3 #(
  parameter integer S_AXIS_DATA_WIDTH = 256,
  parameter integer M_AXIS_DATA_WIDTH = 256
)(
  input  wire                              clk,
  input  wire                              rst_n,
  // S_AXIS slave interface - Weight Data
  input  wire [S_AXIS_DATA_WIDTH-1:0]      s_axis_ker_tdata_i,
  input  wire                              s_axis_ker_tvalid_i,
  output wire                              s_axis_ker_tready_o,
  input  wire                              s_axis_ker_tlast_i,
  // S_AXIS slave interface - Input Data
  input  wire [S_AXIS_DATA_WIDTH-1:0]      s_axis_in_tdata_i,
  input  wire                              s_axis_in_tvalid_i,
  output wire                              s_axis_in_tready_o,
  input  wire                              s_axis_in_tlast_i,
  // S_AXIS slave interface - Memory Data
  input  wire [S_AXIS_DATA_WIDTH-1:0]      s_axis_mem_tdata_i,
  input  wire                              s_axis_mem_tvalid_i,
  output wire                              s_axis_mem_tready_o,
  input  wire                              s_axis_mem_tlast_i,
  // M_AXIS master interface - Output Data
  output wire [M_AXIS_DATA_WIDTH-1:0]      m_axis_tdata_o,
  output wire                              m_axis_tvalid_o,
  input  wire                              m_axis_tready_i,
  output wire                              m_axis_tlast_o,

  // Convolution parameters
  input  wire [31:0]                       num_kernels,

  // Control Signals
  output wire                              in_ker_req_o,
  input  wire                              in_ker_req_done_i,

  output wire                              in_mem_req_o,
  input  wire                              in_mem_req_done_i,

  output wire                              out_mem_req_o,
  input  wire                              out_mem_req_done_i,

  input  wire                              master_start,
  output wire                              sequence_start_pulse_o,
  output wire                              idle,
  output wire                              ready,
  output wire                              done
);

timeunit 1ps;
timeprecision 1ps;

// Parameters
parameter NUM_ELEMENTS      = 16;
parameter DATA_WIDTH        = 16;
parameter KERNEL_WIDTH      = 3;
parameter KERNEL_SIZE_BYTES = 18;
parameter NUM_IN_ROWS       = 64;
parameter NUM_IN_COLS       = 64;
parameter CONV_ELEMENTS     = NUM_ELEMENTS - KERNEL_WIDTH + 1;
parameter CONV_OUT_ROWS     = NUM_IN_ROWS - KERNEL_WIDTH + 1;
parameter CONV_OUT_COLS     = NUM_IN_COLS - KERNEL_WIDTH + 1;

parameter THRESHOLD         = 32767;
parameter MAX_KERNELS       = 1024;

localparam integer LP_NUM_EXAMPLES = 1;

// Internal signals
logic                       areset = 1'b0;
logic [LP_NUM_EXAMPLES-1:0] done_i;
logic [LP_NUM_EXAMPLES-1:0] done_r = {LP_NUM_EXAMPLES{1'b0}};

// Sequencer signals
logic                       seq_conv_start;
logic                       seq_conv_done;
logic                       seq_conv_idle;
logic                       sequencer_idle;

// Pulse generation
logic                       master_start_r = 1'b0;
logic                       master_start_pulse; 
logic                       seq_start_r = 1'b0;
logic                       seq_start_pulse;

logic                       all_done;

// Kernel Sequencer
logic                                       ready_for_next_kernel;
logic                                       kernel_switch;

// Skid Buffer Signals
logic [NUM_ELEMENTS*DATA_WIDTH-1 : 0]       doub_buf_out_data;
logic                                       doub_buf_out_valid;
logic                                       doub_buf_out_ready;

logic [CONV_ELEMENTS*DATA_WIDTH-1 : 0]      conv3x3_out_data;
logic                                       conv3x3_out_valid;
logic                                       conv3x3_out_ready;

logic [CONV_ELEMENTS*DATA_WIDTH-1 : 0]      skid_to_relu_data;
logic                                       skid_to_relu_valid;
logic                                       skid_to_relu_ready;

logic [CONV_ELEMENTS*DATA_WIDTH-1 : 0]      relu_out_data;
logic                                       relu_out_valid;
logic                                       relu_out_ready;

logic [CONV_ELEMENTS*DATA_WIDTH-1 : 0]      skid_to_repack_data;
logic                                       skid_to_repack_valid;
logic                                       skid_to_repack_ready;

logic [NUM_ELEMENTS*DATA_WIDTH-1 : 0]       repacked_data;
logic                                       repacked_valid;
logic                                       repacked_ready;

logic [NUM_ELEMENTS*DATA_WIDTH-1 : 0]       skid_to_vadd_data;
logic                                       skid_to_vadd_valid;
logic                                       skid_to_vadd_ready;

logic                                       conv_out_mem_req_done;
logic                                       relu_out_mem_req_done;
logic                                       vadd_out_mem_req_done;

// Register reset
always @(posedge clk) begin
  areset <= ~rst_n;
end

// Pulse generation for sequencer start
always @(posedge clk) begin
  seq_start_r <= seq_conv_start;
  master_start_r     <= master_start;
end
assign seq_start_pulse        = seq_conv_start & ~seq_start_r;
assign master_start_pulse     = master_start & ~master_start_r;

assign sequence_start_pulse_o = seq_conv_start & ~seq_start_r;

// Single convolution done when output write is complete
assign seq_conv_done = out_mem_req_done_i;
assign seq_conv_idle = sequencer_idle;

// Done logic
always @(posedge clk) begin
  if (areset) begin
    done_r <= '0;
  end
  else begin
    done_r <= (master_start_pulse | done) ? '0 : done_r | all_done;
  end
end

// Overall done/idle/ready
assign done  = all_done;
assign idle  = sequencer_idle;
assign ready = done;

// Kernel Sequencer - controls iteration over all kernels
kernel_sequencer #(
    .MAX_KERNELS          ( MAX_KERNELS             )
) inst_sequencer (
    .clk                  ( clk                     ),
    .rst_n                ( ~areset                 ),
    .master_start         ( master_start            ),
    .num_kernels          ( num_kernels             ),
    .current_kernel_idx   (                         ),
    .all_done             ( all_done                ),
    .sequencer_idle       ( sequencer_idle          ),
    .conv_start           ( seq_conv_start          ),
    .conv_done            ( seq_conv_done           ),
    .conv_idle            ( seq_conv_idle           ),
    .kernel_switch        ( kernel_switch           ),
    .ready_for_next       ( ready_for_next_kernel   )
);

// Kernel Double Buffer - buffers kernels for continuous processing
kernel_double_buffer #(
  .DATA_WIDTH             ( S_AXIS_DATA_WIDTH       ),
  .KERNEL_SIZE_BYTES      ( KERNEL_SIZE_BYTES       )
) inst_kernel_double_buffer (
  .clk                    ( clk                     ),
  .rst_n                  ( ~areset                 ),
  // Input stream from AXI read master
  .s_axis_tvalid          ( s_axis_ker_tvalid_i     ),
  .s_axis_tready          ( s_axis_ker_tready_o     ),
  .s_axis_tdata           ( s_axis_ker_tdata_i      ),
  .s_axis_tlast           ( s_axis_ker_tlast_i      ),
  // Output stream to convolution
  .m_axis_tvalid          ( doub_buf_out_valid      ),
  .m_axis_tready          ( doub_buf_out_ready      ),
  .m_axis_tdata           ( doub_buf_out_data       ),
  .m_axis_tlast           (                         ),
  // Control interface
  .kernel_switch          ( kernel_switch           ),
  .ready_for_next_kernel  ( ready_for_next_kernel   )
);

conv3x3_axis  #(
    .NUM_ELEMENTS           ( NUM_ELEMENTS           ),
    .DATA_WIDTH             ( DATA_WIDTH             ),
    .NUM_IN_ROWS            ( NUM_IN_ROWS            ),
    .NUM_IN_COLS            ( NUM_IN_COLS            )
)
inst_conv3x3_axis
(
    .clk_i                  ( clk                    ),
    .rst_i                  ( areset                 ),
    .start_i                ( seq_start_pulse        ),
    .done_o                 (                        ),
    .in_ker_req_o           ( in_ker_req_o           ),
    .in_ker_req_done_i      ( in_ker_req_done_i      ), 
    .s_axis_kernel_tdata_i  ( doub_buf_out_data      ),
    .s_axis_kernel_tvalid_i ( doub_buf_out_valid     ),
    .s_axis_kernel_tready_o ( doub_buf_out_ready     ),
    .in_mem_req_o           ( in_mem_req_o           ),
    .in_mem_req_done_i      ( in_mem_req_done_i      ),
    .s_axis_tdata_i         ( s_axis_in_tdata_i      ),
    .s_axis_tvalid_i        ( s_axis_in_tvalid_i     ),
    .s_axis_tready_o        ( s_axis_in_tready_o     ),
    .out_mem_req_o          (                        ),
    .out_mem_req_done_i     ( conv_out_mem_req_done  ),
    .m_axis_tdata_o         ( conv3x3_out_data       ),
    .m_axis_tvalid_o        ( conv3x3_out_valid      ),
    .m_axis_tready_i        ( conv3x3_out_ready      )
);

skid_buffer #(
    .DATA_WIDTH             (CONV_ELEMENTS*DATA_WIDTH)
) inst_conv_to_relu_skid (
    .clk                    ( clk                    ),
    .rstn                   ( ~areset                ),
    .s_data                 ( conv3x3_out_data       ),
    .s_valid                ( conv3x3_out_valid      ),
    .s_ready                ( conv3x3_out_ready      ),
    .m_data                 ( skid_to_relu_data      ),
    .m_valid                ( skid_to_relu_valid     ),
    .m_ready                ( skid_to_relu_ready     )
);

relu_axis  #(
    .NUM_ELEMENTS           ( CONV_ELEMENTS          ),
    .DATA_WIDTH             ( DATA_WIDTH             ),
    .NUM_IN_ROWS            ( CONV_OUT_ROWS          ),
    .NUM_IN_COLS            ( CONV_OUT_COLS          ),
    .THRESHOLD              ( THRESHOLD              )
)
inst_relu (
    .clk_i                  ( clk                    ),
    .rst_i                  ( areset                 ),
    .start_i                ( seq_start_pulse        ),
    .done_o                 (                        ),
    .s_axis_tdata_i         ( skid_to_relu_data      ),
    .s_axis_tvalid_i        ( skid_to_relu_valid     ),
    .s_axis_tready_o        ( skid_to_relu_ready     ),
    .out_mem_req_o          (                        ),
    .out_mem_req_done_i     ( relu_out_mem_req_done  ),
    .m_axis_tdata_o         ( relu_out_data          ),
    .m_axis_tvalid_o        ( relu_out_valid         ),
    .m_axis_tready_i        ( relu_out_ready         )
);

skid_buffer #(
    .DATA_WIDTH             (CONV_ELEMENTS*DATA_WIDTH)
) inst_relu_to_repack_skid (
    .clk                    ( clk                    ),
    .rstn                   ( ~areset                ),
    .s_data                 ( relu_out_data          ),
    .s_valid                ( relu_out_valid         ),
    .s_ready                ( relu_out_ready         ),
    .m_data                 ( skid_to_repack_data    ),
    .m_valid                ( skid_to_repack_valid   ),
    .m_ready                ( skid_to_repack_ready   )
);

data_repack #(
    .DATA_WIDTH             ( DATA_WIDTH            ),
    .INPUT_ELEMENTS         ( CONV_ELEMENTS         ),
    .OUTPUT_ELEMENTS        ( NUM_ELEMENTS          ),
    .NUM_INPUT_SEGMENTS     ( 5                     )
)
inst_conv_data_repack (
    .clk_i                  ( clk                   ),
    .rst_i                  ( areset                ),
    .s_axis_tdata_i         ( skid_to_repack_data   ),
    .s_axis_tvalid_i        ( skid_to_repack_valid  ),
    .s_axis_tready_o        ( skid_to_repack_ready  ),
    .m_axis_tdata_o         ( repacked_data         ),
    .m_axis_tvalid_o        ( repacked_valid        ),
    .m_axis_tready_i        ( repacked_ready        )
);

skid_buffer #(
    .DATA_WIDTH             (NUM_ELEMENTS*DATA_WIDTH)
) inst_repack_to_vadd_skid (
    .clk                    ( clk                   ),
    .rstn                   ( ~areset               ),
    .s_data                 ( repacked_data         ),
    .s_valid                ( repacked_valid        ),
    .s_ready                ( repacked_ready        ),
    .m_data                 ( skid_to_vadd_data     ),
    .m_valid                ( skid_to_vadd_valid    ),
    .m_ready                ( skid_to_vadd_ready    )
);

v_adder_axis #(
  .C_AXIS_TDATA_WIDTH       ( M_AXIS_DATA_WIDTH     ),
  .C_ADDER_BIT_WIDTH        ( DATA_WIDTH            ) 
)
inst_v_adder(
  .clk_i                    ( clk                  ),
  .rst_i                    ( areset               ),
  .start_i                  ( seq_start_pulse      ),
  .done_o                   (                      ),
  .in_mem_A_req_o           (                      ),
  .in_mem_A_req_done_i      (                      ),
  .s_A_axis_tdata_i         ( skid_to_vadd_data    ),
  .s_A_axis_tvalid_i        ( skid_to_vadd_valid   ),
  .s_A_axis_tready_o        ( skid_to_vadd_ready   ),
  .in_mem_B_req_o           (                      ),
  .in_mem_B_req_done_i      (                      ),
  .s_B_axis_tdata_i         ( s_axis_mem_tdata_i   ),
  .s_B_axis_tvalid_i        ( s_axis_mem_tvalid_i  ),
  .s_B_axis_tready_o        ( s_axis_mem_tready_o  ),
  .out_mem_req_o            ( out_mem_req_o        ),
  .out_mem_req_done_i       ( vadd_out_mem_req_done),
  .m_axis_tdata_o           ( m_axis_tdata_o       ),
  .m_axis_tvalid_o          ( m_axis_tvalid_o      ),
  .m_axis_tready_i          ( m_axis_tready_i      )
);

assign conv_out_mem_req_done = out_mem_req_done_i;
assign relu_out_mem_req_done = out_mem_req_done_i;
assign vadd_out_mem_req_done = out_mem_req_done_i;

endmodule : top_conv3x3