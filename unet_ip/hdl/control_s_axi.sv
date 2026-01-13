`timescale 1ns/1ps

module control_s_axi #(
    parameter C_S_AXI_ADDR_WIDTH = 32,
    parameter C_S_AXI_DATA_WIDTH = 32
) (
    input  wire                          ACLK,
    input  wire                          ARESET,
    input  wire                          ACLK_EN,
    input  wire [C_S_AXI_ADDR_WIDTH-1:0] AWADDR,
    input  wire                          AWVALID,
    output wire                          AWREADY,
    input  wire [C_S_AXI_DATA_WIDTH-1:0] WDATA,
    input  wire [C_S_AXI_DATA_WIDTH/8-1:0] WSTRB,
    input  wire                          WVALID,
    output wire                          WREADY,
    output wire [1:0]                    BRESP,
    output wire                          BVALID,
    input  wire                          BREADY,
    input  wire [C_S_AXI_ADDR_WIDTH-1:0] ARADDR,
    input  wire                          ARVALID,
    output wire                          ARREADY,
    output wire [C_S_AXI_DATA_WIDTH-1:0] RDATA,
    output wire [1:0]                    RRESP,
    output wire                          RVALID,
    input  wire                          RREADY,
    output wire                          interrupt,
    // Control signals to top_wrapper
    output wire                          user_start,
    input  wire                          user_done,
    input  wire                          user_ready,
    input  wire                          user_idle
);

//------------------------Address Map-------------------
// 0x00 : Control signals (ap_start, ap_done, ap_idle, ap_ready)
// 0x04 : Global Interrupt Enable
// 0x08 : IP Interrupt Enable
// 0x0c : IP Interrupt Status
// 0x10 : User Control

localparam
    ADDR_AP_CTRL         = 8'h00,
    ADDR_GIE             = 8'h04,
    ADDR_IER             = 8'h08,
    ADDR_ISR             = 8'h0c,
    ADDR_USER_CTRL       = 8'h10,

    WRIDLE = 2'd0, WRDATA = 2'd1, WRRESP = 2'd2, WRRESET = 2'd3,
    RDIDLE = 2'd0, RDDATA = 2'd1, RDRESET = 2'd2,
    ADDR_BITS = 8;

reg  [1:0]           wstate = WRRESET;
reg  [1:0]           wnext;
reg  [ADDR_BITS-1:0] waddr;
wire [31:0]          wmask;
wire                 aw_hs, w_hs;
reg  [1:0]           rstate = RDRESET;
reg  [1:0]           rnext;
reg  [31:0]          rdata;
wire                 ar_hs;
wire [ADDR_BITS-1:0] raddr;

reg        int_ap_idle, int_ap_ready;
reg        int_ap_done = 1'b0;
reg        int_ap_start = 1'b0;
reg        int_auto_restart = 1'b0;
reg        int_gie = 1'b0;
reg  [1:0] int_ier = 2'b0;
reg  [1:0] int_isr = 2'b0;

// AXI Write FSM
assign AWREADY = (wstate == WRIDLE);
assign WREADY  = (wstate == WRDATA);
assign BRESP   = 2'b00;
assign BVALID  = (wstate == WRRESP);
assign wmask   = {{8{WSTRB[3]}}, {8{WSTRB[2]}}, {8{WSTRB[1]}}, {8{WSTRB[0]}}};
assign aw_hs   = AWVALID & AWREADY;
assign w_hs    = WVALID & WREADY;

always @(posedge ACLK) begin
    if (ARESET) wstate <= WRRESET;
    else if (ACLK_EN) wstate <= wnext;
end

always @(*) begin
    case (wstate)
        WRIDLE:  wnext = AWVALID ? WRDATA : WRIDLE;
        WRDATA:  wnext = WVALID ? WRRESP : WRDATA;
        WRRESP:  wnext = BREADY ? WRIDLE : WRRESP;
        default: wnext = WRIDLE;
    endcase
end

always @(posedge ACLK) begin
    if (ACLK_EN && aw_hs) waddr <= AWADDR[ADDR_BITS-1:0];
end

// AXI Read FSM
assign ARREADY = (rstate == RDIDLE);
assign RDATA   = rdata;
assign RRESP   = 2'b00;
assign RVALID  = (rstate == RDDATA);
assign ar_hs   = ARVALID & ARREADY;
assign raddr   = ARADDR[ADDR_BITS-1:0];

always @(posedge ACLK) begin
    if (ARESET) rstate <= RDRESET;
    else if (ACLK_EN) rstate <= rnext;
end

always @(*) begin
    case (rstate)
        RDIDLE:  rnext = ARVALID ? RDDATA : RDIDLE;
        RDDATA:  rnext = (RREADY & RVALID) ? RDIDLE : RDDATA;
        default: rnext = RDIDLE;
    endcase
end

always @(posedge ACLK) begin
    if (ACLK_EN && ar_hs) begin
        rdata <= 32'b0;
        case (raddr)
            ADDR_USER_CTRL: begin
                rdata[0] <= int_ap_start;
                rdata[1] <= int_ap_done;
                rdata[2] <= int_ap_idle;
                rdata[3] <= int_ap_ready;
                rdata[7] <= int_auto_restart;
            end
            ADDR_GIE:               rdata <= {31'b0, int_gie};
            ADDR_IER:               rdata <= {30'b0, int_ier};
            ADDR_ISR:               rdata <= {30'b0, int_isr};
        endcase
    end
end

// Output assignments
assign interrupt         = int_gie & (|int_isr);
assign user_start        = int_ap_start;

// Register write logic
always @(posedge ACLK) begin
    if (ARESET) int_ap_start <= 1'b0;
    else if (ACLK_EN) begin
        if (w_hs && waddr == ADDR_USER_CTRL && WSTRB[0] && WDATA[0])
            int_ap_start <= 1'b1;
        else if (user_done)
            int_ap_start <= int_auto_restart;
    end
end

always @(posedge ACLK) begin
    if (ARESET) int_ap_done <= 1'b0;
    else if (ACLK_EN) begin
        if (user_done) int_ap_done <= 1'b1;
        else if (ar_hs && raddr == ADDR_USER_CTRL) int_ap_done <= 1'b0;
        else if (w_hs && waddr == ADDR_USER_CTRL && WSTRB[1] && ~WDATA[1]) int_ap_done <= 1'b0;
    end
end

always @(posedge ACLK) begin
    if (ARESET) int_ap_idle <= 1'b1;
    else if (ACLK_EN) int_ap_idle <= user_idle & ~int_ap_start;
end

always @(posedge ACLK) begin
    if (ARESET) int_ap_ready <= 1'b0;
    else if (ACLK_EN) int_ap_ready <= user_done;
end

always @(posedge ACLK) begin
    if (ARESET) int_auto_restart <= 1'b0;
    else if (ACLK_EN && w_hs && waddr == ADDR_USER_CTRL && WSTRB[0])
        int_auto_restart <= WDATA[7];
end

always @(posedge ACLK) begin
    if (ARESET) int_gie <= 1'b0;
    else if (ACLK_EN && w_hs && waddr == ADDR_GIE && WSTRB[0])
        int_gie <= WDATA[0];
end

always @(posedge ACLK) begin
    if (ARESET) int_ier <= 2'b0;
    else if (ACLK_EN && w_hs && waddr == ADDR_IER && WSTRB[0])
        int_ier <= WDATA[1:0];
end

always @(posedge ACLK) begin
    if (ARESET) int_isr[0] <= 1'b0;
    else if (ACLK_EN) begin
        if (int_ier[0] & user_done) int_isr[0] <= 1'b1;
        else if (w_hs && waddr == ADDR_ISR && WSTRB[0])
            int_isr[0] <= int_isr[0] ^ WDATA[0];
    end
end

always @(posedge ACLK) begin
    if (ARESET) int_isr[1] <= 1'b0;
    else if (ACLK_EN) begin
        if (int_ier[1] & user_done) int_isr[1] <= 1'b1;
        else if (w_hs && waddr == ADDR_ISR && WSTRB[0])
            int_isr[1] <= int_isr[1] ^ WDATA[1];
    end
end

endmodule