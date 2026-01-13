`timescale 1ns/1ps

module data_repack #(
    parameter int DATA_WIDTH        = 16,
    parameter int INPUT_ELEMENTS    = 30,
    parameter int OUTPUT_ELEMENTS   = 32,
    parameter int NUM_INPUT_SEGMENTS = 5
)(
    // System Signals
    input  logic                                    clk_i,
    input  logic                                    rst_i,
    
    // AXI-Stream Slave Interface (Input)
    input  logic [INPUT_ELEMENTS*DATA_WIDTH-1:0]    s_axis_tdata_i,
    input  logic                                    s_axis_tvalid_i,
    output logic                                    s_axis_tready_o,
    
    // AXI-Stream Master Interface (Output)
    output logic [OUTPUT_ELEMENTS*DATA_WIDTH-1:0]   m_axis_tdata_o,
    output logic                                    m_axis_tvalid_o,
    input  logic                                    m_axis_tready_i
);

//---------------------------------------------------------------------------------------------------------------------
// localparam definitions
//---------------------------------------------------------------------------------------------------------------------
localparam int TOTAL_ELEMENTS = INPUT_ELEMENTS * NUM_INPUT_SEGMENTS;
localparam int NUM_OUTPUT_SEGMENTS = (TOTAL_ELEMENTS + OUTPUT_ELEMENTS - 1) / OUTPUT_ELEMENTS;
localparam int BUFFER_WIDTH = TOTAL_ELEMENTS * DATA_WIDTH;

//---------------------------------------------------------------------------------------------------------------------
// type definitions
//---------------------------------------------------------------------------------------------------------------------
typedef enum logic [1:0] {
    IDLE,
    COLLECTING,
    OUTPUTTING
} state_t;

//---------------------------------------------------------------------------------------------------------------------
// Internal signals
//---------------------------------------------------------------------------------------------------------------------
state_t                             state;
logic [BUFFER_WIDTH-1:0]            data_buffer;
logic [BUFFER_WIDTH-1:0]            data_buffer_next;
logic [DATA_WIDTH-1:0]              input_elements [INPUT_ELEMENTS];
logic [DATA_WIDTH-1:0]              output_elements [OUTPUT_ELEMENTS];
int                                 input_segment_count;
int                                 output_segment_count;

//---------------------------------------------------------------------------------------------------------------------
// Implementation
//---------------------------------------------------------------------------------------------------------------------

// Unpack input vector
always_comb begin
    for (int i = 0; i < INPUT_ELEMENTS; i++) begin
        input_elements[i] = s_axis_tdata_i[(i+1)*DATA_WIDTH-1 -: DATA_WIDTH];
    end
end

// Pack output vector
always_comb begin
    for (int i = 0; i < OUTPUT_ELEMENTS; i++) begin
        m_axis_tdata_o[(i+1)*DATA_WIDTH-1 -: DATA_WIDTH] = output_elements[i];
    end
end

// BUG FIX 1: Moved buffer update logic to combinational block
// This prevents the one-cycle delay in storing data
always_comb begin
    automatic int buffer_bit_idx;
    data_buffer_next = data_buffer;
    if (state == COLLECTING && s_axis_tvalid_i && s_axis_tready_o) begin
        // Store incoming segment in buffer (right-packed, MSB-first)
        for (int i = 0; i < INPUT_ELEMENTS; i++) begin
            // Calculate position from MSB side
            buffer_bit_idx = ((NUM_OUTPUT_SEGMENTS - 1 - input_segment_count) * INPUT_ELEMENTS + i) * DATA_WIDTH;
            data_buffer_next[buffer_bit_idx +: DATA_WIDTH] = input_elements[i];
        end
    end
end

// BUG FIX 2: Separated output element preparation into combinational logic
// This prevents one-cycle delay in presenting output data
always_comb begin
    automatic int output_bit_idx;
    automatic int remaining_elements;
    
    // Default values
    for (int i = 0; i < OUTPUT_ELEMENTS; i++) begin
        output_elements[i] = '0;
    end
    
    if (state == OUTPUTTING) begin

        // Calculate remaining elements from MSB side
        remaining_elements = TOTAL_ELEMENTS - (output_segment_count * OUTPUT_ELEMENTS);

        if (remaining_elements >= OUTPUT_ELEMENTS) begin
            // Full output segment available - read from MSB side
            for (int i = 0; i < OUTPUT_ELEMENTS; i++) begin
                // Start from MSB and work towards LSB
                output_bit_idx = (TOTAL_ELEMENTS - 1 - (output_segment_count * OUTPUT_ELEMENTS + i)) * DATA_WIDTH;
                output_elements[OUTPUT_ELEMENTS -1 - i] = data_buffer[output_bit_idx +: DATA_WIDTH];
            end
        end
        else begin
            // Partial segment - valid elements from MSB + zero padding
            for (int i = 0; i < OUTPUT_ELEMENTS; i++) begin
                if (i < remaining_elements) begin
                    // Read valid elements from MSB side
                    output_bit_idx = (TOTAL_ELEMENTS - 1 - (output_segment_count * OUTPUT_ELEMENTS + i)) * DATA_WIDTH;
                    output_elements[i] = data_buffer[output_bit_idx +: DATA_WIDTH];
                end
                else begin
                    // Zero padding for remaining elements
                    output_elements[i] = '0;
                end
            end
        end
    end
end

// Main state machine
always_ff @(posedge clk_i) begin
    if (rst_i) begin
        state                   <= IDLE;
        data_buffer             <= '0;
        input_segment_count     <= 0;
        output_segment_count    <= 0;
        m_axis_tvalid_o         <= 1'b0;
        s_axis_tready_o         <= 1'b0;
    end
    else begin
        case (state)
            IDLE: begin
                input_segment_count     <= 0;
                output_segment_count    <= 0;
                data_buffer             <= '0;
                m_axis_tvalid_o         <= 1'b0;
                s_axis_tready_o         <= 1'b1;
                state                   <= COLLECTING;
            end
            
            COLLECTING: begin
                // BUG FIX 3: Keep ready high during collection
                s_axis_tready_o <= 1'b1;
                
                if (s_axis_tvalid_i && s_axis_tready_o) begin
                    // Update buffer from combinational logic
                    data_buffer <= data_buffer_next;
                    
                    if (input_segment_count == NUM_INPUT_SEGMENTS - 1) begin
                        // Collected all input segments, switch to output state
                        s_axis_tready_o         <= 1'b0;
                        state                   <= OUTPUTTING;
                        output_segment_count    <= 0;
                        input_segment_count     <= 0;
                        // BUG FIX 4: Assert valid immediately when entering OUTPUTTING state
                        m_axis_tvalid_o         <= 1'b1;
                    end
                    else begin
                        input_segment_count <= input_segment_count + 1;
                    end
                end
            end
            
            OUTPUTTING: begin
                // BUG FIX 5: Only update valid when transitioning or when handshake completes
                // Valid remains high until handshake completes
                if (m_axis_tvalid_o && m_axis_tready_i) begin
                    // Handshake completed, move to next segment
                    if (output_segment_count == NUM_OUTPUT_SEGMENTS - 1) begin
                        // Finished outputting all segments
                        m_axis_tvalid_o         <= 1'b0;
                        state                   <= IDLE;
                        output_segment_count    <= 0;
                    end
                    else begin
                        output_segment_count    <= output_segment_count + 1;
                        // Keep valid high for next segment
                        m_axis_tvalid_o         <= 1'b1;
                    end
                end
            end
            
            default: begin
                state <= IDLE;
            end
        endcase
    end
end

endmodule