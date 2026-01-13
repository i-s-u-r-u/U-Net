`timescale 1ns/1ps

module axis_kernel_demux #(
    parameter DATA_WIDTH = 256
)(
    // Selection (0=Slave0, 1=Slave1, 2=Slave2)
    input  wire [1:0]              sel_i,

    // Slave Interface (Input from AXI Master)
    input  wire [DATA_WIDTH-1:0]   s_axis_tdata,
    input  wire                    s_axis_tvalid,
    output wire                    s_axis_tready,
    input  wire                    s_axis_tlast,

    // Master Interface 0 (To PE 0)
    output wire [DATA_WIDTH-1:0]   m0_axis_tdata,
    output wire                    m0_axis_tvalid,
    input  wire                    m0_axis_tready,
    output wire                    m0_axis_tlast,

    // Master Interface 1 (To PE 1)
    output wire [DATA_WIDTH-1:0]   m1_axis_tdata,
    output wire                    m1_axis_tvalid,
    input  wire                    m1_axis_tready,
    output wire                    m1_axis_tlast,

    // Master Interface 2 (To PE 2)
    output wire [DATA_WIDTH-1:0]   m2_axis_tdata,
    output wire                    m2_axis_tvalid,
    input  wire                    m2_axis_tready,
    output wire                    m2_axis_tlast
);

    // Data and Control broadcasting
    // We mask tvalid based on selection so inactive modules don't receive spurious data
    assign m0_axis_tdata  = s_axis_tdata;
    assign m0_axis_tlast  = s_axis_tlast;
    assign m0_axis_tvalid = (sel_i == 2'd0) ? s_axis_tvalid : 1'b0;

    assign m1_axis_tdata  = s_axis_tdata;
    assign m1_axis_tlast  = s_axis_tlast;
    assign m1_axis_tvalid = (sel_i == 2'd1) ? s_axis_tvalid : 1'b0;

    assign m2_axis_tdata  = s_axis_tdata;
    assign m2_axis_tlast  = s_axis_tlast;
    assign m2_axis_tvalid = (sel_i == 2'd2) ? s_axis_tvalid : 1'b0;

    // Backpressure Muxing
    assign s_axis_tready = (sel_i == 2'd0) ? m0_axis_tready :
                           (sel_i == 2'd1) ? m1_axis_tready :
                           (sel_i == 2'd2) ? m2_axis_tready : 1'b0;

endmodule