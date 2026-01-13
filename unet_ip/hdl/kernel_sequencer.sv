`timescale 1ns/1ps

module kernel_sequencer #(
    parameter MAX_KERNELS = 64
)(
    input  logic         clk,
    input  logic         rst_n,
    
    // Control interface from control_s_axi
    input  logic         master_start,       // Start processing all kernels
    input  logic [31:0]  num_kernels,        // Total number of kernels to process
    
    // Status outputs to control_s_axi
    output logic [31:0]  current_kernel_idx, // Current kernel index being processed
    output logic         all_done,           // All kernels have been processed
    output logic         sequencer_idle,     // Sequencer is idle
    
    // Interface to convolution core
    output logic         conv_start,         // Start signal for single convolution
    input  logic         conv_done,          // Done signal from convolution core
    input  logic         conv_idle,          // Idle signal from convolution core
    
    // Interface to double buffer
    output logic         kernel_switch,      // Signal to switch to next kernel
    input  logic         ready_for_next      // Double buffer ready for next kernel
);

    // State machine states
    typedef enum logic [2:0] {
        S_IDLE          = 3'b000,
        S_START_CONV    = 3'b001,
        S_WAIT_CONV     = 3'b010,
        S_NEXT_KERNEL   = 3'b011,
        S_ALL_DONE      = 3'b100
    } state_t;
    
    state_t state, next_state;
    
    // Internal registers
    logic [31:0] kernel_count;        // Number of kernels to process (latched)
    logic        master_start_r;      // Registered start for edge detection
    logic        master_start_pulse;
    
    // Edge detection for master start
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            master_start_r <= 1'b0;
        else
            master_start_r <= master_start;
    end
    
    assign master_start_pulse = master_start & ~master_start_r;
    
    // Idle when in IDLE state
    assign sequencer_idle = (state == S_IDLE);
    
    // State register
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            state <= S_IDLE;
        else
            state <= next_state;
    end
    
    // Next state logic
    always_comb begin
        next_state = state;
        case (state)
            S_IDLE: begin
                if (master_start_pulse)
                    next_state = S_START_CONV;
            end
            
            S_START_CONV: begin
                // Assert conv_start for one cycle
                next_state = S_WAIT_CONV;
            end
            
            S_WAIT_CONV: begin
                if (conv_done)
                    next_state = S_NEXT_KERNEL;
            end
            
            S_NEXT_KERNEL: begin
                if (current_kernel_idx >= kernel_count - 1)
                    next_state = S_ALL_DONE;
                else if (ready_for_next)
                    next_state = S_START_CONV;
            end
            
            S_ALL_DONE: begin
                // Stay here until master_start is deasserted
                if (!master_start)
                    next_state = S_IDLE;
            end
            
            default: next_state = S_IDLE;
        endcase
    end
    
    // Output and register logic
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            current_kernel_idx <= 32'b0;
            kernel_count <= 32'd64;
            all_done <= 1'b0;
            conv_start <= 1'b0;
            kernel_switch <= 1'b0;
        end else begin
            case (state)
                S_IDLE: begin
                    current_kernel_idx <= 32'b0;
                    all_done <= 1'b0;
                    conv_start <= 1'b0;
                    kernel_switch <= 1'b0;
                    if (master_start_pulse) begin
                        // Latch the number of kernels at start
                        kernel_count <= (num_kernels == 0) ? 32'd64 : num_kernels;
                    end
                end
                
                S_START_CONV: begin
                    conv_start <= 1'b1;  // Pulse start
                    kernel_switch <= 1'b0;
                end
                
                S_WAIT_CONV: begin
                    conv_start <= 1'b0;  // Deassert start
                    kernel_switch <= 1'b0;
                end
                
                S_NEXT_KERNEL: begin
                    conv_start <= 1'b0;
                    kernel_switch <= 1'b1;  // Signal buffer to switch
                    
                    if (current_kernel_idx < kernel_count - 1) begin
                        current_kernel_idx <= current_kernel_idx + 1;
                    end
                end
                
                S_ALL_DONE: begin
                    all_done <= 1'b1;
                    kernel_switch <= 1'b0;
                end
                
                default: begin
                    conv_start <= 1'b0;
                    kernel_switch <= 1'b0;
                end
            endcase
        end
    end

endmodule