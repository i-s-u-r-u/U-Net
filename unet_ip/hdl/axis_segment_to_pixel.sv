`timescale 1ns / 1ps

module axis_segment_to_pixel #(
    parameter PIXEL_WIDTH  = 16, // Width of one pixel
    parameter SEGMENT_SIZE = 4   // Number of pixels per segment
)(
    input  logic clk,
    input  logic rst_n,

    // Input: Segment Stream (Wide)
    // Width = PIXEL_WIDTH * SEGMENT_SIZE
    input  logic [PIXEL_WIDTH*SEGMENT_SIZE-1:0] s_tdata,
    input  logic                                s_tvalid,
    output logic                                s_tready,

    // Output: Pixel Stream (Narrow)
    output logic [PIXEL_WIDTH-1:0]              m_tdata,
    output logic                                m_tvalid,
    input  logic                                m_tready
);

    // --------------------------------------------------------
    // Internal Signals
    // --------------------------------------------------------
    logic [PIXEL_WIDTH*SEGMENT_SIZE-1:0] segment_buffer;
    logic [$clog2(SEGMENT_SIZE)-1:0]     pixel_cnt;
    logic                                active; 

    // --------------------------------------------------------
    // Control Logic
    // --------------------------------------------------------
    
    assign m_tvalid = active;

    // --------------------------------------------------------
    // CHANGED: Indexing for MSB First
    // --------------------------------------------------------
    // We calculate the start bit for the current pixel.
    // When pixel_cnt is 0 (first), we want the top-most pixel.
    // Formula: (Total_Segments - 1 - current_count) * Width
    assign m_tdata = segment_buffer[ (SEGMENT_SIZE - 1 - pixel_cnt) * PIXEL_WIDTH +: PIXEL_WIDTH ];

    // Upstream Backpressure:
    // Ready if empty OR if we are processing the LAST pixel and it's being accepted.
    assign s_tready = (!active) || (m_tready && (pixel_cnt == SEGMENT_SIZE - 1));

    // --------------------------------------------------------
    // Sequential Logic
    // --------------------------------------------------------
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            active         <= 1'b0;
            pixel_cnt      <= '0;
            segment_buffer <= '0;
        end else begin
            if (active) begin
                if (m_tready) begin
                    if (pixel_cnt == SEGMENT_SIZE - 1) begin
                        // Done with current segment. Check if next segment is ready.
                        if (s_tvalid) begin
                            segment_buffer <= s_tdata;
                            pixel_cnt      <= 0;
                            active         <= 1'b1;
                        end else begin
                            active         <= 1'b0;
                            pixel_cnt      <= 0;
                        end
                    end else begin
                        // Move to next pixel in the segment
                        pixel_cnt <= pixel_cnt + 1;
                    end
                end
            end else begin
                // IDLE: Load data if valid
                if (s_tvalid) begin
                    segment_buffer <= s_tdata;
                    active         <= 1'b1;
                    pixel_cnt      <= 0;
                end
            end
        end
    end

endmodule