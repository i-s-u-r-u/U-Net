`default_nettype none

module axi_write_master #(
  // Set to the address width of the interface
  parameter integer C_M_AXI_ADDR_WIDTH  = 32,

  // Set the data width of the interface
  // Range: 32, 64, 128, 256, 512, 1024
  parameter integer C_M_AXI_DATA_WIDTH  = 32,

  // Width of the ctrl_xfer_size_in_bytes input
  // Range: 16:C_M_AXI_ADDR_WIDTH
  parameter integer C_XFER_SIZE_WIDTH   = C_M_AXI_ADDR_WIDTH,

  // Specifies the maximum number of AXI4 transactions that may be outstanding.
  parameter integer C_MAX_OUTSTANDING   = 32,

  // Includes a data fifo between the AXI4-Stream slave and the AXI4 write
  // channel master.  Depth is set to 32.
  parameter integer C_INCLUDE_DATA_FIFO = 0
)
(
  // AXI Interface
  input  wire                            aclk,
  input  wire                            areset,

  // Control signals
  input  wire                            ctrl_start,              // Pulse high for one cycle to begin reading
  output wire                            ctrl_done,               // Pulses high for one cycle when transfer request is complete
  // The following ctrl signals are sampled when ctrl_start is asserted
  input  wire [C_M_AXI_ADDR_WIDTH-1:0]   ctrl_addr_offset,        // Starting Address offset
  input  wire [C_XFER_SIZE_WIDTH-1:0]    ctrl_xfer_size_in_bytes, // Length in number of bytes, limited by the address width.

  // AXI4 master interface (write only)
  output wire                            m_axi_awvalid,
  input  wire                            m_axi_awready,
  output wire [C_M_AXI_ADDR_WIDTH-1:0]   m_axi_awaddr,
  output wire [7:0]                      m_axi_awlen,             // Transaction length in terms of beats

  output wire                            m_axi_wvalid,
  input  wire                            m_axi_wready,
  output wire [C_M_AXI_DATA_WIDTH-1:0]   m_axi_wdata,
  output wire [C_M_AXI_DATA_WIDTH/8-1:0] m_axi_wstrb,
  output wire                            m_axi_wlast,

  input  wire                            m_axi_bvalid,
  output wire                            m_axi_bready,
  // AXI4-Stream interface
  input  wire                            s_axis_aclk,
  input  wire                            s_axis_areset,
  input  wire                            s_axis_tvalid,
  output wire                            s_axis_tready,
  input  wire  [C_M_AXI_DATA_WIDTH-1:0]  s_axis_tdata

);

timeunit 1ps;
timeprecision 1ps;

///////////////////////////////////////////////////////////////////////////////
// functions
///////////////////////////////////////////////////////////////////////////////
function integer f_min (
  input integer a,
  input integer b
);
  f_min = (a < b) ? a : b;
endfunction

/////////////////////////////////////////////////////////////////////////////
// Local Parameters
/////////////////////////////////////////////////////////////////////////////
localparam integer LP_DW_BYTES                   = C_M_AXI_DATA_WIDTH/8;
localparam integer LP_LOG_DW_BYTES               = $clog2(LP_DW_BYTES);
localparam integer LP_MAX_BURST_LENGTH           = 256;   // Max AXI Protocol burst length
localparam integer LP_MAX_BURST_BYTES            = 4096;  // Max AXI Protocol burst size in bytes
localparam integer LP_AXI_BURST_LEN              = f_min(LP_MAX_BURST_BYTES/LP_DW_BYTES, LP_MAX_BURST_LENGTH);
localparam integer LP_LOG_BURST_LEN              = $clog2(LP_AXI_BURST_LEN);
localparam integer LP_LOG_MAX_W_TO_AW            = 8; // Allow up to 256 outstanding w to aw transactions
localparam integer LP_TOTAL_LEN_WIDTH            = C_XFER_SIZE_WIDTH-LP_LOG_DW_BYTES;
localparam integer LP_TRANSACTION_CNTR_WIDTH     = LP_TOTAL_LEN_WIDTH-LP_LOG_BURST_LEN;
localparam [C_M_AXI_ADDR_WIDTH-1:0] LP_ADDR_MASK = LP_DW_BYTES*LP_AXI_BURST_LEN - 1;
localparam integer LP_FIFO_DEPTH                 = 32;
localparam integer LP_FIFO_READ_LATENCY          = 1; // 2: Registered output on BRAM, 1: Registered output on LUTRAM
localparam integer LP_FIFO_COUNT_WIDTH           = $clog2(LP_FIFO_DEPTH)+1;
localparam integer LP_OUTSTANDING_CNTR_WIDTH     = $clog2(C_MAX_OUTSTANDING+1);

/////////////////////////////////////////////////////////////////////////////
// Variables
/////////////////////////////////////////////////////////////////////////////
// Control
logic                                 done = 1'b0;                      // Indicates the completion of the entire write transfer
logic                                 has_partial_bursts;               // Indicates if the total length isn't an exact multiple of a single burst
logic                                 ctrl_start_d1 = 1'b0;             // Delayed version of ctrl_start
logic [C_M_AXI_ADDR_WIDTH-1:0]        addr_offset_r;                    // Stores the offset address for next burst, incremented during transactions
logic [LP_TOTAL_LEN_WIDTH-1:0]        total_len_r;                      // Total no. of beats in the transfer, rounded up to the nearest burst length
logic [LP_LOG_DW_BYTES   -1:0]        byte_remainder_r;                 // Stores number of remaining bytes after full burst writes
logic [LP_DW_BYTES   -1:0]            final_strb;                       // Byte strobe for the final data beat when not all bytes are valid
logic                                 start    = 1'b0;                  // Indicates the start of a transaction
logic                                 start_d1 = 1'b0;                  // Delayed version of start for edge detection or pipeline logic
logic [LP_TRANSACTION_CNTR_WIDTH-1:0] num_transactions;                 // Number of burst transactions
logic [LP_LOG_BURST_LEN-1:0]          final_burst_len;                  // Indicates how many data beats the last burst will carry
logic                                 single_transaction;               // High when only one burst is needed for the transaction
// Write data channel
logic                                 s_axis_tready_n;                  // Active-low signal that blocks axis input when high
logic                                 m_axi_wvalid_i;                   // Internal version of m_axi_wvalid signal to axi master write data channel
logic                                 wxfer;                            // Unregistered write data transfer
logic                                 wfirst = 1'b1;                    // Indicates if the current data beat is the first in a burst
logic                                 load_burst_cntr;                  //Triggers loading of wxfers_to_go counter with burst length
logic [LP_LOG_BURST_LEN-1:0]          wxfers_to_go;                     // Used for simulation debug - Remaining number of data beats in the current burst transaction
logic [LP_TRANSACTION_CNTR_WIDTH-1:0] w_transactions_to_go;             // Remaining burst transactions to go
logic                                 w_final_transaction;              // High when the current burst is the final burst
logic                                 w_final_transfer;                 // High during the last data beat if the final burst
logic                                 w_almost_final_transaction = 1'b0;// High if next burst will be the final one (Used to prepare final strobe logic)
logic                                 w_running = 1'b0;                 // Indicates active data writing is ongoing
// Write address channel
logic                                 awxfer;                           // High when an address beat is transferred
logic                                 awvalid_r    = 1'b0;              // Registered version of m_axi_awvalid (Holds until handshake completes)
logic [C_M_AXI_ADDR_WIDTH-1:0]        addr;                             // Current write address sent on aw channel 
logic                                 wfirst_d1    = 1'b0;              // Delayed version of wfirst; used to sync address generation with data path
logic                                 wfirst_pulse = 1'b0;              // One-cycle pulse when a new burst starts, may trigger address calculation
logic [LP_LOG_MAX_W_TO_AW-1:0]        dbg_w_to_aw_outstanding;          // Tracks outstanding write bursts(address sent, data pending). Debug signal
logic                                 idle_aw;                          // High when address channel is idle
logic [LP_TRANSACTION_CNTR_WIDTH-1:0] aw_transactions_to_go;            // Number of write address bursts left to issue
logic                                 aw_final_transaction;             // True when current aw is the final transaction in the whole burst series
// Write response channel
wire                                  bxfer;                            // True when a write response is received
logic [LP_TRANSACTION_CNTR_WIDTH-1:0] b_transactions_to_go;             // Number of write responses wtill expected
logic                                 b_final_transaction;              // True when the last B response is received
logic                                 stall_aw;                         // Used to stall issueing of new aw transactions if responses are pending and outstanding limit is hit
logic [LP_OUTSTANDING_CNTR_WIDTH-1:0] outstanding_vacancy_count;        // Remaining slots available for outstanding axi transactions

/////////////////////////////////////////////////////////////////////////////
// Control logic
/////////////////////////////////////////////////////////////////////////////
assign ctrl_done = done;

// Count the number of transfers and assert done when the last m_axi_bvalid is received.
always @(posedge aclk) begin
  // Write response received and the last transaction response is received
 done <= bxfer & b_final_transaction;
    // done <= b_final_transaction;
  // done <= bxfer & w_final_transfer;
end

always @(posedge aclk) begin
  // Delayed version of ctrl_start
  ctrl_start_d1 <= ctrl_start;
end

always @(posedge aclk) begin
  if (ctrl_start) begin
    // Round transfer size up to integer value of the axi interface data width. Convert to axi_arlen format which is length -1.
    // Rounds up to beats of axi transactions
    total_len_r <= ctrl_xfer_size_in_bytes[0+:LP_LOG_DW_BYTES] > 0
                      ? ctrl_xfer_size_in_bytes[LP_LOG_DW_BYTES+:LP_TOTAL_LEN_WIDTH]
                      : ctrl_xfer_size_in_bytes[LP_LOG_DW_BYTES+:LP_TOTAL_LEN_WIDTH] - 1'b1;
    // Align transfer to burst length to avoid AXI protocol issues if starting address is not correctly aligned.
    addr_offset_r <= ctrl_addr_offset & ~LP_ADDR_MASK;
    byte_remainder_r <= ctrl_xfer_size_in_bytes[0+:LP_LOG_DW_BYTES]-1'b1;
  end
end

// Determine how many full burst to issue and if there are any partial bursts.
// Number of Burst Transactions
assign num_transactions = total_len_r[LP_LOG_BURST_LEN+:LP_TRANSACTION_CNTR_WIDTH];
// If the total length is less than burst length, the burst transation is partial
assign has_partial_bursts = total_len_r[0+:LP_LOG_BURST_LEN] == '1 ? 1'b0 : 1'b1;

always @(posedge aclk) begin
  start <= ctrl_start_d1;
  // Holds the no. of beats in the final burst transaction.
  final_burst_len  <= total_len_r[0+:LP_LOG_BURST_LEN];
end

// Special case if there is only 1 AXI transaction.
assign single_transaction = (num_transactions == '0) ? 1'b1 : 1'b0;

/////////////////////////////////////////////////////////////////////////////
// AXI Write Data Channel
/////////////////////////////////////////////////////////////////////////////
// Used to gate valid/ready signals with running so transfers don't occur before the
// xfer size is known.
always @(posedge aclk) begin
  if (areset) begin
    // Reset active data writing
    w_running <= 1'b0;
  end
  else begin
    // If start is asserted, then start writing data or final transaction deasserted, or latch previous state
    w_running <= start            ? 1'b1 :
                 w_final_transfer ? 1'b0 :
                                    w_running ;
  end
end

generate
if (C_INCLUDE_DATA_FIFO == 1) begin : gen_fifo

  // xpm_fifo_sync: Synchronous FIFO
  // Xilinx Parameterized Macro, Version 2017.4
  xpm_fifo_sync # (
    .FIFO_MEMORY_TYPE    ( "distributed"        ) ,
    .ECC_MODE            ( "no_ecc"            ) ,
    .FIFO_WRITE_DEPTH    ( LP_FIFO_DEPTH       ) ,
    .WRITE_DATA_WIDTH    ( C_M_AXI_DATA_WIDTH  ) ,
    .READ_MODE           ( "fwft"              ) ,
    .READ_DATA_WIDTH     ( C_M_AXI_DATA_WIDTH  ) ,
    .FIFO_READ_LATENCY   ( LP_FIFO_READ_LATENCY)
  )
  inst_xpm_fifo_sync (
    .sleep         ( 1'b0                     ) ,
    .rst           ( areset                   ) ,
    .wr_clk        ( aclk                     ) ,
    .wr_en         ( s_axis_tvalid            ) ,
    .din           ( s_axis_tdata             ) ,
    .full          ( s_axis_tready_n          ) ,
    .rd_en         ( m_axi_wready & w_running ) ,
    .dout          ( m_axi_wdata              ) ,
    .data_valid    ( m_axi_wvalid_i           ) ,
    // Required ports but not used
    .injectsbiterr ( 1'b0                     ) ,
    .injectdbiterr ( 1'b0                     ) ,
    .overflow      (                          ) ,
    .prog_full     (                          ) ,
    .wr_data_count (                          ) ,
    .almost_full   (                          ) ,
    .wr_ack        (                          ) ,
    .wr_rst_busy   (                          ) ,
    .empty         (                          ) ,
    .prog_empty    (                          ) ,
    .rd_data_count (                          ) ,
    .almost_empty  (                          ) ,
    .underflow     (                          ) ,
    .rd_rst_busy   (                          ) ,
    .sbiterr       (                          ) ,
    .dbiterr       (                          )
  );

  assign s_axis_tready = ~s_axis_tready_n;
  assign m_axi_wvalid = m_axi_wvalid_i & w_running;

end
else begin : gen_no_fifo
  // Gate valid/ready signals with running so transfers don't occur before the
  // xfer size is known.
  // Only valid slave data is valid and when active data running
  assign m_axi_wvalid  = s_axis_tvalid & w_running;
  assign m_axi_wdata   = s_axis_tdata;
  // Only high when write master is ready and when active data running
  assign s_axis_tready = m_axi_wready & w_running;
end
endgenerate

// Handshake condition (When m_axi_wvalid is high and m_axi_wready is high)
assign wxfer = m_axi_wvalid & m_axi_wready;

// Indicates final write transaction
assign w_final_transfer = m_axi_wlast & w_final_transaction & wxfer;
// Indicates which bytes of the transaction is valid
assign m_axi_wstrb   = m_axi_wlast & w_final_transaction ? final_strb : {(C_M_AXI_DATA_WIDTH/8){1'b1}};

always @(posedge aclk) begin
  final_strb[0] <= 1'b1;
  for (int i = 1; i < LP_DW_BYTES; i = i + 1) begin : loop
    // Generates the strobe logic for the final data beat
    final_strb[i] <= i > byte_remainder_r  ? 1'b0 : 1'b1;
  end
end

always @(posedge aclk) begin
  if (areset) begin
    // After a reset, it indicates that the current beat is the first transaction in burst
    wfirst <= 1'b1;
  end
  else begin
    // if the handshake is done, assigns the m_axi_wlast signal to wfirst else latch the previous state
    wfirst <= wxfer ? m_axi_wlast : wfirst;
  end
end

// Load burst counter with partial burst if on final transaction or if there is only 1 transaction
assign load_burst_cntr = (wxfer & m_axi_wlast & w_almost_final_transaction) || (start & single_transaction);
// Tracks the number of burst transactions
counter #(
  .C_WIDTH ( LP_LOG_BURST_LEN         ) ,
  .C_INIT  ( {LP_LOG_BURST_LEN{1'b1}} )
)
inst_burst_cntr (
  .clk        ( aclk            ) ,
  .clken      ( 1'b1            ) ,
  .rst        ( areset          ) ,
  .load       ( load_burst_cntr ) ,
  .incr       ( 1'b0            ) ,
  .decr       ( wxfer           ) ,
  .load_value ( final_burst_len ) ,
  .count      ( wxfers_to_go    ) ,
  .is_zero    ( m_axi_wlast     )
);
// Counts down the number of transactions to send.
counter #(
  .C_WIDTH ( LP_TRANSACTION_CNTR_WIDTH         ) ,
  .C_INIT  ( {LP_TRANSACTION_CNTR_WIDTH{1'b0}} )
)
inst_w_transaction_cntr (
  .clk        ( aclk                 ) ,
  .clken      ( 1'b1                 ) ,
  .rst        ( areset               ) ,
  .load       ( start                ) ,
  .incr       ( 1'b0                 ) ,
  .decr       ( wxfer & m_axi_wlast  ) ,
  .load_value ( num_transactions     ) ,
  .count      ( w_transactions_to_go ) ,
  .is_zero    ( w_final_transaction  )
);

always @(*) begin
  // Indicates the next burst transaction will be the last one
  w_almost_final_transaction <= (w_transactions_to_go == 1) ? 1'b1 : 1'b0;
end

/////////////////////////////////////////////////////////////////////////////
// AXI Write Address Channel
/////////////////////////////////////////////////////////////////////////////
// The address channel samples the data channel and send out transactions when
// first beat of m_axi_wdata is asserted. This ensures that address requests are not
// sent without data on the way.

assign m_axi_awvalid = awvalid_r;
// Handshake logic for the address channel
assign awxfer = m_axi_awvalid & m_axi_awready;

always @(posedge aclk) begin
  if (areset) begin
    awvalid_r <= 1'b0;
  end
  else begin
    awvalid_r <= ~idle_aw & ~awvalid_r & ~stall_aw ? 1'b1 :
                 m_axi_awready         ? 1'b0 :
                                         awvalid_r;
  end
end

assign m_axi_awaddr = addr;

// Increment to next address after each transaction is issued.
always @(posedge aclk) begin
  addr <= start  ? addr_offset_r :
          awxfer ? addr + LP_DW_BYTES*LP_AXI_BURST_LEN :
                   addr;
end

assign m_axi_awlen   = aw_final_transaction || (start & single_transaction) ? final_burst_len : LP_AXI_BURST_LEN- 1;

// Tracks outstanding write bursts(address sent, data pending). Debug signal
counter #(
  .C_WIDTH (LP_LOG_MAX_W_TO_AW),
  .C_INIT ({LP_LOG_MAX_W_TO_AW{1'b0}})
)
inst_w_to_aw_cntr (
  .clk        ( aclk                    ) ,
  .clken      ( 1'b1                    ) ,
  .rst        ( areset                  ) ,
  .load       ( 1'b0                    ) ,
  .incr       ( wfirst_pulse            ) ,
  .decr       ( awxfer                  ) ,
  .load_value ( '0                      ) ,
  .count      ( dbg_w_to_aw_outstanding ) ,
  .is_zero    ( idle_aw                 )
);

always @(posedge aclk) begin
  // Delayed version of wfirst; used to sync address generation with data path
  wfirst_d1 <= m_axi_wvalid & wfirst;
end

always @(posedge aclk) begin
  // One-cycle pulse when a new burst starts, may trigger address calculation
  wfirst_pulse <= m_axi_wvalid & wfirst & ~wfirst_d1;
end

// Counts down the number of transactions to send.
counter #(
  .C_WIDTH ( LP_TRANSACTION_CNTR_WIDTH         ) ,
  .C_INIT  ( {LP_TRANSACTION_CNTR_WIDTH{1'b0}} )
)
inst_aw_transaction_cntr (
  .clk        ( aclk                   ) ,
  .clken      ( 1'b1                   ) ,
  .rst        ( areset                 ) ,
  .load       ( start                  ) ,
  .incr       ( 1'b0                   ) ,
  .decr       ( awxfer                 ) ,
  .load_value ( num_transactions       ) ,
  .count      ( aw_transactions_to_go  ) ,
  .is_zero    ( aw_final_transaction   )
);

/////////////////////////////////////////////////////////////////////////////
// AXI Write Response Channel
/////////////////////////////////////////////////////////////////////////////
assign m_axi_bready = 1'b1;
assign bxfer = m_axi_bready & m_axi_bvalid;

// Counts down the number of transactions to send.
counter #(
  .C_WIDTH ( LP_TRANSACTION_CNTR_WIDTH         ) ,
  .C_INIT  ( {LP_TRANSACTION_CNTR_WIDTH{1'b0}} )
)
inst_b_transaction_cntr (
  .clk        ( aclk                 ) ,
  .clken      ( 1'b1                 ) ,
  .rst        ( areset               ) ,
  .load       ( start                ) ,
  .incr       ( 1'b0                 ) ,
  .decr       ( bxfer                ) ,
  .load_value ( num_transactions     ) ,
  .count      ( b_transactions_to_go ) ,
  .is_zero    ( b_final_transaction  )
);

// Keeps track of the number of outstanding transactions. Stalls
// when the value is reached so that the FIFO won't overflow.
// If no FIFO present, then just limit at max outstanding transactions.
counter #(
  .C_WIDTH ( LP_OUTSTANDING_CNTR_WIDTH                       ) ,
  .C_INIT  ( C_MAX_OUTSTANDING[0+:LP_OUTSTANDING_CNTR_WIDTH] )
)
inst_aw_to_b_transaction_cntr (
  .clk        ( aclk                              ) ,
  .clken      ( 1'b1                              ) ,
  .rst        ( areset                            ) ,
  .load       ( 1'b0                              ) ,
  .incr       ( awxfer                            ) ,
  .decr       ( bxfer                             ) ,
  .load_value ( {LP_OUTSTANDING_CNTR_WIDTH{1'b0}} ) ,
  .count      ( outstanding_vacancy_count         ) ,
  .is_zero    ( stall_aw                          )
);

endmodule : axi_write_master

`default_nettype wire


