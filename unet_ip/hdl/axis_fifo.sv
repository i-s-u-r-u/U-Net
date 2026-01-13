module axis_fifo #(
    parameter integer DATA_WIDTH = 512,
    parameter integer FIFO_DEPTH = 32
) (
    // System Signals
    input wire aclk,
    input wire aresetn,

    // Slave Interface (Input)
    input  wire [DATA_WIDTH-1:0] s_axis_tdata,
    input  wire                  s_axis_tvalid,
    output wire                  s_axis_tready,

    // Master Interface (Output)
    output wire [DATA_WIDTH-1:0] m_axis_tdata,
    output wire                  m_axis_tvalid,
    input  wire                  m_axis_tready
);

    // FIFO Instantiation
    dual_clock_fifo #(
        .DATA_WIDTH(DATA_WIDTH),
        .FIFO_DEPTH(FIFO_DEPTH)
    ) fifo_inst (
        .w_clk(aclk),
        .w_rst_n(aresetn),
        .w_en(s_axis_tvalid & s_axis_tready),
        .w_data(s_axis_tdata),
        .w_full(w_full),

        .r_clk(aclk),
        .r_rst_n(aresetn),
        .r_en(m_axis_tready & m_axis_tvalid),
        .r_data(m_axis_tdata),
        .r_empty(r_empty)
    );

    // Input Logic
    assign s_axis_tready = ~w_full;

    // Output Logic
    assign m_axis_tvalid = ~r_empty;

endmodule