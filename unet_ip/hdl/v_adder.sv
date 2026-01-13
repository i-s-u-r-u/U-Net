`timescale 1ns/1ps

module v_adder #(
    parameter int NUM_ELEMENTS = 32,
    parameter int DATA_WIDTH   = 16
)(
    input  logic                     clk_i,
    input  logic                     rst_i,
    // input image from Relu module
    input  logic [NUM_ELEMENTS*DATA_WIDTH-1:0]    in_vec_A_i,
    input  logic                     in_vec_A_valid_i,
    output logic                     in_vec_rready_o,
    // input image from memory
    input  logic [NUM_ELEMENTS*DATA_WIDTH-1:0]    in_vec_B_i,
    input  logic                     in_vec_B_valid_i,
    // output image
    output logic [NUM_ELEMENTS*DATA_WIDTH-1:0]    out_vec_o,
    output logic                     out_vec_valid_o,
    input  logic                     out_vec_wready_i
);

    //--------------------------------------------------------------------
    // Internal signals
    //--------------------------------------------------------------------
    logic [NUM_ELEMENTS*DATA_WIDTH-1:0] vector_result;

    logic [NUM_ELEMENTS*DATA_WIDTH-1:0] data_in_A;
    logic                               data_in_A_valid;
    logic [NUM_ELEMENTS*DATA_WIDTH-1:0] data_out;
    logic                               data_valid;

    logic                               in_valid;

    //--------------------------------------------------------------------
    // Ready signal (only ready when downstream is ready)
    //--------------------------------------------------------------------
    logic pipeline_enable;
    assign pipeline_enable = out_vec_wready_i;

    assign in_valid = in_vec_A_valid_i && in_vec_B_valid_i;

    assign in_vec_rready_o = in_valid && pipeline_enable;

    //--------------------------------------------------------------------
    // Vector Addition
    //--------------------------------------------------------------------
    always_comb begin
        for (int i = 0; i < NUM_ELEMENTS; i++) begin
            vector_result[i*DATA_WIDTH+:DATA_WIDTH] = in_vec_A_i[DATA_WIDTH*i+:DATA_WIDTH] + in_vec_B_i[DATA_WIDTH*i+:DATA_WIDTH];
        end
    end

    assign out_vec_o         = data_out;
    assign out_vec_valid_o   = data_valid;

    //--------------------------------------------------------------------
    // Sequential stage to store results with proper back pressure handling
    //--------------------------------------------------------------------
    always_ff @(posedge clk_i) begin
        if (rst_i) begin
            data_valid <= 0;
        end else begin
            // Only process when both input is valid AND output is ready
            if (in_valid && pipeline_enable) begin
                data_out         <= vector_result;
                data_valid       <= 1;
            end else if (pipeline_enable) begin
                data_valid       <= 0;
            end 
        end
    end

endmodule
