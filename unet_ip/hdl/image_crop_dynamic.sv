`timescale 1ns / 1ps

module image_crop_dynamic #(
    parameter DATA_WIDTH   = 16     ,  // Width of a single pixel
    parameter SEGMENT_SIZE = 4      ,  // Number of pixels per segment
    parameter IMG_WIDTH    = 256    ,
    parameter IMG_HEIGHT   = 256
)(
    input  logic                                clk,
    input  logic                                rst_n,

    // Dynamic Crop Configuration inputs
    input  logic [$clog2(IMG_WIDTH)-1:0]        i_crop_x,
    input  logic [$clog2(IMG_HEIGHT)-1:0]       i_crop_y,
    input  logic [$clog2(IMG_WIDTH)-1:0]        i_crop_w,
    input  logic [$clog2(IMG_HEIGHT)-1:0]       i_crop_h,

    // Input Stream (Segments)
    input  logic [DATA_WIDTH*SEGMENT_SIZE-1:0]  s_tdata,
    input  logic                                s_tvalid,
    output logic                                s_tready,

    // Output Stream (Segments)
    output logic [DATA_WIDTH*SEGMENT_SIZE-1:0]  m_tdata,
    output logic                                m_tvalid,
    input  logic                                m_tready
);

    // -------------------------------------------------------------------------
    // Interconnect Signals
    // -------------------------------------------------------------------------
    
    // Wires between Unpacker -> Cropper
    logic [DATA_WIDTH-1:0] pixel_stream_data;
    logic                  pixel_stream_valid;
    logic                  pixel_stream_ready;

    // Wires between Cropper -> Packer
    logic [DATA_WIDTH-1:0] cropped_pixel_data;
    logic                  cropped_pixel_valid;
    logic                  cropped_pixel_ready;
    logic                  cropped_pixel_last;

    // -------------------------------------------------------------------------
    // 1. Segment to Pixel (Unpacker)
    //    Converts the wide bus into a single pixel stream (MSB First).
    // -------------------------------------------------------------------------
    axis_segment_to_pixel #(
        .PIXEL_WIDTH  (DATA_WIDTH),
        .SEGMENT_SIZE (SEGMENT_SIZE)
    ) u_unpacker (
        .clk      (clk),
        .rst_n    (rst_n),
        
        .s_tdata  (s_tdata),
        .s_tvalid (s_tvalid),
        .s_tready (s_tready),       // Propagated backpressure

        .m_tdata  (pixel_stream_data),
        .m_tvalid (pixel_stream_valid),
        .m_tready (pixel_stream_ready)
    );

    // -------------------------------------------------------------------------
    // 2. Crop Logic (Dynamic)
    // -------------------------------------------------------------------------
    axis_crop_dynamic #(
        .DATA_WIDTH   (DATA_WIDTH),
        .IMG_WIDTH    (IMG_WIDTH),
        .IMG_HEIGHT   (IMG_HEIGHT)
    ) u_cropper (
        .clk      (clk),
        .rst_n    (rst_n),
        // Connect configuration signals
        .i_crop_x (i_crop_x),
        .i_crop_y (i_crop_y),
        .i_crop_w (i_crop_w),
        .i_crop_h (i_crop_h),
        // Stream interface
        .s_tdata  (pixel_stream_data),
        .s_tvalid (pixel_stream_valid),
        .s_tready (pixel_stream_ready),

        .m_tdata  (cropped_pixel_data),
        .m_tvalid (cropped_pixel_valid), 
        .m_tready (cropped_pixel_ready),
        .m_tlast  (cropped_pixel_last)
    );

    // -------------------------------------------------------------------------
    // 3. Pixel to Segment (Packer)
    //    Collects valid cropped pixels and packs them into segments.
    // -------------------------------------------------------------------------
    axis_pixel_to_segment #(
        .PIXEL_WIDTH  (DATA_WIDTH),
        .SEGMENT_SIZE (SEGMENT_SIZE)
    ) u_packer (
        .clk      (clk),
        .rst_n    (rst_n),

        .s_tdata  (cropped_pixel_data),
        .s_tvalid (cropped_pixel_valid),
        .s_tready (cropped_pixel_ready),
        .s_tlast  (cropped_pixel_last),

        .m_tdata  (m_tdata),
        .m_tvalid (m_tvalid),
        .m_tready (m_tready)
    );

endmodule