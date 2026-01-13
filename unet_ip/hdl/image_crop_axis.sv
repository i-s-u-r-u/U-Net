`timescale 1ns/1ps

module image_crop_axis #(
    parameter DATA_WIDTH    = 16,
    parameter SEGMENT_SIZE  = 4,
    parameter IMG_WIDTH     = 256,
    parameter IMG_HEIGHT    = 256
)(
    // System Signals
    input  logic                            clk_i,
    input  logic                            rst_i,
    
    // Control Signals
    input  logic                            start_i,
    output logic                            done_o,
    
    // Configuration Inputs
    input  logic [$clog2(IMG_WIDTH)-1:0]    cfg_crop_x_i,
    input  logic [$clog2(IMG_HEIGHT)-1:0]   cfg_crop_y_i,
    input  logic [$clog2(IMG_WIDTH):0]      cfg_crop_w_i,
    input  logic [$clog2(IMG_HEIGHT):0]     cfg_crop_h_i,

    // Input AXI-S Control (Memory Request)
    output logic                            in_mem_req_o,
    input  logic                            in_mem_req_done_i,
    
    // Input AXI-S Data
    input  logic [DATA_WIDTH*SEGMENT_SIZE-1:0] s_axis_tdata_i,
    input  logic                               s_axis_tvalid_i,
    output logic                               s_axis_tready_o,

    // Output AXI-S Control (Memory Request)
    output logic                            out_mem_req_o,
    input  logic                            out_mem_req_done_i,
    
    // Output AXI-S Data
    output logic [DATA_WIDTH*SEGMENT_SIZE-1:0] m_axis_tdata_o,
    output logic                               m_axis_tvalid_o,
    input  logic                               m_axis_tready_i
);

    //-----------------------------------------------------------------------------------------------------------------
    // Local Parameters
    //-----------------------------------------------------------------------------------------------------------------
    localparam STREAM_WIDTH = DATA_WIDTH * SEGMENT_SIZE;

    //-----------------------------------------------------------------------------------------------------------------
    // Type Definitions
    //-----------------------------------------------------------------------------------------------------------------
    typedef enum logic [1:0] {
        IDLE,
        STREAM_DATA
    } state_t;

    //-----------------------------------------------------------------------------------------------------------------
    // Internal Signals
    //-----------------------------------------------------------------------------------------------------------------
    state_t state;

    // Configuration Registers (Latched on start)
    logic [$clog2(IMG_WIDTH)-1:0]           reg_crop_x;
    logic [$clog2(IMG_HEIGHT)-1:0]          reg_crop_y;
    logic [$clog2(IMG_WIDTH):0]             reg_crop_w;
    logic [$clog2(IMG_HEIGHT):0]            reg_crop_h;

    //-----------------------------------------------------------------------------------------------------------------
    // Implementation
    //-----------------------------------------------------------------------------------------------------------------
    
    always_ff @(posedge clk_i) begin
        if (rst_i) begin
            done_o          <= 1'b0;
            in_mem_req_o    <= 1'b0;
            out_mem_req_o   <= 1'b0;
            
            // Latch reset defaults
            reg_crop_x      <= '0;
            reg_crop_y      <= '0;
            reg_crop_w      <= IMG_WIDTH;
            reg_crop_h      <= IMG_HEIGHT;
            
            state           <= IDLE;
        end
        else begin
            unique case (state)
                IDLE: begin
                    done_o <= 0;
                    if (start_i) begin
                        // Latch Configuration
                        reg_crop_x <= cfg_crop_x_i;
                        reg_crop_y <= cfg_crop_y_i;
                        reg_crop_w <= cfg_crop_w_i;
                        reg_crop_h <= cfg_crop_h_i;

                        // Request Input Image Data
                        in_mem_req_o  <= 1;
                        // Request Output Buffer
                        out_mem_req_o <= 1;
                        
                        state <= STREAM_DATA;
                    end
                end

                STREAM_DATA: begin
                    // Clear request pulses
                    in_mem_req_o  <= 0;
                    out_mem_req_o <= 0;

                    // Completion Check
                    // FIX 1: Wait for OUT_mem_req_done (Output DMA finished writing)
                    // If we wait for input done, we kill the pipeline while data is still inside.
                    if (out_mem_req_done_i) begin
                        done_o <= 1;
                        state  <= IDLE;
                    end
                end
                
                default: begin
                    state <= IDLE;
                end
            endcase
        end
    end

    //-----------------------------------------------------------------------------------------------------------------
    // DUT Instantiation
    //-----------------------------------------------------------------------------------------------------------------
    logic dut_rst_n;
    assign dut_rst_n = ~rst_i;

    // FIX 2: Direct Connection
    // Removed the buggy 'always_ff' pipeline registers. 
    // The AXI signals pass directly to the DUT, preserving the handshake integrity.
    
    image_crop_dynamic #(
        .DATA_WIDTH   (DATA_WIDTH),
        .SEGMENT_SIZE (SEGMENT_SIZE),
        .IMG_WIDTH    (IMG_WIDTH),
        .IMG_HEIGHT   (IMG_HEIGHT)
    ) inst_image_crop (
        .clk      (clk_i),
        .rst_n    (dut_rst_n),

        // Configuration (Latched in Wrapper)
        .i_crop_x (reg_crop_x),
        .i_crop_y (reg_crop_y),
        .i_crop_w (reg_crop_w),
        .i_crop_h (reg_crop_h),

        // Input Stream (Wired directly to external ports)
        .s_tdata  (s_axis_tdata_i),
        .s_tvalid (s_axis_tvalid_i),
        .s_tready (s_axis_tready_o),

        // Output Stream (Wired directly to external ports)
        .m_tdata  (m_axis_tdata_o),
        .m_tvalid (m_axis_tvalid_o),
        .m_tready (m_axis_tready_i)
    );

endmodule