// `default_nettype none

// module axi_write_master #(
//   // Set to the address width of the interface
//   parameter integer C_M_AXI_ADDR_WIDTH  = 64,

//   // Set the data width of the interface
//   // Range: 32, 64, 128, 256, 512, 1024
//   parameter integer C_M_AXI_DATA_WIDTH  = 32,

//   // Width of the ctrl_xfer_size_in_bytes input
//   // Range: 16:C_M_AXI_ADDR_WIDTH
//   parameter integer C_XFER_SIZE_WIDTH   = C_M_AXI_ADDR_WIDTH,

//   // Specifies the maximum number of AXI4 transactions that may be outstanding.
//   parameter integer C_MAX_OUTSTANDING   = 32,

//   // Includes a data fifo between the AXI4-Stream slave and the AXI4 write
//   // channel master.  Depth is set to 32.
//   parameter integer C_INCLUDE_DATA_FIFO = 0
// )
// (
//   // AXI Interface
//   input  wire                            aclk,
//   input  wire                            areset,

//   // Control signals
//   input  wire                            ctrl_start,              // Pulse high for one cycle to begin reading
//   output wire                            ctrl_done,               // Pulses high for one cycle when transfer request is complete
//   // The following ctrl signals are sampled when ctrl_start is asserted
//   input  wire [C_M_AXI_ADDR_WIDTH-1:0]   ctrl_addr_offset,        // Starting Address offset
//   input  wire [C_XFER_SIZE_WIDTH-1:0]    ctrl_xfer_size_in_bytes, // Length in number of bytes, limited by the address width.

