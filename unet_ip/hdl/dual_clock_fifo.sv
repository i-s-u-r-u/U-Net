/*
 * Dual-Clock FIFO
 *
 * Parameters:
 *   DATA_WIDTH - Width of the data bus
 *   FIFO_DEPTH - Depth of the FIFO
 */
module dual_clock_fifo #(
    parameter integer DATA_WIDTH = 512,
    parameter integer FIFO_DEPTH = 32
) (
    // Write Port
    input wire w_clk,
    input wire w_rst_n,
    input wire w_en,
    input wire [DATA_WIDTH-1:0] w_data,
    output wire w_full,

    // Read Port
    input wire r_clk,
    input wire r_rst_n,
    input wire r_en,
    output wire [DATA_WIDTH-1:0] r_data,
    output wire r_empty
);

    localparam ADDR_WIDTH = $clog2(FIFO_DEPTH);

    reg [DATA_WIDTH-1:0] mem [0:FIFO_DEPTH-1];
    reg [ADDR_WIDTH:0] w_ptr_reg = 0, w_ptr_sync1 = 0, w_ptr_sync2 = 0;
    reg [ADDR_WIDTH:0] r_ptr_reg = 0, r_ptr_sync1 = 0, r_ptr_sync2 = 0;

    wire [ADDR_WIDTH:0] w_ptr_next, r_ptr_next;
    wire w_full_comb, r_empty_comb;

    // Write Logic
    always @(posedge w_clk or negedge w_rst_n) begin
        if (!w_rst_n) begin
            w_ptr_reg <= 0;
        end else if (w_en & ~w_full) begin
            mem[w_ptr_reg[ADDR_WIDTH-1:0]] <= w_data;
            w_ptr_reg <= w_ptr_next;
        end
    end

    // Read Logic
    always @(posedge r_clk or negedge r_rst_n) begin
        if (!r_rst_n) begin
            r_ptr_reg <= 0;
        end else if (r_en & ~r_empty) begin
            r_ptr_reg <= r_ptr_next;
        end
    end

    // Pointer Synchronization (Write to Read)
    always @(posedge r_clk or negedge r_rst_n) begin
        if (!r_rst_n) begin
            w_ptr_sync1 <= 0;
            w_ptr_sync2 <= 0;
        end else begin
            w_ptr_sync1 <= w_ptr_reg;
            w_ptr_sync2 <= w_ptr_sync1;
        end
    end

    // Pointer Synchronization (Read to Write)
    always @(posedge w_clk or negedge w_rst_n) begin
        if (!w_rst_n) begin
            r_ptr_sync1 <= 0;
            r_ptr_sync2 <= 0;
        end else begin
            r_ptr_sync1 <= r_ptr_reg;
            r_ptr_sync2 <= r_ptr_sync1;
        end
    end

    // Next Pointer and Full/Empty Logic
    assign w_ptr_next = w_ptr_reg + 1;
    assign r_ptr_next = r_ptr_reg + 1;

    assign w_full_comb = (w_ptr_next == {~r_ptr_sync2[ADDR_WIDTH], r_ptr_sync2[ADDR_WIDTH-1:0]});
    assign r_empty_comb = (r_ptr_reg == w_ptr_sync2);

    assign w_full = w_full_comb;
    assign r_empty = r_empty_comb;
    assign r_data = mem[r_ptr_reg[ADDR_WIDTH-1:0]];

endmodule