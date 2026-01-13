module sliding_fifo #(
    parameter DATA_WIDTH = 480,
    parameter NUM_ROWS   = 126,
    parameter DEPTH      = 32, 
    parameter WIN        = 15,
    parameter STRIDE     = 5
)(
    input  logic                     clk_i,
    input  logic                     rst_i,

    input  logic [DATA_WIDTH-1:0]    wr_data,
    input  logic                     wr_en,
    output logic                     full_o,

    output logic [DATA_WIDTH-1:0]    rd_data,
    input  logic                     rd_en,
    output logic                     empty_o
);

    localparam ADDR_W = $clog2(DEPTH);
    localparam MAX_READS = NUM_ROWS * STRIDE;

    logic [DATA_WIDTH-1:0] mem [0:DEPTH-1];

    logic [ADDR_W-1:0]      wr_ptr      ;
    logic [ADDR_W-1:0]      rd_ptr      ;
    logic [ADDR_W-1:0]      wr_base_ptr ;
    logic [ADDR_W-1:0]      rd_base_ptr ;
    logic [ADDR_W:0]        fifo_count  ;
    logic [$clog2(WIN)-1:0] win_cnt     ;
    logic [$clog2(WIN)-1:0] wr_win_cnt  ;

    logic [ADDR_W:0] data_available;
    logic [ADDR_W:0] write_available;

    logic [16-1:0] read_count;
    logic read_limit_reached;

    // Check if read limit is reached
    assign read_limit_reached = (read_count >= MAX_READS);

    // Write Logic - Circular Buffer
    always_ff @(posedge clk_i) begin
        if (rst_i) begin
            wr_ptr      <= '0;
            wr_base_ptr <= '0;
            wr_win_cnt  <= '0;
        end else begin
            if (wr_en && !full_o) begin
                mem[wr_ptr] <= wr_data;
                wr_ptr      <= (wr_ptr + 1'b1) % DEPTH;
                wr_win_cnt  <= wr_win_cnt + 1'b1;

                if (wr_win_cnt == WIN - 1) begin
                    wr_win_cnt    <= '0;
                    wr_base_ptr   <= (wr_base_ptr + 15) % DEPTH;
                end
            end
        end
    end

    // Read Logic - Sliding Window
    always_ff @(posedge clk_i) begin
        if (rst_i) begin
            rd_ptr      <= '0;
            rd_base_ptr <= '0;
            win_cnt     <= '0;
            read_count  <= '0;
        end else if (rd_en && !empty_o && !read_limit_reached) begin
            rd_ptr     <= (rd_ptr + 1'b1) % DEPTH;
            win_cnt    <= win_cnt + 1'b1;
            read_count <= read_count + 1;

            if (win_cnt == WIN - 1) begin
                win_cnt     <= '0;
                rd_base_ptr <= (rd_base_ptr + STRIDE) % DEPTH;
                rd_ptr      <= (rd_base_ptr + STRIDE) % DEPTH;
            end
        end
    end

    assign rd_data = mem[rd_ptr];

    // Empty condition logic based on the gap between pointers, as requested.
    always_comb begin
        if (rst_i) begin
            data_available  = '0;
            write_available = DEPTH;
        end else begin
            if (wr_ptr == rd_base_ptr) begin
                data_available  = full_o ? DEPTH : 0;
            end else if (wr_ptr > rd_base_ptr) begin
                data_available  = wr_ptr - rd_base_ptr;
            end else begin
                data_available  = DEPTH + wr_ptr - rd_base_ptr;
            end
            write_available = DEPTH - data_available;
        end
    end

    assign empty_o         = (data_available < WIN) || read_limit_reached;
    assign full_o          = (write_available < WIN);

endmodule
