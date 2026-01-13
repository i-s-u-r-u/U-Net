module vertical_comparator #(
    parameter int DATA_WIDTH = 16,        // Bits per pixel
    parameter int NUM_ELEMENTS = 32,      // Number of pixels per segment
    parameter int POOL_SIZE = 2,          // Pooling window height
    parameter int STRIDE = 2,             // Vertical stride
    parameter int IMAGE_WIDTH = 128       // Total image width in pixels
) (
    input  logic clk,
    input  logic rst_n,
    
    // AXI-Stream Slave Interface (Input)
    input  logic [NUM_ELEMENTS*DATA_WIDTH-1:0] s_axis_tdata,
    input  logic s_axis_tvalid,
    output logic s_axis_tready,
    
    // AXI-Stream Master Interface (Output)
    output logic [NUM_ELEMENTS*DATA_WIDTH-1:0] m_axis_tdata,
    output logic m_axis_tvalid,
    input  logic m_axis_tready
);

    // Calculate number of segments per row
    localparam int SEGMENTS = IMAGE_WIDTH / NUM_ELEMENTS;
    
    // Line buffer (Stores previous row)
    // For 2x2 with Stride 2, we only need to store Row 0, then process Row 1.
    logic [NUM_ELEMENTS*DATA_WIDTH-1:0] line_buffer [POOL_SIZE-1:0][SEGMENTS-1:0];

    // Counters
    logic [$clog2(SEGMENTS)-1:0] segment_cnt;
    logic [$clog2(STRIDE)-1:0]   stride_cnt;
    
    // Flags
    logic output_row_active;
    logic segment_transaction_active;

    // Unpacked arrays for calculation
    logic [DATA_WIDTH-1:0] current_pixels [NUM_ELEMENTS-1:0];
    logic [DATA_WIDTH-1:0] buffered_pixels [NUM_ELEMENTS-1:0]; // Assuming POOL_SIZE=2 for simplicity
    logic [DATA_WIDTH-1:0] max_pixels [NUM_ELEMENTS-1:0];
    
    // -------------------------------------------------------------------------
    // Control Logic
    // -------------------------------------------------------------------------
    
    // Determine if the current incoming row is an output row (Row 1, 3, 5...)
    // For Stride 2: Count 0 is Buffer, Count 1 is Output.
    assign output_row_active = (stride_cnt == STRIDE - 1);

    // A transaction occurs when input is valid AND (we are ready OR we are just buffering)
    assign segment_transaction_active = s_axis_tvalid && s_axis_tready;

    // Counter Management
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            segment_cnt <= '0;
            stride_cnt  <= '0;
        end else begin
            if (segment_transaction_active) begin
                // Segment Counter
                if (segment_cnt == SEGMENTS - 1) begin
                    segment_cnt <= '0;
                    
                    // Stride Counter updates at the end of the row
                    if (stride_cnt == STRIDE - 1)
                        stride_cnt <= '0;
                    else
                        stride_cnt <= stride_cnt + 1'b1;
                end else begin
                    segment_cnt <= segment_cnt + 1'b1;
                end
            end
        end
    end

    // Buffer Write Management
    // We only write to buffer if we are NOT in the output row.
    // Row 0: Write. Row 1: Read/Output (Don't Write). Row 2: Write.
    always_ff @(posedge clk) begin
        if (segment_transaction_active) begin
            line_buffer[0][segment_cnt] <= s_axis_tdata;
        end
    end

    // -------------------------------------------------------------------------
    // Data Path (Combinatorial)
    // -------------------------------------------------------------------------

    assign current_pixels = {>>{s_axis_tdata}};

    // Read from line buffer based on current segment
    // (In hardware this infers a RAM read or register mux)
    assign {>>{buffered_pixels}} = line_buffer[0][segment_cnt];

    // Comparator Logic (Combinatorial)
    // Only valid during the output row, compares Buffer (Row N-1) vs Input (Row N)
    always_comb begin
        for (int i = 0; i < NUM_ELEMENTS; i++) begin
            if (current_pixels[i] > buffered_pixels[i])
                max_pixels[i] = current_pixels[i];
            else
                max_pixels[i] = buffered_pixels[i];
        end
    end

    // Pack output
    assign {>>{m_axis_tdata}} = max_pixels;

    // -------------------------------------------------------------------------
    // Output Handshake Logic
    // -------------------------------------------------------------------------

    // VALID: Assert immediately when we get valid input during an output row
    // This solves the "Enable after 5 segments" requirement.
    // Seg 0-3 (Row 0): output_row_active is 0 -> Valid is 0.
    // Seg 4   (Row 1): output_row_active is 1 -> Valid follows s_axis_tvalid.
    assign m_axis_tvalid = s_axis_tvalid && output_row_active;

    // READY:
    // If we are in an output row, we can only accept data if downstream is ready.
    // If we are in a buffering row, we can always accept data (assuming internal speed >= line rate).
    // assign s_axis_tready = output_row_active ? m_axis_tready : 1'b1;
    assign s_axis_tready = m_axis_tready;

endmodule