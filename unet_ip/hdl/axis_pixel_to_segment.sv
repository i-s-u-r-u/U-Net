`timescale 1ns / 1ps

module axis_pixel_to_segment #(
    parameter PIXEL_WIDTH  = 16,
    parameter SEGMENT_SIZE = 16,
    parameter BUFFER_DEPTH = 5   // Fixed Output Block Size (Total Segments to send)
)(
    input  logic                                clk,
    input  logic                                rst_n,

    // Input: Pixel Stream
    input  logic [PIXEL_WIDTH-1:0]              s_tdata,
    input  logic                                s_tvalid,
    output logic                                s_tready,
    input  logic                                s_tlast,

    // Output: Segment Stream
    output logic [PIXEL_WIDTH*SEGMENT_SIZE-1:0] m_tdata,
    output logic                                m_tvalid,
    input  logic                                m_tready,
    output logic                                m_tlast
);

    // --------------------------------------------------------
    // Internal Signals & Storage
    // --------------------------------------------------------

    // Accumulation Buffer
    logic [PIXEL_WIDTH*SEGMENT_SIZE-1:0] pack_buffer;
    logic [$clog2(SEGMENT_SIZE)-1:0]     pack_cnt;

    // Segment Memory
    logic [PIXEL_WIDTH*SEGMENT_SIZE-1:0] mem_data [0:BUFFER_DEPTH-1];

    // Pointers
    logic [$clog2(BUFFER_DEPTH)-1:0]     wr_ptr;
    logic [$clog2(BUFFER_DEPTH)-1:0]     rd_ptr;

    // State Flags
    logic                                draining;
    logic                                full_error;

    // Counts how many segments actually have input data
    // Width must hold value 'BUFFER_DEPTH' (e.g., if depth=4, we need 3 bits to store value 4)
    logic [$clog2(BUFFER_DEPTH):0]       valid_seg_count;

    // Helper for packing logic
    logic [PIXEL_WIDTH*SEGMENT_SIZE-1:0] next_pack_buffer;

    // --------------------------------------------------------
    // Output Logic
    // --------------------------------------------------------

    // 1. Valid: Active whenever we are in the draining state
    assign m_tvalid = draining;

    // 2. Data Mux:
    //    If we are reading a segment that we actually wrote to, output Memory Data.
    //    If we are past the valid data (padding phase), output Zeros.
    assign m_tdata  = (rd_ptr < valid_seg_count) ? mem_data[rd_ptr] : {(PIXEL_WIDTH*SEGMENT_SIZE){1'b0}};

    // 3. Last:
    //    We always output exactly BUFFER_DEPTH segments.
    //    TLAST is asserted on the very last segment of the block.
    assign m_tlast  = (rd_ptr == BUFFER_DEPTH - 1);

    // 4. Ready:
    //    Accept input only if not draining and not overflowed
    assign s_tready = (!draining) && (!full_error);

    // --------------------------------------------------------
    // Main Processing Logic
    // --------------------------------------------------------
    
    // Combinatorial Packing Logic (MSB First)
    // Applies the new pixel to the current buffer state
    always_comb begin
        next_pack_buffer = pack_buffer;
        next_pack_buffer[(SEGMENT_SIZE - 1 - pack_cnt) * PIXEL_WIDTH +: PIXEL_WIDTH] = s_tdata;
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            pack_buffer     <= '0;
            pack_cnt        <= '0;
            wr_ptr          <= '0;
            rd_ptr          <= '0;
            draining        <= 1'b0;
            full_error      <= 1'b0;
            valid_seg_count <= '0;
            // Clear memory for simulation safety
            for (int i = 0; i < BUFFER_DEPTH; i++) mem_data[i] <= '0;
        end else begin

            // ============================================================
            // STATE: DRAINING (Outputting Fixed Block)
            // ============================================================
            if (draining) begin
                if (m_tvalid && m_tready) begin
                    // We successfully sent one segment.
                    // Check if we reached the end of the fixed block.
                    if (rd_ptr == BUFFER_DEPTH - 1) begin
                        // Done. Reset for next packet.
                        draining        <= 1'b0;
                        rd_ptr          <= '0;
                        wr_ptr          <= '0;
                        pack_cnt        <= '0;
                        pack_buffer     <= '0;
                        full_error      <= 1'b0;
                        valid_seg_count <= '0;
                    end else begin
                        // Move to next segment
                        rd_ptr <= rd_ptr + 1;
                    end
                end
            end 

            // ============================================================
            // STATE: COLLECTING (Accumulating Pixels)
            // ============================================================
            else if (s_tvalid && s_tready) begin
                
                // Check if segment is complete OR if this is the last pixel
                if (pack_cnt == SEGMENT_SIZE - 1 || s_tlast) begin
                    
                    // 1. Write the completed/partial segment to memory
                    // (Any unused bits in next_pack_buffer are already 0 from reset/flush)
                    mem_data[wr_ptr] <= next_pack_buffer;
                    
                    // 2. Clear packing logic for next time
                    pack_cnt    <= 0;
                    pack_buffer <= '0;

                    // 3. Handle End of Packet
                    if (s_tlast) begin
                        draining <= 1'b1;
                        
                        // Store how many segments actually contain data.
                        // current wr_ptr index + 1 = count of segments used.
                        valid_seg_count <= wr_ptr + 1;
                    end 
                    else begin
                        // Packet continues. Increment Write Pointer.
                        if (wr_ptr < BUFFER_DEPTH - 1) begin
                            wr_ptr <= wr_ptr + 1;
                        end else begin
                            // Error: Input is larger than BUFFER_DEPTH allows
                            full_error <= 1'b1;
                        end
                    end

                end else begin
                    // Segment not finished, keep accumulating
                    pack_buffer <= next_pack_buffer;
                    pack_cnt    <= pack_cnt + 1;
                end
            end
        end
    end

endmodule