// ************************************************************************************************************************
//
// Copyright(C) 2025 ACCELR
// All rights reserved.
//
// THIS IS UNPUBLISHED PROPRIETARY SOURCE CODE OF
// ACCELER LOGIC (PVT) LTD, SRI LANKA.
//
// This copy of the Source Code is intended for ACCELR's internal use only and is
// intended for view by persons duly authorized by the management of ACCELR. No
// part of this file may be reproduced or distributed in any form or by any
// means without the written approval of the Management of ACCELR.
//
// ACCELR, Sri Lanka            https://accelr.lk
// No 175/95, John Rodrigo Mw,  info@accelr.net
// Katubedda, Sri Lanka         +94 77 3166850
//
// ************************************************************************************************************************
//
// PROJECT      :   ML hardware component library development Project
// PRODUCT      :   dsp_unit
// FILE         :   dsp_unit.sv
// AUTHOR       :   Upul Ekanayaka
// DESCRIPTION  :   Multicycle dsp_unit mimicing module
//
// ************************************************************************************************************************
//
// REVISIONS:
//
//  Date           Developer               Description
//  -----------    --------------------    -----------
//  04-APR-2025    Upul Ekanayaka          Creation
//
//*************************************************************************************************************************
`timescale 1ns/1ps

module dsp_unit(
    // System signals
    clk_i,
    rst_i,
    // Input interface
    in_valid,
    in_ready,
    in_a,
    in_b,
    // Output interface
    out_valid,
    out_ready,
    out_c
);

//--------------------------------------------------------------------------------------------------------------------
// parameter definitions
//--------------------------------------------------------------------------------------------------------------------
parameter DATA_WIDTH        = 16;
parameter LATENCY      = 4;
parameter string OP_TYPE    = "MUL";

//---------------------------------------------------------------------------------------------------------------------
// I/O signals
//---------------------------------------------------------------------------------------------------------------------
input  logic                  clk_i;
input  logic                  rst_i;

// Input interface
input  logic                  in_valid;
output logic                  in_ready;
input  logic [DATA_WIDTH-1:0] in_a;
input  logic [DATA_WIDTH-1:0] in_b;

// Output interface
output logic                  out_valid;
input  logic                  out_ready;
output logic [DATA_WIDTH-1:0] out_c;

//---------------------------------------------------------------------------------------------------------------------
// Internal signals
//---------------------------------------------------------------------------------------------------------------------
logic [$clog2(LATENCY+1)-1:0]  latency_cnt;
logic                               busy;
logic [DATA_WIDTH-1:0]              result;
logic [DATA_WIDTH-1:0]              result_r;

//---------------------------------------------------------------------------------------------------------------------
// Implementation
//---------------------------------------------------------------------------------------------------------------------
assign in_ready  = ~busy & ~in_valid;
assign out_valid = busy && (latency_cnt == LATENCY);
assign out_c     = result_r;

always_comb begin
    unique case (OP_TYPE)
        "MUL": result = in_a * in_b;
        "ADD": result = in_a + in_b;
        default: result = '0;
    endcase
end

always_ff @(posedge clk_i) begin
    if (rst_i) begin
        latency_cnt <= 0;
        busy        <= 0;
        result_r    <= 0;
    end else begin
        if (in_valid & ~busy) begin
            result_r    <= result;
            latency_cnt <= 1;
            busy        <= 1;
        end else if (busy) begin
            if (latency_cnt < LATENCY)
                latency_cnt <= latency_cnt + 1;
            else if (out_valid && out_ready) begin
                busy        <= 0;
                latency_cnt <= 0;
            end
        end
    end
end

endmodule