//   // AXI4 master interface (write only)
//   output wire                            m_axi_awvalid,
//   input  wire                            m_axi_awready,
//   output wire [C_M_AXI_ADDR_WIDTH-1:0]   m_axi_awaddr,
//   output wire [7:0]                      m_axi_awlen,             // Transaction length in terms of beats

//   output wire                            m_axi_wvalid,
//   input  wire                            m_axi_wready,
//   output wire [C_M_AXI_DATA_WIDTH-1:0]   m_axi_wdata,
//   output wire [C_M_AXI_DATA_WIDTH/8-1:0] m_axi_wstrb,
//   output wire                            m_axi_wlast,

//   input  wire                            m_axi_bvalid,
//   output wire                            m_axi_bready,
//   // AXI4-Stream interface
//   input  wire                            s_axis_aclk,
//   input  wire                            s_axis_areset,
//   input  wire                            s_axis_tvalid,
//   output wire                            s_axis_tready,
//   input  wire  [C_M_AXI_DATA_WIDTH-1:0]  s_axis_tdata

// );

// timeunit 1ps;
// timeprecision 1ps;

// ///////////////////////////////////////////////////////////////////////////////
// // functions
// ///////////////////////////////////////////////////////////////////////////////
// function integer f_min (
//   input integer a,
//   input integer b
// );
//   f_min = (a < b) ? a : b;
// endfunction

