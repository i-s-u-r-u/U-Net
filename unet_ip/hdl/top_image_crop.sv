module top_image_crop #(
    parameter integer S_AXIS_DATA_WIDTH = 256,
    parameter integer M_AXIS_DATA_WIDTH = 256,
    parameter integer IMG_WIDTH         = 64,
    parameter integer IMG_HEIGHT        = 64
) (
    input  wire                              clk,
    input  wire                              rst_n,
    // S_AXIS slave interface - Input Data
    input  wire [S_AXIS_DATA_WIDTH-1:0]      s_axis_in_tdata_i,
    input  wire                              s_axis_in_tvalid_i,
    output wire                              s_axis_in_tready_o,
    input  wire                              s_axis_in_tlast_i,
    // S_AXIS slave interface - Memory Data
    input  wire [S_AXIS_DATA_WIDTH-1:0]      s_axis_mem_tdata_i,
    input  wire                              s_axis_mem_tvalid_i,
    output wire                              s_axis_mem_tready_o,
    input  wire                              s_axis_mem_tlast_i,
    // M_AXIS master interface - Output Data
    output wire [M_AXIS_DATA_WIDTH-1:0]      m_axis_tdata_o,
    output wire                              m_axis_tvalid_o,
    input  wire                              m_axis_tready_i,
    output wire                              m_axis_tlast_o,

    // Dynamic Crop Configuration inputs
    input  logic [$clog2(IMG_WIDTH)-1:0]        i_crop_x,
    input  logic [$clog2(IMG_HEIGHT)-1:0]       i_crop_y,
    input  logic [$clog2(IMG_WIDTH):0]          i_crop_w,
    input  logic [$clog2(IMG_HEIGHT):0]         i_crop_h,

    // Control Signals
    output wire                              in_mem_req_o,
    input  wire                              in_mem_req_done_i,

    output wire                              out_mem_req_o,
    input  wire                              out_mem_req_done_i,

    input  wire                              master_start,
    output wire                              idle,
    output wire                              ready,
    output wire                              done
);
    // Skid Buffer Signals
    logic [S_AXIS_DATA_WIDTH - 1 : 0]           img_crop_out_data;
    logic                                       img_crop_out_valid;
    logic                                       img_crop_out_ready;

    logic [S_AXIS_DATA_WIDTH - 1 : 0]           skid_to_vadd_data;
    logic                                       skid_to_vadd_valid;
    logic                                       skid_to_vadd_ready;

    logic                                       crop_out_mem_req_done;
    logic                                       vadd_out_mem_req_done;

    // Register reset
    always @(posedge clk) begin
    areset <= ~rst_n;
    end

    // Pulse generation for sequencer start
    always @(posedge clk) begin
        master_start_r     <= master_start;
    end

    assign master_start_pulse     = master_start & ~master_start_r;

    // Done logic
    always @(posedge clk) begin
    if (areset) begin
        done_r <= '0;
    end
    else begin
        done_r <= (master_start_pulse | done) ? '0 : done_r | all_done;
    end
    end

    // Overall done/idle/ready
    assign done  = all_done;
    assign idle  = done; // Must Check
    assign ready = done;

    image_crop_axis  #(
        .DATA_WIDTH             ( DATA_WIDTH             ),
        .SEGMENT_SIZE           ( SEGMENT_SIZE           ),
        .IMG_WIDTH              ( IMG_WIDTH              ),
        .IMG_HEIGHT             ( IMG_HEIGHT             )
    )
    inst_image_crop_axis
    (
        .clk_i                  ( clk                    ),
        .rst_i                  ( areset                 ),
        .start_i                ( seq_start_pulse        ),
        .done_o                 (                        ),
        .cfg_crop_x_i           ( i_crop_x               ),
        .cfg_crop_y_i           ( i_crop_y               ),
        .cfg_crop_w_i           ( i_crop_w               ),
        .cfg_crop_h_i           ( i_crop_h               ),
        .in_mem_req_o           ( in_mem_req_o           ),
        .in_mem_req_done_i      ( in_mem_req_done_i      ),
        .s_axis_tdata_i         ( s_axis_in_tdata_i      ),
        .s_axis_tvalid_i        ( s_axis_in_tvalid_i     ),
        .s_axis_tready_o        ( s_axis_in_tready_o     ),
        .out_mem_req_o          (                        ),
        .out_mem_req_done_i     ( crop_out_mem_req_done  ),
        .m_axis_tdata_o         ( img_crop_out_data      ),
        .m_axis_tvalid_o        ( img_crop_out_valid     ),
        .m_axis_tready_i        ( img_crop_out_ready     )
    );

    skid_buffer #(
        .DATA_WIDTH             ( S_AXIS_DATA_WIDTH     )
    ) inst_repack_to_vadd_skid (
        .clk                    ( clk                   ),
        .rstn                   ( ~areset               ),
        .s_data                 ( img_crop_out_data     ),
        .s_valid                ( img_crop_out_valid    ),
        .s_ready                ( img_crop_out_ready    ),
        .m_data                 ( skid_to_vadd_data     ),
        .m_valid                ( skid_to_vadd_valid    ),
        .m_ready                ( skid_to_vadd_ready    )
    );

    v_adder_axis #(
    .C_AXIS_TDATA_WIDTH       ( M_AXIS_DATA_WIDTH     ),
    .C_ADDER_BIT_WIDTH        ( DATA_WIDTH            ) 
    )
    inst_v_adder(
    .clk_i                    ( clk                  ),
    .rst_i                    ( areset               ),
    .start_i                  ( seq_start_pulse      ),
    .done_o                   (                      ),
    .in_mem_A_req_o           (                      ),
    .in_mem_A_req_done_i      (                      ),
    .s_A_axis_tdata_i         ( skid_to_vadd_data    ),
    .s_A_axis_tvalid_i        ( skid_to_vadd_valid   ),
    .s_A_axis_tready_o        ( skid_to_vadd_ready   ),
    .in_mem_B_req_o           (                      ),
    .in_mem_B_req_done_i      (                      ),
    .s_B_axis_tdata_i         ( s_axis_mem_tdata_i   ),
    .s_B_axis_tvalid_i        ( s_axis_mem_tvalid_i  ),
    .s_B_axis_tready_o        ( s_axis_mem_tready_o  ),
    .out_mem_req_o            ( out_mem_req_o        ),
    .out_mem_req_done_i       ( vadd_out_mem_req_done),
    .m_axis_tdata_o           ( m_axis_tdata_o       ),
    .m_axis_tvalid_o          ( m_axis_tvalid_o      ),
    .m_axis_tready_i          ( m_axis_tready_i      )
    );

    assign crop_out_mem_req_done = out_mem_req_done_i;
    assign vadd_out_mem_req_done = out_mem_req_done_i;

endmodule