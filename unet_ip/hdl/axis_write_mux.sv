`timescale 1ns/1ps

module axis_write_mux #(
    parameter DATA_WIDTH = 256
)(
    // Selection
    input  wire [2:0]              sel_i,

    // Slave Interface 0 (From PE 0)
    input  wire [DATA_WIDTH-1:0]   s0_axis_tdata,
    input  wire                    s0_axis_tvalid,
    output wire                    s0_axis_tready,
    input  wire                    s0_axis_tlast,

    // Slave Interface 1 (From PE 1)
    input  wire [DATA_WIDTH-1:0]   s1_axis_tdata,
    input  wire                    s1_axis_tvalid,
    output wire                    s1_axis_tready,
    input  wire                    s1_axis_tlast,

    // Slave Interface 2 (From PE 2)
    input  wire [DATA_WIDTH-1:0]   s2_axis_tdata,
    input  wire                    s2_axis_tvalid,
    output wire                    s2_axis_tready,
    input  wire                    s2_axis_tlast,

    // Slave Interface 3 (From PE 3)
    input  wire [DATA_WIDTH-1:0]   s3_axis_tdata,
    input  wire                    s3_axis_tvalid,
    output wire                    s3_axis_tready,
    input  wire                    s3_axis_tlast,

    // Slave Interface 4 (From PE 4)
    input  wire [DATA_WIDTH-1:0]   s4_axis_tdata,
    input  wire                    s4_axis_tvalid,
    output wire                    s4_axis_tready,
    input  wire                    s4_axis_tlast,

    // Slave Interface 5 (From PE 5)
    input  wire [DATA_WIDTH-1:0]   s5_axis_tdata,
    input  wire                    s5_axis_tvalid,
    output wire                    s5_axis_tready,
    input  wire                    s5_axis_tlast,

    // Master Interface (To AXI Write Master)
    output wire [DATA_WIDTH-1:0]   m_axis_tdata,
    output wire                    m_axis_tvalid,
    input  wire                    m_axis_tready,
    output wire                    m_axis_tlast
);

    // Forward Path Muxing
    assign m_axis_tdata = (sel_i == 3'd0) ? s0_axis_tdata :
                          (sel_i == 3'd1) ? s1_axis_tdata :
                          (sel_i == 3'd2) ? s2_axis_tdata :
                          (sel_i == 3'd3) ? s3_axis_tdata :
                          (sel_i == 3'd4) ? s4_axis_tdata :
                                            s5_axis_tdata;

    assign m_axis_tvalid = (sel_i == 3'd0) ? s0_axis_tvalid :
                           (sel_i == 3'd1) ? s1_axis_tvalid :
                           (sel_i == 3'd2) ? s2_axis_tvalid :
                           (sel_i == 3'd3) ? s3_axis_tvalid :
                           (sel_i == 3'd4) ? s4_axis_tvalid :
                                             s5_axis_tvalid;
                                             
    assign m_axis_tlast  = (sel_i == 3'd0) ? s0_axis_tlast :
                           (sel_i == 3'd1) ? s1_axis_tlast :
                           (sel_i == 3'd2) ? s2_axis_tlast :
                           (sel_i == 3'd3) ? s3_axis_tlast :
                           (sel_i == 3'd4) ? s4_axis_tlast :
                                             s5_axis_tlast;

    // Backward Path (Ready) Demuxing
    assign s0_axis_tready = (sel_i == 3'd0) ? m_axis_tready : 1'b0;
    assign s1_axis_tready = (sel_i == 3'd1) ? m_axis_tready : 1'b0;
    assign s2_axis_tready = (sel_i == 3'd2) ? m_axis_tready : 1'b0;
    assign s3_axis_tready = (sel_i == 3'd3) ? m_axis_tready : 1'b0;
    assign s4_axis_tready = (sel_i == 3'd4) ? m_axis_tready : 1'b0;
    assign s5_axis_tready = (sel_i == 3'd5) ? m_axis_tready : 1'b0;

endmodule