// /////////////////////////////////////////////////////////////////////////////
// // Local Parameters
// /////////////////////////////////////////////////////////////////////////////
// localparam integer LP_DW_BYTES                   = C_M_AXI_DATA_WIDTH/8;
// localparam integer LP_LOG_DW_BYTES               = $clog2(LP_DW_BYTES);
// localparam integer LP_MAX_BURST_LENGTH           = 256;   // Max AXI Protocol burst length
// localparam integer LP_MAX_BURST_BYTES            = 4096;  // Max AXI Protocol burst size in bytes
// localparam integer LP_AXI_BURST_LEN              = f_min(LP_MAX_BURST_BYTES/LP_DW_BYTES, LP_MAX_BURST_LENGTH);
// localparam integer LP_LOG_BURST_LEN              = $clog2(LP_AXI_BURST_LEN);
// localparam integer LP_LOG_MAX_W_TO_AW            = 8; // Allow up to 256 outstanding w to aw transactions
// localparam integer LP_TOTAL_LEN_WIDTH            = C_XFER_SIZE_WIDTH-LP_LOG_DW_BYTES;
// localparam integer LP_TRANSACTION_CNTR_WIDTH     = LP_TOTAL_LEN_WIDTH-LP_LOG_BURST_LEN;
// localparam [C_M_AXI_ADDR_WIDTH-1:0] LP_ADDR_MASK = LP_DW_BYTES*LP_AXI_BURST_LEN - 1;
// localparam integer LP_FIFO_DEPTH                 = 32;
// localparam integer LP_FIFO_READ_LATENCY          = 1; // 2: Registered output on BRAM, 1: Registered output on LUTRAM
// localparam integer LP_FIFO_COUNT_WIDTH           = $clog2(LP_FIFO_DEPTH)+1;
// localparam integer LP_OUTSTANDING_CNTR_WIDTH     = $clog2(C_MAX_OUTSTANDING+1);

