`timescale 1ns/1ps

module data_repack_up #(
    parameter int DATA_WIDTH        = 16,
    // Configuration for "Large to Small":
    parameter int INPUT_ELEMENTS    = 32, // Large input packet size
    parameter int OUTPUT_ELEMENTS   = 16, // Small output packet size
    parameter int NUM_INPUT_SEGMENTS = 5, // Accumulate 5 inputs before flushing
    
    // How many packets to discard from the end of the stream (time-based)
    parameter int DROP_OUTPUT_PACKETS = 5 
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
// Definitions & Constants
//---------------------------------------------------------------------------------------------------------------------
// Total amount of data to be buffered
localparam int TOTAL_ELEMENTS = INPUT_ELEMENTS * NUM_INPUT_SEGMENTS;

// Calculate how many smaller segments fit inside one large input packet
// e.g., 32 / 16 = 2 segments per input
localparam int SEGMENTS_PER_INPUT = INPUT_ELEMENTS / OUTPUT_ELEMENTS;

// 1. Calculate the total raw packets physically available in the buffer
localparam int TOTAL_POSSIBLE_SEGMENTS = (TOTAL_ELEMENTS + OUTPUT_ELEMENTS - 1) / OUTPUT_ELEMENTS;

// 2. Calculate the actual number of packets to transmit (Total - Dropped)
localparam int VALID_OUTPUT_SEGMENTS = (TOTAL_POSSIBLE_SEGMENTS > DROP_OUTPUT_PACKETS) ? 
                                       (TOTAL_POSSIBLE_SEGMENTS - DROP_OUTPUT_PACKETS) : 0;

// Buffer width needs to accommodate all data
localparam int BUFFER_WIDTH_BITS = TOTAL_ELEMENTS * DATA_WIDTH;
localparam int INPUT_WIDTH_BITS  = INPUT_ELEMENTS * DATA_WIDTH;
localparam int OUTPUT_WIDTH_BITS = OUTPUT_ELEMENTS * DATA_WIDTH;

typedef enum logic [1:0] {
    IDLE,
    COLLECTING,
    OUTPUTTING
} state_t;

//---------------------------------------------------------------------------------------------------------------------
// Internal Signals
//---------------------------------------------------------------------------------------------------------------------
state_t                             state;
logic [BUFFER_WIDTH_BITS-1:0]       data_buffer;
logic [BUFFER_WIDTH_BITS-1:0]       data_buffer_next;
int                                 input_segment_count;
int                                 output_segment_count;

//---------------------------------------------------------------------------------------------------------------------
// Combinational Logic
//---------------------------------------------------------------------------------------------------------------------

// 1. Buffer Update Logic (Linear Fill)
always_comb begin
    data_buffer_next = data_buffer;
    
    if (state == COLLECTING && s_axis_tvalid_i && s_axis_tready_o) begin
        // Store input at the current write pointer
        data_buffer_next[ (input_segment_count * INPUT_WIDTH_BITS) +: INPUT_WIDTH_BITS ] = s_axis_tdata_i;
    end
end

// 2. Output Data Extraction Logic (Swizzled Read)
always_comb begin
    m_axis_tdata_o = '0;
    
    if (state == OUTPUTTING) begin
        // Variables for calculation
        int current_input_idx;
        int current_sub_seg;    // <--- Fixed Variable Name
        int inverted_sub_seg;
        int bit_offset;

        // A. Identify which large Input Packet we are currently sending
        current_input_idx = output_segment_count / SEGMENTS_PER_INPUT;

        // B. Identify which chunk of that input we are on (0, 1...)
        current_sub_seg = output_segment_count % SEGMENTS_PER_INPUT; // <--- Fixed Usage

        // C. Invert the order of sub-segments to send MSB first
        inverted_sub_seg = (SEGMENTS_PER_INPUT - 1) - current_sub_seg;

        // D. Calculate the actual bit offset in the large buffer
        bit_offset = (current_input_idx * INPUT_WIDTH_BITS) + (inverted_sub_seg * OUTPUT_WIDTH_BITS);

        // E. Shift and extract (Implicit truncation handles the rest)
        m_axis_tdata_o = data_buffer >> bit_offset;
    end
end

//---------------------------------------------------------------------------------------------------------------------
// Sequential Logic (FSM)
//---------------------------------------------------------------------------------------------------------------------
always_ff @(posedge clk_i) begin
    if (rst_i) begin
        state                <= IDLE;
        data_buffer          <= '0;
        input_segment_count  <= 0;
        output_segment_count <= 0;
        m_axis_tvalid_o      <= 1'b0;
        s_axis_tready_o      <= 1'b0;
    end
    else begin
        case (state)
            IDLE: begin
                input_segment_count  <= 0;
                output_segment_count <= 0;
                data_buffer          <= '0;
                m_axis_tvalid_o      <= 1'b0;
                s_axis_tready_o      <= 1'b1;
                state                <= COLLECTING;
            end
            
            COLLECTING: begin
                s_axis_tready_o <= 1'b1;
                m_axis_tvalid_o <= 1'b0;
                
                if (s_axis_tvalid_i && s_axis_tready_o) begin
                    data_buffer <= data_buffer_next;
                    
                    if (input_segment_count == NUM_INPUT_SEGMENTS - 1) begin
                        // Buffer is full.
                        s_axis_tready_o      <= 1'b0;
                        input_segment_count  <= 0;
                        output_segment_count <= 0;

                        if (VALID_OUTPUT_SEGMENTS > 0) begin
                            state           <= OUTPUTTING;
                            m_axis_tvalid_o <= 1'b1;
                        end else begin
                            state           <= IDLE;
                            m_axis_tvalid_o <= 1'b0;
                        end
                    end
                    else begin
                        input_segment_count <= input_segment_count + 1;
                    end
                end
            end
            
            OUTPUTTING: begin
                s_axis_tready_o <= 1'b0;
                
                if (m_axis_tvalid_o && m_axis_tready_i) begin
                    if (output_segment_count == VALID_OUTPUT_SEGMENTS - 1) begin
                        m_axis_tvalid_o      <= 1'b0;
                        state                <= IDLE;
                        output_segment_count <= 0;
                    end
                    else begin
                        output_segment_count <= output_segment_count + 1;
                        m_axis_tvalid_o      <= 1'b1;
                    end
                end
            end
        endcase
    end
end

endmodule