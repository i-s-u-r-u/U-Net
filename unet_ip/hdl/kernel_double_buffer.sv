`timescale 1ns/1ps
`default_nettype none

module kernel_double_buffer #(
    parameter int DATA_WIDTH = 512,
    parameter int KERNEL_SIZE_BYTES = 18
)(
    input  wire                      clk,
    input  wire                      rst_n,
    
    // Input stream from AXI read master
    input  wire                      s_axis_tvalid,
    output logic                     s_axis_tready,
    input  wire  [DATA_WIDTH-1:0]    s_axis_tdata,
    input  wire                      s_axis_tlast,
    
    // Output stream to convolution
    output logic                     m_axis_tvalid,
    input  wire                      m_axis_tready,
    output logic [DATA_WIDTH-1:0]    m_axis_tdata,
    output logic                     m_axis_tlast,
    
    // Control interface
    input  wire                      kernel_switch,
    output logic                     ready_for_next_kernel
);

    // =========================================================================
    // Simplified Buffer Structure
    // =========================================================================
    
    // Buffer memory
    logic [DATA_WIDTH-1:0] buffer0_mem, buffer1_mem;
    
    // Buffer status: 1 = has valid data, 0 = consumed/empty
    logic buffer0_valid, buffer1_valid;
    
    // Active buffer for output (0 = buffer0, 1 = buffer1)
    logic active_buffer;
    
    // Write pointer for input (0 = buffer0, 1 = buffer1)
    logic write_buffer;
    
    // Synchronize kernel_switch
    logic kernel_switch_d, kernel_switch_edge;
    
    // =========================================================================
    // Input Path: Write to Buffers
    // =========================================================================
    
    // Accept data when target buffer is empty
    assign s_axis_tready = write_buffer ? !buffer1_valid : !buffer0_valid;
    
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            buffer0_mem    <= '0;
            buffer1_mem    <= '0;
            buffer0_valid  <= 1'b0;
            buffer1_valid  <= 1'b0;
            write_buffer   <= 1'b0;
        end else begin
            // Write incoming data to target buffer
            if (s_axis_tvalid && s_axis_tready) begin
                if (write_buffer == 1'b0) begin
                    buffer0_mem   <= s_axis_tdata;
                    buffer0_valid <= 1'b1;
                    write_buffer  <= 1'b1;  // Switch to other buffer
                end else begin
                    buffer1_mem   <= s_axis_tdata;
                    buffer1_valid <= 1'b1;
                    write_buffer  <= 1'b0;  // Switch to other buffer
                end
            end
            
            // Clear valid flag when buffer is switched away from
            if (kernel_switch_edge) begin
                if (active_buffer == 1'b0)
                    buffer0_valid <= 1'b0;
                else
                    buffer1_valid <= 1'b0;
            end
        end
    end
    
    // =========================================================================
    // Output Path: Read from Active Buffer
    // =========================================================================
    
    // Kernel switch edge detection
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            kernel_switch_d <= 1'b0;
        end else begin
            kernel_switch_d <= kernel_switch;
        end
    end
    
    assign kernel_switch_edge = kernel_switch && !kernel_switch_d;
    
    // Switch active buffer on kernel_switch edge
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            active_buffer <= 1'b0;
        end else if (kernel_switch_edge) begin
            active_buffer <= ~active_buffer;
        end
    end
    
    // Output the active buffer's data
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            m_axis_tvalid <= 1'b0;
            m_axis_tdata  <= '0;
            m_axis_tlast  <= 1'b0;
        end else begin
            // Deassert valid after handshake
            if (m_axis_tvalid && m_axis_tready) begin
                m_axis_tvalid <= 1'b0;
            end
            
            // Present new data when buffer switches or on initial valid
            if (kernel_switch_edge || (!m_axis_tvalid && ((active_buffer == 1'b0 && buffer0_valid) || 
                                                          (active_buffer == 1'b1 && buffer1_valid)))) begin
                if (active_buffer == 1'b0 && buffer0_valid) begin
                    m_axis_tdata  <= buffer0_mem;
                    m_axis_tvalid <= 1'b1;
                    m_axis_tlast  <= 1'b1;
                end else if (active_buffer == 1'b1 && buffer1_valid) begin
                    m_axis_tdata  <= buffer1_mem;
                    m_axis_tvalid <= 1'b1;
                    m_axis_tlast  <= 1'b1;
                end
            end
        end
    end
    
    // =========================================================================
    // Status Output
    // =========================================================================
    
    // Ready when the inactive buffer has valid data waiting
    assign ready_for_next_kernel = active_buffer ? buffer0_valid : buffer1_valid;

endmodule

`default_nettype wire