// /////////////////////////////////////////////////////////////////////////////
// // Variables
// /////////////////////////////////////////////////////////////////////////////
// // Control
// logic                                 done = 1'b0;                      // Indicates the completion of the entire write transfer
// logic                                 has_partial_bursts;               // Indicates if the total length isn't an exact multiple of a single burst
// logic                                 ctrl_start_d1 = 1'b0;             // Delayed version of ctrl_start
// logic [C_M_AXI_ADDR_WIDTH-1:0]        addr_offset_r;                    // Stores the offset address for next burst, incremented during transactions
// logic [LP_TOTAL_LEN_WIDTH-1:0]        total_len_r;                      // Total no. of beats in the transfer, rounded up to the nearest burst length
// logic [LP_LOG_DW_BYTES   -1:0]        byte_remainder_r;                 // Stores number of remaining bytes after full burst writes
// logic [LP_DW_BYTES   -1:0]            final_strb;                       // Byte strobe for the final data beat when not all bytes are valid
// logic                                 start    = 1'b0;                  // Indicates the start of a transaction
// logic                                 start_d1 = 1'b0;                  // Delayed version of start for edge detection or pipeline logic
// logic [LP_TRANSACTION_CNTR_WIDTH-1:0] num_transactions;                 // Number of burst transactions
// logic [LP_LOG_BURST_LEN-1:0]          final_burst_len;                  // Indicates how many data beats the last burst will carry
// logic                                 single_transaction;               // High when only one burst is needed for the transaction
// // Write data channel
// logic                                 s_axis_tready_n;                  // Active-low signal that blocks axis input when high
// logic                                 m_axi_wvalid_i;                   // Internal version of m_axi_wvalid signal to axi master write data channel
// logic                                 wxfer;                            // Unregistered write data transfer
// logic                                 wfirst = 1'b1;                    // Indicates if the current data beat is the first in a burst
// logic                                 load_burst_cntr;                  //Triggers loading of wxfers_to_go counter with burst length
// logic [LP_LOG_BURST_LEN-1:0]          wxfers_to_go;                     // Used for simulation debug - Remaining number of data beats in the current burst transaction
// logic [LP_TRANSACTION_CNTR_WIDTH-1:0] w_transactions_to_go;             // Remaining burst transactions to go
// logic                                 w_final_transaction;              // High when the current burst is the final burst
// logic                                 w_final_transfer;                 // High during the last data beat if the final burst
// logic                                 w_almost_final_transaction = 1'b0;// High if next burst will be the final one (Used to prepare final strobe logic)
// logic                                 w_running = 1'b0;                 // Indicates active data writing is ongoing
// // Write address channel
// logic                                 awxfer;                           // High when an address beat is transferred
// logic                                 awvalid_r    = 1'b0;              // Registered version of m_axi_awvalid (Holds until handshake completes)
// logic [C_M_AXI_ADDR_WIDTH-1:0]        addr;                             // Current write address sent on aw channel 
// logic                                 wfirst_d1    = 1'b0;              // Delayed version of wfirst; used to sync address generation with data path
// logic                                 wfirst_pulse = 1'b0;              // One-cycle pulse when a new burst starts, may trigger address calculation
// logic [LP_LOG_MAX_W_TO_AW-1:0]        dbg_w_to_aw_outstanding;          // Tracks outstanding write bursts(address sent, data pending). Debug signal
// logic                                 idle_aw;                          // High when address channel is idle
// logic [LP_TRANSACTION_CNTR_WIDTH-1:0] aw_transactions_to_go;            // Number of write address bursts left to issue
// logic                                 aw_final_transaction;             // True when current aw is the final transaction in the whole burst series
// // Write response channel
// wire                                  bxfer;                            // True when a write response is received
// logic [LP_TRANSACTION_CNTR_WIDTH-1:0] b_transactions_to_go;             // Number of write responses wtill expected
// logic                                 b_final_transaction;              // True when the last B response is received
// logic                                 stall_aw;                         // Used to stall issueing of new aw transactions if responses are pending and outstanding limit is hit
// logic [LP_OUTSTANDING_CNTR_WIDTH-1:0] outstanding_vacancy_count;        // Remaining slots available for outstanding axi transactions

