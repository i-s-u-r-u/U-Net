`timescale 1ns/1ps

module relu #(
    parameter int NUM_ELEMENTS = 32,
    parameter int DATA_WIDTH   = 16,
    parameter int SEGMENTS     = 5,
    parameter int THRESHOLD    = 32767
)(
    input  logic                     clk_i,
    input  logic                     rst_i,
    // input image
    input  logic [NUM_ELEMENTS*DATA_WIDTH-1:0] in_vec_i,
    input  logic                              in_vec_valid_i,
    output logic                              in_vec_rready_o,
    // output image
    output logic [NUM_ELEMENTS*DATA_WIDTH-1:0] out_vec_o,
    output logic                              out_vec_valid_o,
    input  logic                              out_vec_wready_i
);

    //--------------------------------------------------------------------
    // Internal signals
    //--------------------------------------------------------------------
    logic [DATA_WIDTH-1:0] in_vec [NUM_ELEMENTS];
    logic [DATA_WIDTH-1:0] relu_stage [NUM_ELEMENTS];
    logic [DATA_WIDTH-1:0] out_vec [SEGMENTS][NUM_ELEMENTS];

    logic                  relu_result_valid;
    int                    seg_idx;
    int                    ic_1, ic_2;

    // Pipeline enable: only advance when output is ready or not valid yet
    logic pipeline_enable;
    assign pipeline_enable = out_vec_wready_i;

    //--------------------------------------------------------------------
    // Ready signal (always ready in this design)
    //--------------------------------------------------------------------
    assign in_vec_rready_o = pipeline_enable;

    //--------------------------------------------------------------------
    // Unpack input vector (bit slicing)
    //--------------------------------------------------------------------
    always_comb begin
        for (int i = 0; i < NUM_ELEMENTS; i++) begin
            in_vec[i] = in_vec_i[(i+1)*DATA_WIDTH-1 -: DATA_WIDTH];
        end
    end

    //--------------------------------------------------------------------
    // ReLU operation
    //--------------------------------------------------------------------
    always_comb begin
        for (int i = 0; i < NUM_ELEMENTS; i++) begin
            relu_stage[i] = (in_vec[i] > THRESHOLD) ? in_vec[i] : '0;
        end
    end

    //--------------------------------------------------------------------
    // Sequential stage to store results
    //--------------------------------------------------------------------
    always_ff @(posedge clk_i) begin
        if (rst_i) begin
            relu_result_valid <= 1'b0;
            seg_idx <= 0;
        end else begin
            if (in_vec_valid_i && pipeline_enable) begin
                for (int j = 0; j < NUM_ELEMENTS; j++)
                    out_vec[seg_idx][j] <= relu_stage[j];

                if (seg_idx == SEGMENTS-1)
                    seg_idx <= 0;
                else
                    seg_idx <= seg_idx + 1;

                relu_result_valid <= 1'b1;
            end 
            else if (pipeline_enable) begin
                relu_result_valid <= 1'b0;
            end
        end
    end

    //--------------------------------------------------------------------
    // Pack output vector (bit slicing)
    //--------------------------------------------------------------------
    always_comb begin
        for (int i = 0; i < NUM_ELEMENTS; i++) begin
            out_vec_o[(i+1)*DATA_WIDTH-1 -: DATA_WIDTH] = out_vec[(seg_idx==0)?(SEGMENTS-1):(seg_idx-1)][i];
        end
    end

    assign out_vec_valid_o = relu_result_valid;

endmodule
