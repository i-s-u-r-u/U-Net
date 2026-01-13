`timescale 1ns/1ps

module top_unet #(
  parameter integer C_M00_AXI_ADDR_WIDTH = 32,
  parameter integer C_M00_AXI_DATA_WIDTH = 256,
  parameter integer C_M01_AXI_ADDR_WIDTH = 32,
  parameter integer C_M01_AXI_DATA_WIDTH = 256,
  parameter integer C_M10_AXI_ADDR_WIDTH = 32,
  parameter integer C_M10_AXI_DATA_WIDTH = 256
)(
  input  wire                              ap_clk,
  input  wire                              ap_rst_n,
  // AXI4 master interface m00_axi (Weights)
  output wire                              m00_axi_awvalid,
  input  wire                              m00_axi_awready,
  output wire [C_M00_AXI_ADDR_WIDTH-1:0]   m00_axi_awaddr,
  output wire [8-1:0]                      m00_axi_awlen,
  output wire                              m00_axi_wvalid,
  input  wire                              m00_axi_wready,
  output wire [C_M00_AXI_DATA_WIDTH-1:0]   m00_axi_wdata,
  output wire [C_M00_AXI_DATA_WIDTH/8-1:0] m00_axi_wstrb,
  output wire                              m00_axi_wlast,
  input  wire                              m00_axi_bvalid,
  output wire                              m00_axi_bready,

  output wire                              m00_axi_arvalid,
  input  wire                              m00_axi_arready,
  output wire [C_M00_AXI_ADDR_WIDTH-1:0]   m00_axi_araddr,
  output wire [8-1:0]                      m00_axi_arlen,
  input  wire                              m00_axi_rvalid,
  output wire                              m00_axi_rready,
  input  wire [C_M00_AXI_DATA_WIDTH-1:0]   m00_axi_rdata,
  input  wire                              m00_axi_rlast,
  // AXI4 master interface m01_axi (Input Vector)
  output wire                              m01_axi_awvalid,
  input  wire                              m01_axi_awready,
  output wire [C_M01_AXI_ADDR_WIDTH-1:0]   m01_axi_awaddr,
  output wire [8-1:0]                      m01_axi_awlen,
  output wire                              m01_axi_wvalid,
  input  wire                              m01_axi_wready,
  output wire [C_M01_AXI_DATA_WIDTH-1:0]   m01_axi_wdata,
  output wire [C_M01_AXI_DATA_WIDTH/8-1:0] m01_axi_wstrb,
  output wire                              m01_axi_wlast,
  input  wire                              m01_axi_bvalid,
  output wire                              m01_axi_bready,

  output wire                              m01_axi_arvalid,
  input  wire                              m01_axi_arready,
  output wire [C_M01_AXI_ADDR_WIDTH-1:0]   m01_axi_araddr,
  output wire [8-1:0]                      m01_axi_arlen,
  input  wire                              m01_axi_rvalid,
  output wire                              m01_axi_rready,
  input  wire [C_M01_AXI_DATA_WIDTH-1:0]   m01_axi_rdata,
  input  wire                              m01_axi_rlast,

  // AXI4 master interface m10_axi (Memory/Output)
  // Read Channel
  output wire                              m10_axi_arvalid,
  input  wire                              m10_axi_arready,
  output wire [C_M10_AXI_ADDR_WIDTH-1:0]   m10_axi_araddr,
  output wire [8-1:0]                      m10_axi_arlen,
  input  wire                              m10_axi_rvalid,
  output wire                              m10_axi_rready,
  input  wire [C_M10_AXI_DATA_WIDTH-1:0]   m10_axi_rdata,
  input  wire                              m10_axi_rlast,
  // Write Channel
  output wire                              m10_axi_awvalid,
  input  wire                              m10_axi_awready,
  output wire [C_M10_AXI_ADDR_WIDTH-1:0]   m10_axi_awaddr,
  output wire [8-1:0]                      m10_axi_awlen,
  output wire                              m10_axi_wvalid,
  input  wire                              m10_axi_wready,
  output wire [C_M10_AXI_DATA_WIDTH-1:0]   m10_axi_wdata,
  output wire [C_M10_AXI_DATA_WIDTH/8-1:0] m10_axi_wstrb,
  output wire                              m10_axi_wlast,
  input  wire                              m10_axi_bvalid,
  output wire                              m10_axi_bready,

  // Top Level Control
  input  wire                              ap_start,
  output wire                              ap_done,
  output wire                              ap_ready,
  output wire                              ap_idle
);

parameter integer IMG_WIDTH         = 64,
parameter integer IMG_HEIGHT        = 64

// Internal Resets and Pulse generation
logic areset;
logic ap_start_r = 1'b0, ap_start_pulse;

always @(posedge ap_clk) areset     <= ~ap_rst_n;
always @(posedge ap_clk) ap_start_r <= ap_start;

assign ap_start_pulse = ap_start & ~ap_start_r;

// ===========================================================================
// 1. FSM & CONFIGURATION SIGNALS
// ===========================================================================
// FSM Control Outputs
logic        fsm_conv_start, fsm_pool_start, fsm_reorder_start, fsm_crop_start, fsm_up_start, fsm_conv1x1_start;
logic        fsm_all_done;

logic [$clog2(IMG_WIDTH)-1:0]        fsm_crop_x, fsm_crop_y, fsm_crop_w, fsm_crop_h;
// FSM Config Bus
logic [C_M00_AXI_ADDR_WIDTH-1:0] cfg_num_kernels,   cfg_ker_vec,        cfg_ker_size;
logic [C_M00_AXI_ADDR_WIDTH-1:0] cfg_in_vec,        cfg_in_size,        cfg_out_vec,        cfg_out_size;

logic conv3x3_restart, conv1x1_restart;;
// Module Select Logic (Based on who the FSM is starting)
// 0: Conv3x3, 1: MaxPool, 2: Reorder, 3: Crop, 4: UpConv, 5: Conv1x1
logic [2:0]  module_sel;
always_comb begin
    if (fsm_conv_start)           module_sel = 2'd0;
    else if (fsm_pool_start)      module_sel = 2'd1;
    else if (fsm_reorder_start)   module_sel = 2'd2;
    else if (fsm_crop_start)      module_sel = 2'd3;
    else if (fsm_up_start)        module_sel = 2'd4;
    else if (fsm_conv1x1_start)   module_sel = 2'd5;
end

// Kernel Read Select Logic (Based on who the FSM is starting)
// 0: Conv3x3, 1: UpConv, 2: Conv1x1
logic [1:0]  ker_module_sel;
always_comb begin
    if (fsm_conv_start)           ker_module_sel = 2'd0;
    else if (fsm_up_start)        ker_module_sel = 2'd1;
    else if (fsm_conv1x1_start)   ker_module_sel = 2'd2;
end

// Mem Read Select Logic (Based on who the FSM is starting)
// 0: Conv3x3, 1: Crop, 2: Conv1x1
logic [1:0]  in_mem_module_sel;
always_comb begin
    if (fsm_conv_start)           in_mem_module_sel = 2'd0;
    else if (fsm_crop_start)      in_mem_module_sel = 2'd1;
    else if (fsm_conv1x1_start)   in_mem_module_sel = 2'd2;
end

// Status Signals from PEs
logic conv_done, pool_done, reorder_done, crop_done, up_done, conv1x1_done;
logic conv_idle, pool_idle, reorder_idle, crop_idle, up_idle, conv1x1_idle;

unet_control_fsm inst_fsm (
    .clk                ( ap_clk            ), .rst_n   ( ap_rst_n        ),
    .start_processing   ( ap_start          ),
    .conv3x3_done       ( conv_done         ),
    .maxpool_done       ( pool_done         ),
    .reorder_done       ( reorder_done      ),
    .conv3x3_start      ( fsm_conv_start    ),
    .maxpool_start      ( fsm_pool_start    ),
    .reorder_start      ( fsm_reorder_start ),
    .conv1x1_start      ( fsm_conv1x1_start ),
    .cfg_num_kernels    ( cfg_num_kernels   ),
    .cfg_ker_vec        ( cfg_ker_vec       ),
    .cfg_ker_size       ( cfg_ker_size      ),
    .cfg_in_vec         ( cfg_in_vec        ),
    .cfg_in_size        ( cfg_in_size       ),
    .cfg_out_vec        ( cfg_out_vec       ),
    .cfg_out_size       ( cfg_out_size      ),
    .done               ( fsm_all_done      )
);

// ===========================================================================
// 2. AXI MASTER CONTROL SIGNAL AGGREGATION
// ===========================================================================
// Request Signals from PEs
logic conv_req_ker,         conv_req_in,        conv_req_out;
logic pool_req_in,          pool_req_out;
logic reorder_req_in,       reorder_req_out;
logic crop_req_in,          crop_req_out;
logic up_req_ker,           up_req_in,          up_req_out;
logic conv1x1_req_ker,         conv1x1_req_in,        conv1x1_req_out;

// Master Start Signals (OR Logic)
// If *any* active module requests the bus, we start the master.
logic master_ker_start,           master_in_start,          master_out_start;
logic master_ker_start_r,         master_in_start_r,        master_out_start_r;
logic master_ker_start_pulse,     master_in_start_pulse,    master_out_start_pulse;

logic          ap_done_r       = 1'b0;

assign master_ker_start     = conv_req_ker; // Only conv uses kernels
assign master_in_start      = conv_req_in | pool_req_in | reorder_req_in | conv3x3_restart | conv1x1_restart;
assign master_out_start     = conv_req_out | pool_req_out | reorder_req_out;

// Pulse generation for sequencer start
always @(posedge ap_clk) begin
  master_ker_start_r  <= master_ker_start;
  master_in_start_r   <= master_in_start;
  master_out_start_r  <= master_out_start;
end

assign master_ker_start_pulse  = master_ker_start & ~master_ker_start_r;
assign master_in_start_pulse   = master_in_start  & ~master_in_start_r;
assign master_out_start_pulse  = master_out_start & ~master_out_start_r;

// Done logic
always @(posedge ap_clk) begin
  if (areset) begin
    ap_done_r <= '0;
  end
  else begin
    ap_done_r <= (ap_start_pulse | ap_done) ? '0 : ap_done_r | fsm_all_done;
  end
end

assign ap_done  = &ap_done_r;
assign ap_ready = ap_done;
assign ap_idle  = conv_idle & pool_idle & reorder_idle & up_idle & conv1x1_idle;

// Master Done Signals (To PEs)
logic master_ker_done,      master_in_done,     master_out_done;

// ===========================================================================
// 3. AXI READ/WRITE MASTERS
// ===========================================================================

// --- Kernel Read Master (M00) ---
logic                            rd_ker_tvalid, rd_ker_tready, rd_ker_tlast;
logic [C_M00_AXI_DATA_WIDTH-1:0] rd_ker_tdata;

axi_read_master #(.C_M_AXI_DATA_WIDTH(C_M00_AXI_DATA_WIDTH)) Kernel_Read_Master (
    .aclk                   ( ap_clk           ), .areset            ( areset           ),
    .ctrl_start             ( master_ker_start ), // Driven by PE OR-logic
    .ctrl_done              ( master_ker_done  ), // Sent back to PEs
    .ctrl_addr_offset       ( cfg_ker_vec      ), // From FSM
    .ctrl_xfer_size_in_bytes( cfg_ker_size     ), // From FSM
    // AXI Bus 
    .m_axi_arvalid          ( m00_axi_arvalid  ), .m_axi_arready     ( m00_axi_arready  ),
    .m_axi_araddr           ( m00_axi_araddr   ), .m_axi_arlen       ( m00_axi_arlen    ),
    .m_axi_rvalid           ( m00_axi_rvalid   ), .m_axi_rready      ( m00_axi_rready   ),
    .m_axi_rdata            ( m00_axi_rdata    ), .m_axi_rlast       ( m00_axi_rlast    ),
    // AXIS Output 
    .m_axis_tvalid          ( rd_ker_tvalid    ), .m_axis_tready     ( rd_ker_tready    ),
    .m_axis_tdata           ( rd_ker_tdata     ), .m_axis_tlast      ( rd_ker_tlast     )
);

// --- Input Read Master (M01) ---
logic                            rd_in_tvalid, rd_in_tready, rd_in_tlast;
logic [C_M01_AXI_DATA_WIDTH-1:0] rd_in_tdata;

axi_read_master #(.C_M_AXI_DATA_WIDTH(C_M01_AXI_DATA_WIDTH)) Input_Read_Master (
    .aclk                   ( ap_clk           ), .areset             ( areset          ),
    .ctrl_start             ( master_in_start  ), // Driven by PE OR-logic
    .ctrl_done              ( master_in_done   ),
    .ctrl_addr_offset       ( cfg_in_vec       ),
    .ctrl_xfer_size_in_bytes( cfg_in_size      ),
    // AXI Bus 
    .m_axi_arvalid          ( m01_axi_arvalid  ), .m_axi_arready      ( m01_axi_arready ),
    .m_axi_araddr           ( m01_axi_araddr   ), .m_axi_arlen        ( m01_axi_arlen   ),
    .m_axi_rvalid           ( m01_axi_rvalid   ), .m_axi_rready       ( m01_axi_rready  ),
    .m_axi_rdata            ( m01_axi_rdata    ), .m_axi_rlast        ( m01_axi_rlast   ),
    // AXIS Output 
    .m_axis_tvalid          ( rd_in_tvalid     ), .m_axis_tready      ( rd_in_tready    ),
    .m_axis_tdata           ( rd_in_tdata      ), .m_axis_tlast       ( rd_in_tlast     )
);

// --- Memory/Input Read Master (M01) ---
logic                            rd_in_mem_tvalid, rd_in_mem_tready, rd_in_mem_tlast;
logic [C_M01_AXI_DATA_WIDTH-1:0] rd_in_mem_tdata;

axi_read_master #(.C_M_AXI_DATA_WIDTH(C_M01_AXI_DATA_WIDTH)) Memory_Input_Read_Master (
    .aclk                   ( ap_clk           ), .areset             ( areset          ),
    .ctrl_start             ( master_in_start  ), // Driven by PE OR-logic
    .ctrl_done              ( master_in_done   ),
    .ctrl_addr_offset       ( cfg_out_vec      ),
    .ctrl_xfer_size_in_bytes( cfg_out_size     ),
    // AXI Bus 
    .m_axi_arvalid          ( m10_axi_arvalid  ), .m_axi_arready      ( m10_axi_arready ),
    .m_axi_araddr           ( m10_axi_araddr   ), .m_axi_arlen        ( m10_axi_arlen   ),
    .m_axi_rvalid           ( m10_axi_rvalid   ), .m_axi_rready       ( m10_axi_rready  ),
    .m_axi_rdata            ( m10_axi_rdata    ), .m_axi_rlast        ( m10_axi_rlast   ),
    // AXIS Output 
    .m_axis_tvalid          ( rd_in_mem_tvalid ), .m_axis_tready      ( rd_in_mem_tready),
    .m_axis_tdata           ( rd_in_mem_tdata  ), .m_axis_tlast       ( rd_in_mem_tlast )
);

// --- Memory/Output Write Master (M10) ---
// Note: Assumes read part of M10 works similarly, masked for brevity if unused for demuxing
logic                            wr_out_tvalid, wr_out_tready;
logic [C_M10_AXI_DATA_WIDTH-1:0] wr_out_tdata;

axi_write_master #(.C_M_AXI_DATA_WIDTH(C_M10_AXI_DATA_WIDTH)) Output_Write_Master (
    .aclk                   ( ap_clk            ), .areset            ( areset          ),
    .ctrl_start             ( master_out_start  ), // Driven by PE OR-logic
    .ctrl_done              ( master_out_done   ),
    .ctrl_addr_offset       ( cfg_out_vec       ),
    .ctrl_xfer_size_in_bytes( cfg_out_size      ),
    // AXI Bus 
    .m_axi_awvalid          ( m10_axi_awvalid   ), .m_axi_awready     ( m10_axi_awready ),
    .m_axi_awaddr           ( m10_axi_awaddr    ), .m_axi_awlen       ( m10_axi_awlen   ),
    .m_axi_wvalid           ( m10_axi_wvalid    ), .m_axi_wready      ( m10_axi_wready  ),
    .m_axi_wdata            ( m10_axi_wdata     ), .m_axi_wstrb       ( m10_axi_wstrb   ),
    .m_axi_wlast            ( m10_axi_wlast     ), .m_axi_bvalid      ( m10_axi_bvalid  ), .m_axi_bready    ( m10_axi_bready  ),
    // AXIS Input 
    .s_axis_tvalid          ( wr_out_tvalid     ), .s_axis_tready     ( wr_out_tready   ),
    .s_axis_tdata           ( wr_out_tdata      )
);

// ===========================================================================
// 4. AXIS STREAM MULTIPLEXING / DEMULTIPLEXING
// ===========================================================================

// --- Wires for Conv3x3 ---
logic [C_M00_AXI_DATA_WIDTH-1:0] conv_s_axis_in_data;   logic conv_s_axis_in_valid,   conv_s_axis_in_ready;
logic [C_M00_AXI_DATA_WIDTH-1:0] conv_s_axis_mem_data;  logic conv_s_axis_mem_valid, conv_s_axis_mem_ready;
logic [C_M00_AXI_DATA_WIDTH-1:0] conv_m_axis_out_data;  logic conv_m_axis_out_valid,  conv_m_axis_out_ready;

logic [C_M00_AXI_DATA_WIDTH-1:0] conv_s_axis_ker_data;  logic conv_s_axis_ker_valid,  conv_s_axis_ker_ready;

// --- Wires for MaxPool ---
logic [C_M00_AXI_DATA_WIDTH-1:0] pool_s_axis_in_data;   logic pool_s_axis_in_valid,   pool_s_axis_in_ready;
logic [C_M00_AXI_DATA_WIDTH-1:0] pool_m_axis_out_data;  logic pool_m_axis_out_valid,  pool_m_axis_out_ready;

// --- Wires for Reorder ---
logic [C_M00_AXI_DATA_WIDTH-1:0] reord_s_axis_in_data;  logic reord_s_axis_in_valid,  reord_s_axis_in_ready;
logic [C_M00_AXI_DATA_WIDTH-1:0] reord_m_axis_out_data; logic reord_m_axis_out_valid, reord_m_axis_out_ready;

// --- Wires for Crop and Copy ---
logic [C_M00_AXI_DATA_WIDTH-1:0] crop_s_axis_in_data;   logic crop_s_axis_in_valid,   crop_s_axis_in_ready;
logic [C_M00_AXI_DATA_WIDTH-1:0] crop_s_axis_mem_data;  logic crop_s_axis_mem_valid,   crop_s_axis_mem_ready;
logic [C_M00_AXI_DATA_WIDTH-1:0] crop_m_axis_out_data;  logic crop_m_axis_out_valid,  crop_m_axis_out_ready;

// --- Wires for UpConv3x3 ---
logic [C_M00_AXI_DATA_WIDTH-1:0] up_s_axis_in_data;     logic up_s_axis_in_valid,   up_s_axis_in_ready;
logic [C_M00_AXI_DATA_WIDTH-1:0] up_m_axis_out_data;    logic up_m_axis_out_valid,  up_m_axis_out_ready;

logic [C_M00_AXI_DATA_WIDTH-1:0] up_s_axis_ker_data;    logic up_s_axis_ker_valid,  up_s_axis_ker_ready;

// --- Wires for Conv1x1 ---
logic [C_M00_AXI_DATA_WIDTH-1:0] conv1x1_s_axis_in_data;   logic conv1x1_s_axis_in_valid,   conv1x1_s_axis_in_ready;
logic [C_M00_AXI_DATA_WIDTH-1:0] conv1x1_s_axis_mem_data;  logic conv1x1_s_axis_mem_valid,  conv1x1_s_axis_mem_ready;
logic [C_M00_AXI_DATA_WIDTH-1:0] conv1x1_m_axis_out_data;  logic conv1x1_m_axis_out_valid,  conv1x1_m_axis_out_ready;

logic [C_M00_AXI_DATA_WIDTH-1:0] conv1x1_s_axis_ker_data;  logic conv1x1_s_axis_ker_valid,  conv1x1_s_axis_ker_ready;

// 1. DEMUX: Input Stream (From Reader -> PEs)
axis_read_demux #(.DATA_WIDTH(C_M00_AXI_DATA_WIDTH)) demux_input (
    .sel_i                ( module_sel              ),
    // Master Source 
    .s_axis_tdata         ( rd_in_tdata             ), .s_axis_tvalid       ( rd_in_tvalid              ), 
    .s_axis_tready        ( rd_in_tready            ), .s_axis_tlast        ( rd_in_tlast               ),
    // To Conv 
    .m0_axis_tdata        ( conv_s_axis_in_data     ), .m0_axis_tvalid      ( conv_s_axis_in_valid      ),
    .m0_axis_tready       ( conv_s_axis_in_ready    ),
    // To Pool 
    .m1_axis_tdata        ( pool_s_axis_in_data     ), .m1_axis_tvalid      ( pool_s_axis_in_valid      ),
    .m1_axis_tready       ( pool_s_axis_in_ready    ),
    // To Reorder 
    .m2_axis_tdata        ( reord_s_axis_in_data    ), .m2_axis_tvalid      ( reord_s_axis_in_valid     ),
    .m2_axis_tready       ( reord_s_axis_in_ready   ),
    // To Crop  
    .m3_axis_tdata        ( crop_s_axis_in_data     ), .m3_axis_tvalid      ( crop_s_axis_in_valid      ),
    .m3_axis_tready       ( crop_s_axis_in_ready    ),
    // To UpConv  
    .m4_axis_tdata        ( up_s_axis_in_data       ), .m4_axis_tvalid      ( up_s_axis_in_valid        ),
    .m4_axis_tready       ( up_s_axis_in_ready      ),
    // To Conv1x1  
    .m5_axis_tdata        ( conv1x1_s_axis_in_data  ), .m5_axis_tvalid      ( conv1x1_s_axis_in_valid   ),
    .m5_axis_tready       ( conv1x1_s_axis_in_ready )
);

// 2. MUX: Output Stream (From PEs -> Writer)
axis_write_mux #(.DATA_WIDTH(C_M00_AXI_DATA_WIDTH)) mux_output (
    .sel_i                ( module_sel              ),
    // From Conv
    .s0_axis_tdata        ( conv_m_axis_out_data    ), .s0_axis_tvalid      ( conv_m_axis_out_valid     ),
    .s0_axis_tready       ( conv_m_axis_out_ready   ), .s0_axis_tlast       ( 1'b0                      ),
    // From Pool
    .s1_axis_tdata        ( pool_m_axis_out_data    ), .s1_axis_tvalid      ( pool_m_axis_out_valid     ),
    .s1_axis_tready       ( pool_m_axis_out_ready   ), .s1_axis_tlast       ( 1'b0                      ),
    // From Reorder
    .s2_axis_tdata        ( reord_m_axis_out_data   ), .s2_axis_tvalid      ( reord_m_axis_out_valid    ),
    .s2_axis_tready       ( reord_m_axis_out_read   ), .s2_axis_tlast       ( 1'b0                      ),
    // From Crop
    .s3_axis_tdata        ( crop_m_axis_out_data    ), .s3_axis_tvalid      ( crop_m_axis_out_valid     ),
    .s3_axis_tready       ( crop_m_axis_out_ready   ), .s3_axis_tlast       ( 1'b0                      ),
    // From UpConv
    .s4_axis_tdata        ( up_m_axis_out_data      ), .s4_axis_tvalid      ( up_m_axis_out_valid       ),
    .s4_axis_tready       ( up_m_axis_out_ready     ), .s4_axis_tlast       ( 1'b0                      ),
    // From Conv1x1
    .s5_axis_tdata        ( conv1x1_m_axis_out_data ), .s5_axis_tvalid      ( conv1x1_m_axis_out_valid  ),
    .s5_axis_tready       ( conv1x1_m_axis_out_ready), .s5_axis_tlast       ( 1'b0                      ),
    // To Writer
    .m_axis_tdata         ( wr_out_tdata            ), .m_axis_tvalid       ( wr_out_tvalid             ),
    .m_axis_tready        ( wr_out_tready           )
);

// 3. DEMUX: Input Kernel Stream (From Reader -> PEs)
axis_kernel_demux #(.DATA_WIDTH(C_M00_AXI_DATA_WIDTH)) demux_kernel (
    .sel_i                ( ker_module_sel          ),
    // Master Source 
    .s_axis_tdata         ( rd_ker_tdata            ), .s_axis_tvalid       ( rd_ker_tvalid             ), 
    .s_axis_tready        ( rd_ker_tready           ), .s_axis_tlast        ( rd_ker_tlast              ),
    // To Conv 
    .m0_axis_tdata        ( conv_s_axis_ker_data    ), .m0_axis_tvalid      ( conv_s_axis_ker_valid     ),
    .m0_axis_tready       ( conv_s_axis_ker_ready   ),
    // To Upsample 
    .m1_axis_tdata        ( up_s_axis_ker_data      ), .m1_axis_tvalid      ( up_s_axis_ker_valid       ),
    .m1_axis_tready       ( up_s_axis_ker_ready     ),
    // To Conv1x1 
    .m2_axis_tdata        ( conv1x1_s_axis_ker_data ), .m2_axis_tvalid      ( conv1x1_s_axis_ker_valid  ),
    .m2_axis_tready       ( conv1x1_s_axis_ker_ready)
);

// 4. DEMUX: Input Mem Stream (From Reader -> PEs)
axis_mem_demux #(.DATA_WIDTH(C_M00_AXI_DATA_WIDTH)) demux_mem (
    .sel_i                ( in_mem_module_sel       ),
    // Master Source 
    .s_axis_tdata         ( rd_in_mem_tdata         ), .s_axis_tvalid       ( rd_in_mem_tvalid       mem), 
    .s_axis_tready        ( rd_in_mem_tready        ), .s_axis_tlast        ( rd_in_mem_tlast        mem),
    // To Conv3x3 
    .m0_axis_tdata        ( conv_s_axis_mem_data    ), .m0_axis_tvalid      ( conv_s_axis_mem_valid     ),
    .m0_axis_tready       ( conv_s_axis_mem_ready   ),
    // To Crop 
    .m1_axis_tdata        ( crop_s_axis_mem_data    ), .m1_axis_tvalid      ( crop_s_axis_mem_valid     ),
    .m1_axis_tready       ( crop_s_axis_mem_ready   ),
    // To Conv1x1 
    .m2_axis_tdata        ( conv1x1_s_axis_mem_data ), .m2_axis_tvalid      ( conv1x1_s_axis_mem_valid  ),
    .m2_axis_tready       ( conv1x1_s_axis_mem_ready)
);

// ===========================================================================
// 5. PE INSTANTIATION
// ===========================================================================

// --- Conv3x3 Instance ---
top_conv3x3 #( .S_AXIS_DATA_WIDTH(C_M00_AXI_DATA_WIDTH), .M_AXIS_DATA_WIDTH(C_M00_AXI_DATA_WIDTH) ) inst_conv (
    .clk                  ( ap_clk                  ), .rst_n               ( ap_rst_n),
    // Weights (Direct con ect, exclusive to Conv) 
    .s_axis_ker_tdata_i   ( conv_s_axis_ker_data    ), .s_axis_ker_tvalid_i ( conv_s_axis_ker_valid     ),
    .s_axis_ker_tready_o  ( conv_s_axis_ker_ready   ), .s_axis_ker_tlast_i  (                           ),
    // Input (From Demux)  
    .s_axis_in_tdata_i    ( conv_s_axis_in_data     ), .s_axis_in_tvalid_i  ( conv_s_axis_in_valid      ),
    .s_axis_in_tready_o   ( conv_s_axis_in_ready    ), .s_axis_in_tlast_i   ( 1'b0                      ),
    // Memory 
    .s_axis_mem_tdata_i   ( conv_s_axis_mem_tdata   ), .s_axis_mem_tvalid_i ( conv_s_axis_mem_tvalid    ),
    .s_axis_mem_tready_o  ( conv_s_axis_mem_tready  ), .s_axis_mem_tlast_i  ( conv_s_axis_mem_tlast     ),
    // Output (To Mux)  
    .m_axis_tdata_o       ( conv_m_axis_out_data    ), .m_axis_tvalid_o     ( conv_m_axis_out_valid     ),
    .m_axis_tready_i      ( conv_m_axis_out_ready   ), 
    // Config  
    .num_kernels          ( cfg_num_kernels         ), 
    // Control Handshake  
    .in_ker_req_o         ( conv_req_ker            ), .in_ker_req_done_i   ( master_ker_done           ),
    .in_mem_req_o         ( conv_req_in             ), .in_mem_req_done_i   ( master_in_done            ),
    .out_mem_req_o        ( conv_req_out            ), .out_mem_req_done_i  ( master_out_done           ),
    .master_start         ( fsm_conv_start          ), .sequence_start_pulse_o ( conv3x3_restart        ),
    .idle                 ( conv_idle               ), .done                ( conv_done                 ), .ready       (                           )
);

// --- MaxPool Instance ---
top_maxpool #( .S_AXIS_DATA_WIDTH(C_M00_AXI_DATA_WIDTH), .M_AXIS_DATA_WIDTH(C_M00_AXI_DATA_WIDTH) ) inst_maxpool (
    .clk                  ( ap_clk                  ), .rst_n               ( ap_rst_n                  ),
    // Input (From Demux)
    .s_axis_in_tdata_i    ( pool_s_axis_in_data     ), .s_axis_in_tvalid_i  ( pool_s_axis_in_valid      ),
    .s_axis_in_tready_o   ( pool_s_axis_in_ready    ), .s_axis_in_tlast_i   (                           ),
    // Output (To Mux)
    .m_axis_tdata_o       ( pool_m_axis_out_data    ), .m_axis_tvalid_o     ( pool_m_axis_out_valid     ),
    .m_axis_tready_i      ( pool_m_axis_out_ready   ), .m_axis_tlast_o      (                           ),
    // Control Handshake
    .in_mem_req_o         ( pool_req_in             ), .in_mem_req_done_i   ( master_in_done            ),
    .out_mem_req_o        ( pool_req_out            ), .out_mem_req_done_i  ( master_out_done           ),
    .master_start         ( fsm_pool_start          ),
    .idle                 ( pool_idle               ), .done                ( pool_done                 )
);

// --- Reorder Instance ---
top_reorder #( .S_AXIS_DATA_WIDTH(C_M00_AXI_DATA_WIDTH), .M_AXIS_DATA_WIDTH(C_M00_AXI_DATA_WIDTH) )inst_reorder (
    .clk                  ( ap_clk                  ), .rst_n               ( ap_rst_n                  ),
    // Input (From Demux)
    .s_axis_in_tdata_i    ( reord_s_axis_in_data    ), .s_axis_in_tvalid_i  ( reord_s_axis_in_valid     ),
    .s_axis_in_tready_o   ( reord_s_axis_in_ready   ), .s_axis_in_tlast_i   (                           ),
    // Output (To Mux)
    .m_axis_tdata_o       ( reord_m_axis_out_data   ), .m_axis_tvalid_o     ( reord_m_axis_out_valid    ),
    .m_axis_tready_i      ( reord_m_axis_out_ready  ), .m_axis_tlast_o      (                           ),
    // Control Handshake
    .in_mem_req_o         ( reorder_req_in          ), .in_mem_req_done_i   ( master_in_done            ),
    .out_mem_req_o        ( reorder_req_out         ), .out_mem_req_done_i  ( master_out_done           ),
    .master_start         ( fsm_reorder_start       ),
    .idle                 ( reorder_idle            ), .done                ( reorder_done              )
);

// --- Crop and Copy Instance ---
top_image_crop #( .S_AXIS_DATA_WIDTH(C_M00_AXI_DATA_WIDTH), .M_AXIS_DATA_WIDTH(C_M00_AXI_DATA_WIDTH) ) inst_image_crop (
    .clk                  ( ap_clk                  ), .rst_n               ( ap_rst_n),
    // Input (From Demux)  
    .s_axis_in_tdata_i    ( crop_s_axis_in_data     ), .s_axis_in_tvalid_i  ( crop_s_axis_in_valid      ),
    .s_axis_in_tready_o   ( crop_s_axis_in_ready    ), .s_axis_in_tlast_i   ( 1'b0                      ),
    // Memory
    .s_axis_mem_tdata_i   ( crop_s_axis_mem_tdata   ), .s_axis_mem_tvalid_i ( crop_s_axis_mem_tvalid    ),
    .s_axis_mem_tready_o  ( crop_s_axis_mem_tready  ), .s_axis_mem_tlast_i  ( crop_s_axis_mem_tlast     ),
    // Output (To Mux)  
    .m_axis_tdata_o       ( crop_m_axis_out_data    ), .m_axis_tvalid_o     ( crop_m_axis_out_valid     ),
    .m_axis_tready_i      ( crop_m_axis_out_ready   ), 
    // Config
    .i_crop_x             ( fsm_crop_x              ), .i_crop_y            ( fsm_crop_y                ),
    .i_crop_w             ( fsm_crop_w              ), .i_crop_h            ( fsm_crop_h                ),
    // Control Handshake  
    .in_mem_req_o         ( crop_req_in             ), .in_mem_req_done_i   ( master_in_done            ),
    .out_mem_req_o        ( crop_req_out            ), .out_mem_req_done_i  ( master_out_done           ),
    .master_start         ( fsm_crop_start          ),
    .idle                 ( crop_idle               ), .done                ( crop_done                 ), .ready       (                           )
);

// --- Upconv2x2 Instance ---
top_upconv2x2 #( .S_AXIS_DATA_WIDTH(C_M00_AXI_DATA_WIDTH), .M_AXIS_DATA_WIDTH(C_M00_AXI_DATA_WIDTH) ) inst_upconv2x2 (
    .clk                  ( ap_clk                  ), .rst_n               ( ap_rst_n                  ),
    // Weights (Direct con ect, exclusive to Conv) 
    .s_axis_ker_tdata_i   ( up_s_axis_ker_data      ), .s_axis_ker_tvalid_i ( up_s_axis_ker_valid       ),
    .s_axis_ker_tready_o  ( up_s_axis_ker_ready     ), .s_axis_ker_tlast_i  ( rd_ker_tlast              ),
    // Input (From Demux)
    .s_axis_in_tdata_i    ( up_s_axis_in_data       ), .s_axis_in_tvalid_i  ( up_s_axis_in_valid        ),
    .s_axis_in_tready_o   ( up_s_axis_in_ready      ), .s_axis_in_tlast_i   (                           ),
    // Output (To Mux)
    .m_axis_tdata_o       ( up_m_axis_out_data      ), .m_axis_tvalid_o     ( up_m_axis_out_valid       ),
    .m_axis_tready_i      ( up_m_axis_out_ready     ), .m_axis_tlast_o      (                           ),
    // Control Handshake
    .in_ker_req_o         ( up_req_ker              ), .in_ker_req_done_i   ( master_ker_done           ),
    .in_mem_req_o         ( up_req_in               ), .in_mem_req_done_i   ( master_in_done            ),
    .out_mem_req_o        ( up_req_out              ), .out_mem_req_done_i  ( master_out_done           ),
    .master_start         ( fsm_up_start            ),
    .idle                 ( up_idle                 ), .done                ( up_done                   )
);

// --- Conv1x1 Instance ---
top_conv1x1 #( .S_AXIS_DATA_WIDTH(C_M00_AXI_DATA_WIDTH), .M_AXIS_DATA_WIDTH(C_M00_AXI_DATA_WIDTH) ) inst_conv (
    .clk                  ( ap_clk                  ), .rst_n               ( ap_rst_n),
    // Weights (Direct con ect, exclusive to Conv) 
    .s_axis_ker_tdata_i   ( conv1x1_s_axis_ker_data    ), .s_axis_ker_tvalid_i ( conv1x1_s_axis_ker_valid     ),
    .s_axis_ker_tready_o  ( conv1x1_s_axis_ker_ready   ), .s_axis_ker_tlast_i  (                              ),
    // Input (From Demux)  
    .s_axis_in_tdata_i    ( conv1x1_s_axis_in_data     ), .s_axis_in_tvalid_i  ( conv1x1_s_axis_in_valid      ),
    .s_axis_in_tready_o   ( conv1x1_s_axis_in_ready    ), .s_axis_in_tlast_i   ( 1'b0                         ),
    // Memory
    .s_axis_mem_tdata_i   ( conv1x1_s_axis_mem_tdata   ), .s_axis_mem_tvalid_i ( conv1x1_s_axis_mem_tvalid    ),
    .s_axis_mem_tready_o  ( conv1x1_s_axis_mem_tready  ), .s_axis_mem_tlast_i  ( conv1x1_s_axis_mem_tlast     ),
    // Output (To Mux)  
    .m_axis_tdata_o       ( conv1x1_m_axis_out_data    ), .m_axis_tvalid_o     ( conv1x1_m_axis_out_valid     ),
    .m_axis_tready_i      ( conv1x1_m_axis_out_ready   ), 
    // Config  
    .num_kernels          ( cfg_num_kernels            ), 
    // Control Handshake  
    .in_ker_req_o         ( conv1x1_req_ker            ), .in_ker_req_done_i   ( master_ker_done              ),
    .in_mem_req_o         ( conv1x1_req_in             ), .in_mem_req_done_i   ( master_in_done               ),
    .out_mem_req_o        ( conv1x1_req_out            ), .out_mem_req_done_i  ( master_out_done              ),
    .master_start         ( fsm_conv1x1_start          ), .sequence_start_pulse_o ( conv1x1_restart           ),
    .idle                 ( conv1x1_idle               ), .done                ( conv1x1_done                 ), .ready       (                           )
);

endmodule