// /////////////////////////////////////////////////////////////////////////////
// // Control logic
// /////////////////////////////////////////////////////////////////////////////
// assign ctrl_done = done;

// // Count the number of transfers and assert done when the last m_axi_bvalid is received.
// always @(posedge aclk) begin
//   // Write response received and the last transaction response is received
//   done <= bxfer & b_final_transaction;
//   // done <= bxfer & w_final_transfer;
// end

// always @(posedge aclk) begin
//   // Delayed version of ctrl_start
//   ctrl_start_d1 <= ctrl_start;
// end

// always @(posedge aclk) begin
//   if (ctrl_start) begin
//     // Round transfer size up to integer value of the axi interface data width. Convert to axi_arlen format which is length -1.
//     // Rounds up to beats of axi transactions
//     total_len_r <= ctrl_xfer_size_in_bytes[0+:LP_LOG_DW_BYTES] > 0
//                       ? ctrl_xfer_size_in_bytes[LP_LOG_DW_BYTES+:LP_TOTAL_LEN_WIDTH]
//                       : ctrl_xfer_size_in_bytes[LP_LOG_DW_BYTES+:LP_TOTAL_LEN_WIDTH] - 1'b1;
//     // Align transfer to burst length to avoid AXI protocol issues if starting address is not correctly aligned.
//     addr_offset_r <= ctrl_addr_offset & ~LP_ADDR_MASK;
//     byte_remainder_r <= ctrl_xfer_size_in_bytes[0+:LP_LOG_DW_BYTES]-1'b1;
//   end
// end

// // Determine how many full burst to issue and if there are any partial bursts.
// // Number of Burst Transactions
// assign num_transactions = total_len_r[LP_LOG_BURST_LEN+:LP_TRANSACTION_CNTR_WIDTH];
// // If the total length is less than burst length, the burst transation is partial
// assign has_partial_bursts = total_len_r[0+:LP_LOG_BURST_LEN] == '1 ? 1'b0 : 1'b1;

// always @(posedge aclk) begin
//   start <= ctrl_start_d1;
//   // Holds the no. of beats in the final burst transaction.
//   final_burst_len  <= total_len_r[0+:LP_LOG_BURST_LEN];
// end

// // Special case if there is only 1 AXI transaction.
// assign single_transaction = (num_transactions == '0) ? 1'b1 : 1'b0;

// /////////////////////////////////////////////////////////////////////////////
// // AXI Write Data Channel
// /////////////////////////////////////////////////////////////////////////////
// // Used to gate valid/ready signals with running so transfers don't occur before the
// // xfer size is known.
// always @(posedge aclk) begin
//   if (areset) begin
//     // Reset active data writing
//     w_running <= 1'b0;
//   end
//   else begin
//     // If start is asserted, then start writing data or final transaction deasserted, or latch previous state
//     w_running <= start            ? 1'b1 :
//                  w_final_transfer ? 1'b0 :
//                                     w_running ;
//   end
// end

// generate
// if (C_INCLUDE_DATA_FIFO == 1) begin : gen_fifo

