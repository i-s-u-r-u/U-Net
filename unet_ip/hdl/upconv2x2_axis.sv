`timescale 1ns/1ps

module upconv2x2_axis(
    //System Signals
    clk_i,
    rst_i,
    //Control Signals
    start_i,
    done_o,
    // Kernel AXI-S control
    in_ker_req_o,
    in_ker_req_done_i,
    //Input AXI-S kernel data
    s_axis_kernel_tdata_i,
    s_axis_kernel_tvalid_i,
    s_axis_kernel_tready_o,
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
parameter NUM_ELEMENTS      = 8;
parameter DATA_WIDTH        = 16;
parameter KERNEL_WIDTH      = 2;
parameter STRIDE            = 2; 

parameter NUM_IN_ROWS       = 128;
parameter NUM_IN_COLS       = 128;

//---------------------------------------------------------------------------------------------------------------------
// localparam definitions
//---------------------------------------------------------------------------------------------------------------------

localparam IN_WIDTH         = NUM_ELEMENTS * DATA_WIDTH;
localparam CONV_ELEMENTS    = NUM_ELEMENTS * KERNEL_WIDTH;
localparam OUT_WIDTH        = CONV_ELEMENTS * DATA_WIDTH;
localparam KERNEL_VEC_WIDTH = KERNEL_WIDTH * KERNEL_WIDTH * DATA_WIDTH;

parameter NUM_OUT_ROWS       = NUM_IN_ROWS * KERNEL_WIDTH;
parameter NUM_OUT_COLS       = NUM_IN_COLS * KERNEL_WIDTH;
parameter CONV_SEGS          = $ceil(real'(NUM_OUT_COLS)/real'(CONV_ELEMENTS));

localparam BYTES_PER_ELEM    = DATA_WIDTH/8;
localparam KERNEL_SIZE       = KERNEL_WIDTH * KERNEL_WIDTH * BYTES_PER_ELEM;
localparam IN_IMAGE_SIZE     = NUM_IN_ROWS * NUM_IN_COLS * BYTES_PER_ELEM;
localparam OUT_FM_SIZE       = NUM_OUT_ROWS * NUM_OUT_COLS * BYTES_PER_ELEM;

//---------------------------------------------------------------------------------------------------------------------
// type definitions
//---------------------------------------------------------------------------------------------------------------------
typedef enum logic [1:0] {
    IDLE,
    LOAD_KERNEL,
    PROCESSING,
    DONE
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
// Kernel AXI-S control
output  logic                           in_ker_req_o;
input   logic                           in_ker_req_done_i;
//Input AXI-S kernel data
input logic [IN_WIDTH-1 : 0]            s_axis_kernel_tdata_i;
input logic                             s_axis_kernel_tvalid_i;
output logic                            s_axis_kernel_tready_o;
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
logic [KERNEL_VEC_WIDTH-1 : 0]          ker_vec_i;
logic                                   ker_vec_valid_i;
logic                                   ker_vec_rready_o;
logic [OUT_WIDTH-1:0]                   out_vec;
logic                                   out_vec_valid;
logic                                   out_vec_wready;

//---------------------------------------------------------------------------------------------------------------------
// Implementation
//---------------------------------------------------------------------------------------------------------------------
assign s_axis_kernel_tready_o = ker_vec_rready_o;
assign out_vec_wready         = m_axis_tready_i;

// Input ready when upconv module is ready to accept AND output is ready
assign s_axis_tready_o        = in_vec_rready && m_axis_tready_i;

always_ff @(posedge clk_i) begin
    if (rst_i) begin
        done_o              <= 0;
        in_ker_req_o        <= 0;
        in_mem_req_o        <= 0;
        out_mem_req_o       <= 0;
        m_axis_tdata_o      <= 0;
        m_axis_tvalid_o     <= 0;
        in_vec_valid        <= 0;
        
        state               <= IDLE;
    end
    else begin
        case (state)
            IDLE: begin
                done_o              <= 0;
                in_ker_req_o        <= 0;
                in_mem_req_o        <= 0;
                out_mem_req_o       <= 0;
                in_vec_valid        <= 0;
                
                if (start_i) begin
                    //request kernel data
                    in_ker_req_o    <= 1;  
                    state           <= LOAD_KERNEL;
                end
            end
            
            LOAD_KERNEL : begin
                in_ker_req_o        <= 0;

                if (s_axis_kernel_tvalid_i && ker_vec_rready_o) begin
                    //forward kernel data to upconv module
                    ker_vec_i       <= s_axis_kernel_tdata_i[KERNEL_VEC_WIDTH-1:0];
                    ker_vec_valid_i <= 1;
                    
                    //request input image data
                    in_mem_req_o    <= 1;  
                    //request output feature map memory
                    out_mem_req_o   <= 1;

                    state           <= PROCESSING;
                end
            end
            
            PROCESSING : begin
                ker_vec_valid_i     <= 0;
                in_mem_req_o        <= 0;
                out_mem_req_o       <= 0;
                
                // Forward input image data to upconv module
                // Only when upconv is ready to accept (in STAGE_ROW1)
                if (s_axis_tvalid_i && in_vec_rready) begin
                    in_vec          <= s_axis_tdata_i;
                    in_vec_valid    <= 1;
                end 
                else if (in_vec_rready) begin
                    in_vec_valid    <= 0;
                end
                
                // Forward output from upconv module to AXI-Stream
                if (out_vec_valid && m_axis_tready_i) begin
                    m_axis_tdata_o  <= out_vec;
                    m_axis_tvalid_o <= 1;
                end
                else if (m_axis_tready_i) begin
                    m_axis_tvalid_o <= 0;
                end
                
                // Check for completion
                if (out_mem_req_done_i) begin
                    done_o          <= 1;
                    state           <= DONE;
                end
            end
            
            DONE: begin
                in_vec_valid        <= 0;
                m_axis_tvalid_o     <= 0;
                
                if (!start_i) begin
                    done_o          <= 0;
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
upconv2x2  #(
    .NUM_ELEMENTS     (NUM_ELEMENTS),
    .DATA_WIDTH       (DATA_WIDTH),
    .KERNEL_WIDTH     (KERNEL_WIDTH),
    .STRIDE           (STRIDE),
    .CONV_SEGS        (CONV_SEGS)
)
inst_upconv2x2
(
    .clk_i              (clk_i),
    .rst_i              (rst_i),
    .in_vec_i           (in_vec),
    .in_vec_valid_i     (in_vec_valid),
    .in_vec_rready_o    (in_vec_rready),
    .ker_vec_i          (ker_vec_i),
    .ker_vec_valid_i    (ker_vec_valid_i),
    .ker_vec_rready_o   (ker_vec_rready_o),
    .out_vec_o          (out_vec),
    .out_vec_valid_o    (out_vec_valid),
    .out_vec_wready_i   (out_vec_wready)
);

endmodule