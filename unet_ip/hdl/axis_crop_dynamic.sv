`timescale 1ns / 1ps
module axis_crop_dynamic #(
    parameter DATA_WIDTH   = 16,
    parameter IMG_WIDTH    = 256,
    parameter IMG_HEIGHT   = 256
)(
    input  logic                                   clk,
    input  logic                                   rst_n,

    input  logic [$clog2(IMG_WIDTH)-1:0]           i_crop_x,
    input  logic [$clog2(IMG_HEIGHT)-1:0]          i_crop_y,
    input  logic [$clog2(IMG_WIDTH)-1:0]           i_crop_w,
    input  logic [$clog2(IMG_HEIGHT)-1:0]          i_crop_h,

    input  logic [DATA_WIDTH-1:0]                  s_tdata,
    input  logic                                   s_tvalid,
    output logic                                   s_tready,

    output logic [DATA_WIDTH-1:0]                  m_tdata,
    output logic                                   m_tvalid,
    input  logic                                   m_tready,
    output logic                                   m_tlast
);

    // Pixel and row counters
    logic [$clog2(IMG_WIDTH) -1 :0]  pixel_cnt;
    logic [$clog2(IMG_HEIGHT)-1 :0]  row_cnt;
    
    // Crop region signals
    logic in_crop_row, in_crop_col, forward_pixel;
    
    // Registered crop parameters
    logic [$clog2(IMG_WIDTH):0]   crop_x_reg, crop_w_reg;
    logic [$clog2(IMG_HEIGHT):0]  crop_y_reg, crop_h_reg;
    
    // Extended width for end calculations to prevent overflow
    logic [$clog2(IMG_HEIGHT):0]    crop_y_end;
    logic [$clog2(IMG_WIDTH):0]     crop_x_end;

    // Intermediate signals to select the correct parameter source
    logic [$clog2(IMG_WIDTH)-1:0]  active_crop_x;
    logic [$clog2(IMG_HEIGHT)-1:0] active_crop_y;
    logic [$clog2(IMG_WIDTH):0]    active_crop_w; // Note: Ensure width is sufficient (N+1 bits)
    logic [$clog2(IMG_HEIGHT):0]   active_crop_h;

    // Use inputs during the latching cycle (frame start), otherwise use registers
    // Note: This assumes i_crop_* inputs are valid when s_tvalid is high for the first pixel
    logic start_of_frame;
    assign start_of_frame = (pixel_cnt == 0 && row_cnt == 0);

    assign active_crop_x = start_of_frame ? i_crop_x : crop_x_reg;
    assign active_crop_y = start_of_frame ? i_crop_y : crop_y_reg;
    assign active_crop_w = start_of_frame ? i_crop_w : crop_w_reg;
    assign active_crop_h = start_of_frame ? i_crop_h : crop_h_reg;

    // Update the end-point calculations to use these active signals
    assign crop_y_end = active_crop_y + active_crop_h;
    assign crop_x_end = active_crop_x + active_crop_w;

    // Update the comparison logic to use active signals
    assign in_crop_row = (row_cnt >= active_crop_y) && (row_cnt < crop_y_end) && 
                        (active_crop_h != 0) && (crop_y_end <= IMG_HEIGHT);
                        
    assign in_crop_col = (pixel_cnt >= active_crop_x) && (pixel_cnt < crop_x_end) && 
                        (active_crop_w != 0) && (crop_x_end <= IMG_WIDTH);

    // Pixel and row counter logic
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            pixel_cnt <= 0;
            row_cnt   <= 0;
        end else if (s_tvalid && s_tready) begin
            if (pixel_cnt == IMG_WIDTH-1) begin
                pixel_cnt <= 0;
                if (row_cnt == IMG_HEIGHT-1) 
                    row_cnt <= 0;
                else 
                    row_cnt <= row_cnt + 1;
            end else begin
                pixel_cnt <= pixel_cnt + 1;
            end
        end
    end

    // Latch crop parameters at frame start
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            crop_x_reg <= 0;
            crop_y_reg <= 0;
            crop_w_reg <= IMG_WIDTH;
            crop_h_reg <= IMG_HEIGHT;
        end else if (pixel_cnt == 0 && row_cnt == 0 && s_tvalid && s_tready) begin
            // Latch at frame start
            crop_x_reg <= i_crop_x;
            crop_y_reg <= i_crop_y;
            crop_w_reg <= i_crop_w;
            crop_h_reg <= i_crop_h;
        end
    end

    // Forward pixel only if in crop region
    assign forward_pixel = in_crop_row && in_crop_col;

    // Output assignments
    assign m_tdata  = s_tdata;
    assign m_tvalid = s_tvalid && forward_pixel;
    // assign m_tlast  = ((pixel_cnt == (crop_x_end - 1)) && (row_cnt == (crop_y_end - 1)) && m_tvalid )? 1 : 0;
    assign m_tlast  = ((pixel_cnt == (crop_x_end - 1)) && m_tvalid )? 1 : 0;
    assign s_tready = (!forward_pixel) ? 1'b1 : m_tready;

endmodule