//   // Complete handshake tracking
//   logic write_addr_handshake_done;
//   logic write_data_handshake_ready;
  
//   // Track address handshake completion
//   always @(posedge aclk) begin
//     if (areset)
//       write_addr_handshake_done <= 1'b0;
//     else if (m_axi_awvalid && m_axi_awready) // Address handshake complete
//       write_addr_handshake_done <= 1'b1;
//     else if (w_final_transfer)
//       write_addr_handshake_done <= 1'b0;
//   end

//   // Track if we're ready for data transfer
//   assign write_data_handshake_ready = write_addr_handshake_done && w_running;

//   // xpm_fifo_sync: Synchronous FIFO
//   xpm_fifo_sync # (
//     .FIFO_MEMORY_TYPE    ( "distributed"        ) ,
//     .ECC_MODE            ( "no_ecc"            ) ,
//     .FIFO_WRITE_DEPTH    ( LP_FIFO_DEPTH       ) ,
//     .WRITE_DATA_WIDTH    ( C_M_AXI_DATA_WIDTH  ) ,
//     .READ_MODE           ( "fwft"              ) ,
//     .READ_DATA_WIDTH     ( C_M_AXI_DATA_WIDTH  ) ,
//     .FIFO_READ_LATENCY   ( LP_FIFO_READ_LATENCY)
//   )
//   inst_xpm_fifo_sync (
//     .sleep         ( 1'b0                     ) ,
//     .rst           ( areset                   ) ,
//     .wr_clk        ( aclk                     ) ,
//     .wr_en         ( s_axis_tvalid            ) ,
//     .din           ( s_axis_tdata             ) ,
//     .full          ( s_axis_tready_n          ) ,
//     .rd_en         ( m_axi_wready && write_data_handshake_ready ) , // Only read when address handshake is done and slave is ready
//     .dout          ( m_axi_wdata              ) ,
//     .data_valid    ( m_axi_wvalid_i           ) ,
//     // Required ports but not used
//     .injectsbiterr ( 1'b0                     ) ,
//     .injectdbiterr ( 1'b0                     ) ,
//     .overflow      (                          ) ,
//     .prog_full     (                          ) ,
//     .wr_data_count (                          ) ,
//     .almost_full   (                          ) ,
//     .wr_ack        (                          ) ,
//     .wr_rst_busy   (                          ) ,
//     .empty         (                          ) ,
//     .prog_empty    (                          ) ,
//     .rd_data_count (                          ) ,
//     .almost_empty  (                          ) ,
//     .underflow     (                          ) ,
//     .rd_rst_busy   (                          ) ,
//     .sbiterr       (                          ) ,
//     .dbiterr       (                          )
//   );

//   assign s_axis_tready = ~s_axis_tready_n;
//   assign m_axi_wvalid = m_axi_wvalid_i & w_running;

// end
// else begin : gen_no_fifo
//   // Gate valid/ready signals with running so transfers don't occur before the
//   // xfer size is known.
//   // Only valid slave data is valid and when active data running
//   assign m_axi_wvalid  = s_axis_tvalid & w_running;
//   assign m_axi_wdata   = s_axis_tdata;
//   // Only high when write master is ready and when active data running
//   assign s_axis_tready = m_axi_wready & w_running;
// end
// endgenerate

// // Handshake condition (When m_axi_wvalid is high and m_axi_wready is high)
// assign wxfer = m_axi_wvalid & m_axi_wready;

// // Indicates final write transaction
// assign w_final_transfer = m_axi_wlast & w_final_transaction & wxfer;
// // Indicates which bytes of the transaction is valid
// assign m_axi_wstrb   = m_axi_wlast & w_final_transaction ? final_strb : {(C_M_AXI_DATA_WIDTH/8){1'b1}};

// always @(posedge aclk) begin
//   final_strb[0] <= 1'b1;
//   for (int i = 1; i < LP_DW_BYTES; i = i + 1) begin : loop
//     // Generates the strobe logic for the final data beat
//     final_strb[i] <= i > byte_remainder_r  ? 1'b0 : 1'b1;
//   end
// end

// always @(posedge aclk) begin
//   if (areset) begin
//     // After a reset, it indicates that the current beat is the first transaction in burst
//     wfirst <= 1'b1;
//   end
//   else begin
//     // if the handshake is done, assigns the m_axi_wlast signal to wfirst else latch the previous state
//     wfirst <= wxfer ? m_axi_wlast : wfirst;
//   end
// end

// // Load burst counter with partial burst if on final transaction or if there is only 1 transaction
// assign load_burst_cntr = (wxfer & m_axi_wlast & w_almost_final_transaction) || (start & single_transaction);
// // Tracks the number of burst transactions
// counter #(
//   .C_WIDTH ( LP_LOG_BURST_LEN         ) ,
//   .C_INIT  ( {LP_LOG_BURST_LEN{1'b1}} )
// )
// inst_burst_cntr (
//   .clk        ( aclk            ) ,
//   .clken      ( 1'b1            ) ,
//   .rst        ( areset          ) ,
//   .load       ( load_burst_cntr ) ,
//   .incr       ( 1'b0            ) ,
//   .decr       ( wxfer           ) ,
//   .load_value ( final_burst_len ) ,
//   .count      ( wxfers_to_go    ) ,
//   .is_zero    ( m_axi_wlast     )
// );
// // Counts down the number of transactions to send.
// counter #(
//   .C_WIDTH ( LP_TRANSACTION_CNTR_WIDTH         ) ,
//   .C_INIT  ( {LP_TRANSACTION_CNTR_WIDTH{1'b0}} )
// )
// inst_w_transaction_cntr (
//   .clk        ( aclk                 ) ,
//   .clken      ( 1'b1                 ) ,
//   .rst        ( areset               ) ,
//   .load       ( start                ) ,
//   .incr       ( 1'b0                 ) ,
//   .decr       ( wxfer & m_axi_wlast  ) ,
//   .load_value ( num_transactions     ) ,
//   .count      ( w_transactions_to_go ) ,
//   .is_zero    ( w_final_transaction  )
// );

// always @(*) begin
//   // Indicates the next burst transaction will be the last one
//   w_almost_final_transaction <= (w_transactions_to_go == 1) ? 1'b1 : 1'b0;
// end

// /////////////////////////////////////////////////////////////////////////////
// // AXI Write Address Channel
// /////////////////////////////////////////////////////////////////////////////
// // The address channel samples the data channel and send out transactions when
// // first beat of m_axi_wdata is asserted. This ensures that address requests are not
// // sent without data on the way.

// assign m_axi_awvalid = awvalid_r;
// // Handshake logic for the address channel
// assign awxfer = m_axi_awvalid & m_axi_awready;

// always @(posedge aclk) begin
//   if (areset) begin
//     awvalid_r <= 1'b0;
//   end
//   else begin
//     awvalid_r <= ~idle_aw & ~awvalid_r & ~stall_aw ? 1'b1 :
//                  m_axi_awready         ? 1'b0 :
//                                          awvalid_r;
//   end
// end

// assign m_axi_awaddr = addr;

// // Increment to next address after each transaction is issued.
// always @(posedge aclk) begin
//   addr <= start  ? addr_offset_r :
//           awxfer ? addr + LP_DW_BYTES*LP_AXI_BURST_LEN :
//                    addr;
// end

// assign m_axi_awlen   = aw_final_transaction || (start & single_transaction) ? final_burst_len : LP_AXI_BURST_LEN- 1;

// // Tracks outstanding write bursts(address sent, data pending). Debug signal
// counter #(
//   .C_WIDTH (LP_LOG_MAX_W_TO_AW),
//   .C_INIT ({LP_LOG_MAX_W_TO_AW{1'b0}})
// )
// inst_w_to_aw_cntr (
//   .clk        ( aclk                    ) ,
//   .clken      ( 1'b1                    ) ,
//   .rst        ( areset                  ) ,
//   .load       ( 1'b0                    ) ,
//   .incr       ( wfirst_pulse            ) ,
//   .decr       ( awxfer                  ) ,
//   .load_value ( '0                      ) ,
//   .count      ( dbg_w_to_aw_outstanding ) ,
//   .is_zero    ( idle_aw                 )
// );

// always @(posedge aclk) begin
//   // Delayed version of wfirst; used to sync address generation with data path
//   wfirst_d1 <= m_axi_wvalid & wfirst;
// end

// always @(posedge aclk) begin
//   // One-cycle pulse when a new burst starts, may trigger address calculation
//   wfirst_pulse <= m_axi_wvalid & wfirst & ~wfirst_d1;
// end

// // Counts down the number of transactions to send.
// counter #(
//   .C_WIDTH ( LP_TRANSACTION_CNTR_WIDTH         ) ,
//   .C_INIT  ( {LP_TRANSACTION_CNTR_WIDTH{1'b0}} )
// )
// inst_aw_transaction_cntr (
//   .clk        ( aclk                   ) ,
//   .clken      ( 1'b1                   ) ,
//   .rst        ( areset                 ) ,
//   .load       ( start                  ) ,
//   .incr       ( 1'b0                   ) ,
//   .decr       ( awxfer                 ) ,
//   .load_value ( num_transactions       ) ,
//   .count      ( aw_transactions_to_go  ) ,
//   .is_zero    ( aw_final_transaction   )
// );

// /////////////////////////////////////////////////////////////////////////////
// // AXI Write Response Channel
// /////////////////////////////////////////////////////////////////////////////
// assign m_axi_bready = 1'b1;
// assign bxfer = m_axi_bready & m_axi_bvalid;

// // Counts down the number of transactions to send.
// counter #(
//   .C_WIDTH ( LP_TRANSACTION_CNTR_WIDTH         ) ,
//   .C_INIT  ( {LP_TRANSACTION_CNTR_WIDTH{1'b0}} )
// )
// inst_b_transaction_cntr (
//   .clk        ( aclk                 ) ,
//   .clken      ( 1'b1                 ) ,
//   .rst        ( areset               ) ,
//   .load       ( start                ) ,
//   .incr       ( 1'b0                 ) ,
//   .decr       ( bxfer                ) ,
//   .load_value ( num_transactions     ) ,
//   .count      ( b_transactions_to_go ) ,
//   .is_zero    ( b_final_transaction  )
// );

// // Keeps track of the number of outstanding transactions. Stalls
// // when the value is reached so that the FIFO won't overflow.
// // If no FIFO present, then just limit at max outstanding transactions.
// counter #(
//   .C_WIDTH ( LP_OUTSTANDING_CNTR_WIDTH                       ) ,
//   .C_INIT  ( C_MAX_OUTSTANDING[0+:LP_OUTSTANDING_CNTR_WIDTH] )
// )
// inst_aw_to_b_transaction_cntr (
//   .clk        ( aclk                              ) ,
//   .clken      ( 1'b1                              ) ,
//   .rst        ( areset                            ) ,
//   .load       ( 1'b0                              ) ,
//   .incr       ( awxfer                            ) ,
//   .decr       ( bxfer                             ) ,
//   .load_value ( {LP_OUTSTANDING_CNTR_WIDTH{1'b0}} ) ,
//   .count      ( outstanding_vacancy_count         ) ,
//   .is_zero    ( stall_aw                          )
// );

// endmodule : axi_write_master

// `default_nettype wire
