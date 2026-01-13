module unet_control_fsm (
    input logic         clk             ,
    input logic         rst_n           ,
    input logic         start_processing,
    
    // Hardware Unit Status
    input logic         conv3x3_done    ,
    input logic         reorder_done    ,
    input logic         maxpool_done    ,
    input logic         crop_merge_done ,
    input logic         upsample_done   ,
    input logic         conv1x1_done    ,

    // Hardware Unit Control
    output logic        conv3x3_start   ,
    output logic        reorder_start   ,
    output logic        maxpool_start   ,
    output logic        crop_merge_start,
    output logic        upsample_start  ,
    output logic        conv1x1_start   ,

    // Configuration Bus
    output logic [31:0] cfg_num_kernels ,
    output logic [31:0] cfg_ker_vec     ,
    output logic [31:0] cfg_ker_size    ,
    output logic [31:0] cfg_in_vec      ,
    output logic [31:0] cfg_in_size     ,
    output logic [31:0] cfg_out_vec     ,
    output logic [31:0] cfg_out_size    ,

    output logic [5:0]  cfg_crop_x,
    output logic [5:0]  cfg_crop_y,
    output logic [5:0]  cfg_crop_w,
    output logic [5:0]  cfg_crop_h,

    // Output
    output logic        done            
);

    // =========================================================================
    // STATE DEFINITIONS
    // =========================================================================
    
    typedef enum logic [5:0] {
        IDLE,
        
        // --- Encoder Stage 01 ---
        ST_DOWN_L1_CONV_A   ,
        ST_DOWN_L1_REORDER  ,
        ST_DOWN_L1_CONV_B   ,
        ST_DOWN_L1_POOL     ,

        // --- Encoder Stage 02 ---
        ST_DOWN_L2_REORDER_A,
        ST_DOWN_L2_CONV_A   ,
        ST_DOWN_L2_REORDER_B,
        ST_DOWN_L2_CONV_B   ,
        ST_DOWN_L2_POOL     ,

        // --- Bottleneck ---
        ST_BOT_REORDER_A    ,
        ST_BOT_CONV_A       ,
        ST_BOT_REORDER_B    ,
        ST_BOT_CONV_B       ,

        // --- Upsample 02---
        ST_UP_L2_SAMPLING   ,

        // --- Crop & Merge ---
        ST_UP_L2_CROP_MERGE ,

        // --- Decoder Stage 02 ---
        ST_UP_L2_REORDER_A  ,
        ST_UP_L2_CONV_A     ,
        ST_UP_L2_REORDER_B  ,
        ST_UP_L2_CONV_B     ,

        // --- Upsample 01---
        ST_UP_L1_SAMPLING   ,
        
        // --- Crop & Merge ---
        ST_UP_L1_CROP_MERGE ,

        // --- Decoder Stage 01 ---
        ST_UP_L1_REORDER_A  ,
        ST_UP_L1_CONV_A     ,
        ST_UP_L1_REORDER_B  ,
        ST_UP_L1_CONV_B     ,
        ST_UP_L1_REORDER_C  ,
        ST_UP_L1_CONV_C     ,
        
        // --- Generic Tiling Sub-States (MODIFIED) ---
        ST_EXEC_START, // State to generate the 1-cycle Start Pulse
        ST_EXEC_WAIT,  // State to wait for Hardware Done
        
        DONE
    } state_t;

    state_t current_state, next_state;
    state_t return_state_reg, return_state_next;

    // Tiling Counter
    logic [2:0] tile_counter; 
    logic       tile_counter_inc;
    logic       tile_counter_rst;

    // =========================================================================
    // SEQUENTIAL LOGIC
    // =========================================================================
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            current_state    <= IDLE;
            return_state_reg <= IDLE;
            tile_counter     <= '0;
        end else begin
            current_state    <= next_state;
            return_state_reg <= return_state_next;
            
            if (tile_counter_rst)
                tile_counter <= '0;
            else if (tile_counter_inc)
                tile_counter <= tile_counter + 1;
        end
    end

    // =========================================================================
    // NEXT STATE LOGIC
    // =========================================================================
    always_comb begin
        // Defaults
        next_state        = current_state;
        return_state_next = return_state_reg;
        tile_counter_inc  = 1'b0;
        tile_counter_rst  = 1'b0;

        case (current_state)
            IDLE: begin
                if (start_processing) next_state = ST_DOWN_L1_CONV_A;
            end

            // -----------------------------------------------------------------
            // MAIN FSM FLOW
            // -----------------------------------------------------------------
            // Note: Changed target state from ST_EXEC_TILED_OP to ST_EXEC_START
            
            ST_DOWN_L1_CONV_A: begin
                tile_counter_rst  = 1'b1;
                return_state_next = ST_DOWN_L1_REORDER;
                next_state        = ST_EXEC_START; 
            end

            ST_DOWN_L1_REORDER: begin
                tile_counter_rst  = 1'b1;
                return_state_next = ST_DOWN_L1_CONV_B;
                next_state        = ST_EXEC_START;
            end

            ST_DOWN_L1_CONV_B: begin
                tile_counter_rst  = 1'b1;
                return_state_next = ST_DOWN_L1_POOL;
                next_state        = ST_EXEC_START;
            end

            ST_DOWN_L1_POOL: begin
                tile_counter_rst  = 1'b1;
                return_state_next = ST_DOWN_L2_REORDER_A;
                next_state        = ST_EXEC_START;
            end

            ST_DOWN_L2_REORDER_A: begin
                tile_counter_rst  = 1'b1;
                return_state_next = ST_DOWN_L2_CONV_A;
                next_state        = ST_EXEC_START;
            end

            ST_DOWN_L2_CONV_A: begin
                tile_counter_rst  = 1'b1;
                return_state_next = ST_DOWN_L2_REORDER_B;
                next_state        = ST_EXEC_START;
            end

            ST_DOWN_L2_REORDER_B: begin
                tile_counter_rst  = 1'b1;
                return_state_next = ST_DOWN_L2_CONV_B;
                next_state        = ST_EXEC_START;
            end

            ST_DOWN_L2_CONV_B: begin
                tile_counter_rst  = 1'b1;
                return_state_next = ST_DOWN_L2_POOL;
                next_state        = ST_EXEC_START;
            end

            ST_DOWN_L2_POOL: begin
                tile_counter_rst  = 1'b1;
                return_state_next = ST_BOT_REORDER_A;
                next_state        = ST_EXEC_START;
            end

            ST_BOT_REORDER_A: begin
                tile_counter_rst  = 1'b1;
                return_state_next = ST_BOT_CONV_A;
                next_state        = ST_EXEC_START;
            end

            ST_BOT_CONV_A: begin
                tile_counter_rst  = 1'b1;
                return_state_next = ST_BOT_REORDER_B;
                next_state        = ST_EXEC_START;
            end

            ST_BOT_REORDER_B: begin
                tile_counter_rst  = 1'b1;
                return_state_next = ST_BOT_CONV_B;
                next_state        = ST_EXEC_START;
            end

            ST_BOT_CONV_B: begin
                tile_counter_rst  = 1'b1;
                return_state_next = ST_UP_L2_SAMPLING;
                next_state        = ST_EXEC_START;
            end

            ST_UP_L2_SAMPLING: begin
                tile_counter_rst  = 1'b1;
                return_state_next = ST_UP_L2_CROP_MERGE;
                next_state        = ST_EXEC_START;
            end

            ST_UP_L2_CROP_MERGE: begin
                tile_counter_rst  = 1'b1;
                return_state_next = ST_UP_L2_REORDER_A;
                next_state        = ST_EXEC_START;
            end

            ST_UP_L2_REORDER_A: begin
                tile_counter_rst  = 1'b1;
                return_state_next = ST_UP_L2_CONV_A;
                next_state        = ST_EXEC_START;
            end

            ST_UP_L2_CONV_A: begin
                tile_counter_rst  = 1'b1;
                return_state_next = ST_UP_L2_REORDER_B;
                next_state        = ST_EXEC_START;
            end

            ST_UP_L2_REORDER_B: begin
                tile_counter_rst  = 1'b1;
                return_state_next = ST_UP_L2_CONV_B;
                next_state        = ST_EXEC_START;
            end

            ST_UP_L2_CONV_B: begin
                tile_counter_rst  = 1'b1;
                return_state_next = ST_UP_L1_SAMPLING;
                next_state        = ST_EXEC_START;
            end

            ST_UP_L1_SAMPLING: begin
                tile_counter_rst  = 1'b1;
                return_state_next = ST_UP_L1_CROP_MERGE;
                next_state        = ST_EXEC_START;
            end

            ST_UP_L1_CROP_MERGE: begin
                tile_counter_rst  = 1'b1;
                return_state_next = ST_UP_L1_REORDER_A;
                next_state        = ST_EXEC_START;
            end

            ST_UP_L1_REORDER_A: begin
                tile_counter_rst  = 1'b1;
                return_state_next = ST_UP_L1_CONV_A;
                next_state        = ST_EXEC_START;
            end

            ST_UP_L1_CONV_A: begin
                tile_counter_rst  = 1'b1;
                return_state_next = ST_UP_L1_REORDER_B;
                next_state        = ST_EXEC_START;
            end

            ST_UP_L1_REORDER_B: begin
                tile_counter_rst  = 1'b1;
                return_state_next = ST_UP_L1_CONV_B;
                next_state        = ST_EXEC_START;
            end

            ST_UP_L1_CONV_B: begin
                tile_counter_rst  = 1'b1;
                return_state_next = ST_UP_L1_REORDER_C;
                next_state        = ST_EXEC_START;
            end

            ST_UP_L1_REORDER_C: begin
                tile_counter_rst  = 1'b1;
                return_state_next = ST_UP_L1_CONV_C;
                next_state        = ST_EXEC_START;
            end

            ST_UP_L1_CONV_C: begin
                tile_counter_rst  = 1'b1;
                return_state_next = DONE;
                next_state        = ST_EXEC_START;
            end

            // -----------------------------------------------------------------
            // SUB-FSM: PULSE GENERATION & WAIT (MODIFIED)
            // -----------------------------------------------------------------
            
            // 1. Generate Pulse: Stay here for exactly 1 cycle
            ST_EXEC_START: begin
                next_state = ST_EXEC_WAIT;
            end

            // 2. Wait for Done: Stay here until HW is finished
            ST_EXEC_WAIT: begin
                if (conv3x3_done || reorder_done || maxpool_done || crop_merge_done || upsample_done || conv1x1_done) begin
                    if (tile_counter == 3) begin
                        // All 4 tiles done? Return to main flow
                        next_state       = return_state_reg; 
                        tile_counter_rst = 1'b1; 
                    end else begin
                        // More tiles? Increment and PULSE again
                        tile_counter_inc = 1'b1;
                        next_state       = ST_EXEC_START; // Go back to pulse state
                    end
                end
            end

            DONE: begin
                // Example: Auto-reset to IDLE
                next_state = IDLE;
            end
            
            default: next_state = IDLE;
        endcase
    end

    // =========================================================================
    // OUTPUT / CONFIGURATION LOGIC
    // =========================================================================
    always_comb begin    
        // Default Outputs
        conv3x3_start       = 1'b0;
        reorder_start       = 1'b0;
        maxpool_start       = 1'b0;
        done                = 1'b0;
        
        cfg_num_kernels     = 32'b0;
        cfg_ker_vec         = 32'b0;
        cfg_ker_size        = 32'b0;
        cfg_in_vec          = 32'b0;
        cfg_in_size         = 32'b0;
        cfg_out_vec         = 32'b0;
        cfg_out_size        = 32'b0;

        cfg_crop_x          = 6'b0;
        cfg_crop_y          = 6'b0;
        cfg_crop_w          = 6'b0;
        cfg_crop_h          = 6'b0;

        case (current_state)

            // Merge logic for both Start and Wait states to keep Configs stable
            ST_EXEC_START, ST_EXEC_WAIT: begin
                
                // ---------------------------------------------------------
                // START PULSE LOGIC (Only active in ST_EXEC_START)
                // ---------------------------------------------------------
                if (current_state == ST_EXEC_START) begin
                    if (return_state_reg == ST_DOWN_L1_REORDER || return_state_reg == ST_DOWN_L1_POOL ||
                        return_state_reg == ST_DOWN_L2_REORDER_A || return_state_reg == ST_DOWN_L2_POOL ||
                        return_state_reg == ST_BOT_REORDER_A     || return_state_reg == ST_BOT_REORDER_B ||
                        return_state_reg == ST_UP_L2_CROP_MERGE   || return_state_reg == ST_UP_L2_REORDER_A ||
                        return_state_reg == ST_UP_L1_CROP_MERGE   || return_state_reg == ST_UP_L1_REORDER_A) 
                        conv3x3_start = 1'b1;
                    else if (return_state_reg == ST_DOWN_L1_CONV_B || return_state_reg == ST_DOWN_L2_CONV_A ||
                             return_state_reg == ST_DOWN_L2_CONV_B || return_state_reg == ST_BOT_CONV_A     ||
                             return_state_reg == ST_BOT_CONV_B     ||  return_state_reg == ST_UP_L2_CONV_A   ||
                             return_state_reg == ST_UP_L2_CONV_B   || return_state_reg == ST_UP_L1_CONV_A   ||
                             return_state_reg == ST_UP_L1_CONV_B   || return_state_reg == ST_UP_L1_CONV_C)
                        reorder_start = 1'b1; // Assuming you have a reorder_start signal
                    else if (return_state_reg == ST_DOWN_L2_REORDER_A || return_state_reg == ST_BOT_REORDER_A) 
                        maxpool_start = 1'b1;
                    else if (return_state_reg == ST_UP_L2_CROP_MERGE || return_state_reg == ST_UP_L1_CROP_MERGE)
                        upsample_start = 1'b1;
                    else if (return_state_reg == ST_UP_L2_REORDER_A || return_state_reg == ST_UP_L1_REORDER_A)
                        crop_merge_start = 1'b1;
                    else if (return_state_reg == DONE)
                        conv1x1_start = 1'b1;
                end

                // ---------------------------------------------------------
                //                Encoder Stage 01
                // ---------------------------------------------------------
                if (return_state_reg == ST_DOWN_L1_REORDER) begin // x
                    // L1_CONV_A Configs
                    cfg_num_kernels     = 64;
                    cfg_ker_vec         = 32'h8000_0000;
                    cfg_ker_size        = 32'd2048;
                    cfg_in_size         = 32'd29760;
                    cfg_out_size        = 32'd9920;
                    case (tile_counter)
                        0: begin cfg_in_vec = 32'h8000_1000; cfg_out_vec = 32'h8002_1000; end
                        1: begin cfg_in_vec = 32'h8000_9000; cfg_out_vec = 32'h8002_4000; end
                        2: begin cfg_in_vec = 32'h8001_1000; cfg_out_vec = 32'h8002_7000; end
                        3: begin cfg_in_vec = 32'h8001_9000; cfg_out_vec = 32'h8002_A000; end
                        default:;
                    endcase

                end else if (return_state_reg == ST_DOWN_L1_CONV_B) begin // x
                    // L1_REORDER Configs
                    cfg_in_size         = 32'd9920;
                    cfg_out_size        = 32'd29760;
                    case (tile_counter)
                        0: begin cfg_in_vec = 32'h8002_1000; cfg_out_vec = 32'h8002_D000; end
                        1: begin cfg_in_vec = 32'h8002_4000; cfg_out_vec = 32'h8003_5000; end
                        2: begin cfg_in_vec = 32'h8002_7000; cfg_out_vec = 32'h8003_D000; end
                        3: begin cfg_in_vec = 32'h8002_A000; cfg_out_vec = 32'h8004_5000; end
                        default:;
                    endcase

                end else if (return_state_reg == ST_DOWN_L1_POOL) begin // x
                    // L1_CONV_B Configs
                    cfg_num_kernels     = 64;
                    cfg_ker_vec         = 32'h8004_D000;
                    cfg_ker_size        = 32'd2048;
                    cfg_in_size         = 32'd29760;
                    cfg_out_size        = 32'd9920;
                    case (tile_counter)
                        0: begin cfg_in_vec = 32'h8002_D000; cfg_out_vec = 32'h8004_E000; end
                        1: begin cfg_in_vec = 32'h8003_5000; cfg_out_vec = 32'h8005_1000; end
                        2: begin cfg_in_vec = 32'h8003_D000; cfg_out_vec = 32'h8005_4000; end
                        3: begin cfg_in_vec = 32'h8004_5000; cfg_out_vec = 32'h8005_7000; end
                        default:;
                    endcase

                end else if (return_state_reg == ST_DOWN_L2_REORDER_A) begin // x
                    // L1_POOL Configs
                    cfg_in_size         = 32'd9920;
                    cfg_out_size        = 32'd9920;
                    case (tile_counter)
                        0: begin cfg_in_vec = 32'h8004_E000; cfg_out_vec = 32'h8005_A000; end
                        1: begin cfg_in_vec = 32'h8005_1000; cfg_out_vec = 32'h8005_D000; end
                        2: begin cfg_in_vec = 32'h8005_4000; cfg_out_vec = 32'h8006_0000; end
                        3: begin cfg_in_vec = 32'h8005_7000; cfg_out_vec = 32'h8006_3000; end
                        default:;
                    endcase

                // ---------------------------------------------------------
                //                Encoder Stage 02
                // ---------------------------------------------------------

                end else if (return_state_reg == ST_DOWN_L2_CONV_A) begin // x
                    // L2_REORDER_A Configs
                    cfg_in_size         = 32'd4960;
                    cfg_out_size        = 32'd9920;
                    case (tile_counter)
                        0: begin cfg_in_vec = 32'h8007_3000; cfg_out_vec = 32'h8009_3000; end
                        1: begin cfg_in_vec = 32'h8007_B000; cfg_out_vec = 32'h8009_B000; end
                        2: begin cfg_in_vec = 32'h8008_3000; cfg_out_vec = 32'h800A_3000; end
                        3: begin cfg_in_vec = 32'h8008_B000; cfg_out_vec = 32'h800A_B000; end
                        default:;
                    endcase
                end else if (return_state_reg == ST_DOWN_L2_REORDER_B) begin // x
                    // L2_CONV_A Configs
                    cfg_num_kernels     = 128;
                    cfg_ker_vec         = 32'h8006_3000;
                    cfg_ker_size        = 32'd8192;
                    cfg_in_size         = 32'd9920;
                    cfg_out_size        = 32'd4960;
                    case (tile_counter)
                        0: begin cfg_in_vec = 32'h8005_A000; cfg_out_vec = 32'h8007_3000; end
                        1: begin cfg_in_vec = 32'h8005_D000; cfg_out_vec = 32'h8007_B000; end
                        2: begin cfg_in_vec = 32'h8006_0000; cfg_out_vec = 32'h8008_3000; end
                        3: begin cfg_in_vec = 32'h8006_3000; cfg_out_vec = 32'h8008_B000; end
                        default:;
                    endcase
                end else if (return_state_reg == ST_DOWN_L2_CONV_B) begin // x
                    // L2_REORDER Configs
                    cfg_in_size         = 32'd4960;
                    cfg_out_size        = 32'd9920;
                    case (tile_counter)
                        0: begin cfg_in_vec = 32'h8007_3000; cfg_out_vec = 32'h8009_3000; end
                        1: begin cfg_in_vec = 32'h8007_B000; cfg_out_vec = 32'h8009_B000; end
                        2: begin cfg_in_vec = 32'h8008_3000; cfg_out_vec = 32'h800A_3000; end
                        3: begin cfg_in_vec = 32'h8008_B000; cfg_out_vec = 32'h800A_B000; end
                        default:;
                    endcase
                end else if (return_state_reg == ST_DOWN_L2_POOL) begin // x
                    // L2_CONV_B Configs
                    cfg_num_kernels     = 128;
                    cfg_ker_vec         = 32'h800A_B000;
                    cfg_ker_size        = 32'd8192;
                    cfg_in_size         = 32'd9920;
                    cfg_out_size        = 32'd4960;
                    case (tile_counter)
                        0: begin cfg_in_vec = 32'h8009_3000; cfg_out_vec = 32'h800B_3000; end
                        1: begin cfg_in_vec = 32'h8009_B000; cfg_out_vec = 32'h800B_B000; end
                        2: begin cfg_in_vec = 32'h800A_3000; cfg_out_vec = 32'h800C_3000; end
                        3: begin cfg_in_vec = 32'h800A_B000; cfg_out_vec = 32'h800C_B000; end
                        default:;
                    endcase
                end else if (return_state_reg == ST_BOT_REORDER_A) begin // x
                    // L2_POOL Configs
                    cfg_in_size         = 32'd9920;
                    cfg_out_size        = 32'd9920;
                    case (tile_counter)
                        0: begin cfg_in_vec = 32'h8004_E000; cfg_out_vec = 32'h8005_A000; end
                        1: begin cfg_in_vec = 32'h8005_1000; cfg_out_vec = 32'h8005_D000; end
                        2: begin cfg_in_vec = 32'h8005_4000; cfg_out_vec = 32'h8006_0000; end
                        3: begin cfg_in_vec = 32'h8005_7000; cfg_out_vec = 32'h8006_3000; end
                        default:;
                    endcase
                // ---------------------------------------------------------
                //                Bottleneck
                // ---------------------------------------------------------
                end else if (return_state_reg == ST_BOT_CONV_A) begin
                    // Bottleneck_REORDER Configs
                    cfg_in_size         = 32'd4960;
                    cfg_out_size        = 32'd2480;
                    case (tile_counter)
                        0: begin cfg_in_vec = 32'h801B_7000; cfg_out_vec = 32'h801E_3000; end
                        1: begin cfg_in_vec = 32'h801C_7000; cfg_out_vec = 32'h801E_F000; end
                        2: begin cfg_in_vec = 32'h801D_7000; cfg_out_vec = 32'h801F_B000; end
                        3: begin cfg_in_vec = 32'h801E_7000; cfg_out_vec = 32'h8020_7000; end
                        default:;
                    endcase
                end else if (return_state_reg == ST_BOT_REORDER_B) begin
                    // Bottleneck_CONV_A Configs
                    cfg_num_kernels     = 512;
                    cfg_ker_vec         = 32'h8020_7000;
                    cfg_ker_size        = 32'd131072;
                    cfg_in_size         = 32'd2480;
                    cfg_out_size        = 32'd1240;
                    case (tile_counter)
                        0: begin cfg_in_vec = 32'h801E_3000; cfg_out_vec = 32'h8023_3000; end
                        1: begin cfg_in_vec = 32'h801E_F000; cfg_out_vec = 32'h8024_3000; end
                        2: begin cfg_in_vec = 32'h801F_B000; cfg_out_vec = 32'h8025_3000; end
                        3: begin cfg_in_vec = 32'h8020_7000; cfg_out_vec = 32'h8026_3000; end
                        default:;
                    endcase
                end else if (return_state_reg == ST_BOT_CONV_B) begin
                    // Bottleneck_REORDER Configs
                    cfg_in_size         = 32'd1240;
                    cfg_out_size        = 32'd2480;
                    case (tile_counter)
                        0: begin cfg_in_vec = 32'h8023_3000; cfg_out_vec = 32'h8027_3000; end
                        1: begin cfg_in_vec = 32'h8024_3000; cfg_out_vec = 32'h8028_3000; end
                        2: begin cfg_in_vec = 32'h8025_3000; cfg_out_vec = 32'h8029_3000; end
                        3: begin cfg_in_vec = 32'h8026_3000; cfg_out_vec = 32'h802A_3000; end
                        default:;
                    endcase
                end else if (return_state_reg == ST_UP_L2_SAMPLING) begin
                    // Bottleneck_CONV_B Configs
                    cfg_num_kernels     = 512;
                    cfg_ker_vec         = 32'h802A_3000;
                    cfg_ker_size        = 32'd131072;
                    cfg_in_size         = 32'd2480;
                    cfg_out_size        = 32'd1240;
                    case (tile_counter)
                        0: begin cfg_in_vec = 32'h8027_3000; cfg_out_vec = 32'h802D_3000; end
                        1: begin cfg_in_vec = 32'h8028_3000; cfg_out_vec = 32'h802E_3000; end
                        2: begin cfg_in_vec = 32'h8029_3000; cfg_out_vec = 32'h802F_3000; end  
                        3: begin cfg_in_vec = 32'h802A_3000; cfg_out_vec = 32'h8030_3000; end
                        default:;
                    endcase
                // ---------------------------------------------------------
                //                Decoder Stage 02
                // ---------------------------------------------------------
                end else if (return_state_reg == ST_UP_L2_CROP_MERGE) begin
                    // Further Upsample and Crop/Merge Configs can be added here
                    // For simplicity, assuming fixed configs for these operations
                    cfg_in_size         = 32'd1240;
                    cfg_out_size        = 32'd2480;
                    case (tile_counter)
                        0: begin cfg_in_vec = 32'h807E_3000; cfg_out_vec = 32'h8082_3000; end
                        1: begin cfg_in_vec = 32'h807F_3000; cfg_out_vec = 32'h8083_3000; end
                        2: begin cfg_in_vec = 32'h8080_3000; cfg_out_vec = 32'h8084_3000; end
                        3: begin cfg_in_vec = 32'h8081_3000; cfg_out_vec = 32'h8085_3000; end
                        default:;
                    endcase
                end else if (return_state_reg == ST_UP_L2_REORDER_A) begin
                    cfg_in_size         = 32'd2480;
                    cfg_out_size        = 32'd2480;
                    case (tile_counter)
                        0: begin cfg_in_vec = 32'h8082_3000; cfg_out_vec = 32'h8086_3000; end
                        1: begin cfg_in_vec = 32'h8083_3000; cfg_out_vec = 32'h8087_3000; end
                        2: begin cfg_in_vec = 32'h8084_3000; cfg_out_vec = 32'h8088_3000; end
                        3: begin cfg_in_vec = 32'h8085_3000; cfg_out_vec = 32'h8089_3000; end
                        default:;
                    endcase
                end else if (return_state_reg == ST_UP_L2_CONV_A) begin
                    // Further Upsample and Crop/Merge Configs can be added here
                    // For simplicity, assuming fixed configs for these operations
                    cfg_in_size         = 32'd2480;
                    cfg_out_size        = 32'd4960;
                    case (tile_counter)
                        0: begin cfg_in_vec = 32'h8086_3000; cfg_out_vec = 32'h808A_3000; end
                        1: begin cfg_in_vec = 32'h8087_3000; cfg_out_vec = 32'h808B_3000; end
                        2: begin cfg_in_vec = 32'h8088_3000; cfg_out_vec = 32'h808C_3000; end
                        3: begin cfg_in_vec = 32'h8089_3000; cfg_out_vec = 32'h808D_3000; end
                        default:;
                    endcase
                end else if (return_state_reg == ST_UP_L2_REORDER_B) begin
                    // Further Upsample and Crop/Merge Configs can be added here
                    // For simplicity, assuming fixed configs for these operations
                    cfg_num_kernels     = 128;
                    cfg_ker_vec         = 32'h808D_3000;
                    cfg_ker_size        = 32'd8192;
                    cfg_in_size         = 32'd4960;
                    cfg_out_size        = 32'd9920;
                    case (tile_counter)
                        0: begin cfg_in_vec = 32'h808A_3000; cfg_out_vec = 32'h8091_3000; end
                        1: begin cfg_in_vec = 32'h808B_3000; cfg_out_vec = 32'h8092_3000; end
                        2: begin cfg_in_vec = 32'h808C_3000; cfg_out_vec = 32'h8093_3000; end
                        3: begin cfg_in_vec = 32'h808D_3000; cfg_out_vec = 32'h8094_3000; end
                        default:;
                    endcase
                end else if (return_state_reg == ST_UP_L2_CONV_B) begin
                    // Further Upsample and Crop/Merge Configs can be added here
                    // For simplicity, assuming fixed configs for these operations
                    cfg_in_size         = 32'd9920;
                    cfg_out_size        = 32'd4960;
                    case (tile_counter)
                        0: begin cfg_in_vec = 32'h8091_3000; cfg_out_vec = 32'h8095_3000; end
                        1: begin cfg_in_vec = 32'h8092_3000; cfg_out_vec = 32'h8096_3000; end
                        2: begin cfg_in_vec = 32'h8093_3000; cfg_out_vec = 32'h8097_3000; end
                        3: begin cfg_in_vec = 32'h8094_3000; cfg_out_vec = 32'h8098_3000; end
                        default:;
                    endcase
                end else if (return_state_reg == ST_UP_L1_SAMPLING) begin
                    // Further Upsample and Crop/Merge Configs can be added here
                    // For simplicity, assuming fixed configs for these operations
                    cfg_num_kernels     = 128;
                    cfg_ker_vec         = 32'h8098_3000;
                    cfg_ker_size        = 32'd8192;
                    cfg_in_size         = 32'd4960;
                    cfg_out_size        = 32'd9920;
                    case (tile_counter)
                        0: begin cfg_in_vec = 32'h8095_3000; cfg_out_vec = 32'h8099_3000; end
                        1: begin cfg_in_vec = 32'h8096_3000; cfg_out_vec = 32'h809A_3000; end
                        2: begin cfg_in_vec = 32'h8097_3000; cfg_out_vec = 32'h809B_3000; end
                        3: begin cfg_in_vec = 32'h8098_3000; cfg_out_vec = 32'h809C_3000; end
                        default:;
                    endcase
                // ---------------------------------------------------------
                //                Decoder Stage 01
                // ---------------------------------------------------------
                end else if (return_state_reg == ST_UP_L1_CROP_MERGE) begin
                    // Further Upsample and Crop/Merge Configs can be added here
                    // For simplicity, assuming fixed configs for these operations
                    cfg_in_size         = 32'd9920;
                    cfg_out_size        = 32'd19840;
                    case (tile_counter)
                        0: begin cfg_in_vec = 32'h809D_3000; cfg_out_vec = 32'h809E_3000; end
                        1: begin cfg_in_vec = 32'h809E_3000; cfg_out_vec = 32'h809F_3000; end
                        2: begin cfg_in_vec = 32'h809F_3000; cfg_out_vec = 32'h80A0_3000; end
                        3: begin cfg_in_vec = 32'h80A0_3000; cfg_out_vec = 32'h80A1_3000; end
                        default:;
                    endcase
                end else if (return_state_reg == ST_UP_L1_REORDER_A) begin
                    // Crop/Merge Configs
                    cfg_in_size         = 32'd19840;
                    cfg_out_size        = 32'd19840;
                    case (tile_counter)
                        0: begin cfg_in_vec = 32'h809E_3000; cfg_out_vec = 32'h80A2_3000; end
                        1: begin cfg_in_vec = 32'h809F_3000; cfg_out_vec = 32'h80A3_3000; end
                        2: begin cfg_in_vec = 32'h80A0_3000; cfg_out_vec = 32'h80A4_3000; end
                        3: begin cfg_in_vec = 32'h80A1_3000; cfg_out_vec = 32'h80A5_3000; end
                        default:;
                    endcase
                end else if (return_state_reg == ST_UP_L1_CONV_A) begin
                    // Further Upsample and Crop/Merge Configs can be added here
                    // For simplicity, assuming fixed configs for these operations
                    cfg_in_size         = 32'd19840;
                    cfg_out_size        = 32'd9920;
                    case (tile_counter)
                        0: begin cfg_in_vec = 32'h80A2_3000; cfg_out_vec = 32'h80A6_3000; end
                        1: begin cfg_in_vec = 32'h80A3_3000; cfg_out_vec = 32'h80A7_3000; end
                        2: begin cfg_in_vec = 32'h80A4_3000; cfg_out_vec = 32'h80A8_3000; end
                        3: begin cfg_in_vec = 32'h80A5_3000; cfg_out_vec = 32'h80A9_3000; end
                        default:;
                    endcase
                end else if (return_state_reg == ST_UP_L1_REORDER_B) begin
                    // Further Upsample and Crop/Merge Configs can be added here
                    // For simplicity, assuming fixed configs for these operations
                    cfg_num_kernels     = 64;
                    cfg_ker_vec         = 32'h80A9_3000;
                    cfg_ker_size        = 32'd2048;
                    cfg_in_size         = 32'd9920;
                    cfg_out_size        = 32'd19840;
                    case (tile_counter)
                        0: begin cfg_in_vec = 32'h80A6_3000; cfg_out_vec = 32'h80AE_3000; end
                        1: begin cfg_in_vec = 32'h80A7_3000; cfg_out_vec = 32'h80AF_3000; end
                        2: begin cfg_in_vec = 32'h80A8_3000; cfg_out_vec = 32'h80B0_3000; end
                        3: begin cfg_in_vec = 32'h80A9_3000; cfg_out_vec = 32'h80B1_3000; end
                        default:;
                    endcase
                end else if (return_state_reg == ST_UP_L1_CONV_B) begin
                    // Further Upsample and Crop/Merge Configs can be added here
                    // For simplicity, assuming fixed configs for these operations
                    cfg_in_size         = 32'd19840;
                    cfg_out_size        = 32'd9920;
                    case (tile_counter)
                        0: begin cfg_in_vec = 32'h80AE_3000; cfg_out_vec = 32'h80B2_3000; end
                        1: begin cfg_in_vec = 32'h80AF_3000; cfg_out_vec = 32'h80B3_3000; end
                        2: begin cfg_in_vec = 32'h80B0_3000; cfg_out_vec = 32'h80B4_3000; end
                        3: begin cfg_in_vec = 32'h80B1_3000; cfg_out_vec = 32'h80B5_3000; end
                        default:;
                    endcase
                end else if (return_state_reg == ST_UP_L1_REORDER_C) begin
                    // Further Upsample and Crop/Merge Configs can be added here
                    // For simplicity, assuming fixed configs for these operations
                    cfg_num_kernels     = 64;
                    cfg_ker_vec         = 32'h80B5_3000;
                    cfg_ker_size        = 32'd2048;
                    cfg_in_size         = 32'd9920;
                    cfg_out_size        = 32'd19840;
                    case (tile_counter)
                        0: begin cfg_in_vec = 32'h80B2_3000; cfg_out_vec = 32'h80B6_3000; end
                        1: begin cfg_in_vec = 32'h80B3_3000; cfg_out_vec = 32'h80B7_3000; end
                        2: begin cfg_in_vec = 32'h80B4_3000; cfg_out_vec = 32'h80B8_3000; end
                        3: begin cfg_in_vec = 32'h80B5_3000; cfg_out_vec = 32'h80B9_3000; end
                        default:;
                    endcase
                end else if (return_state_reg == ST_UP_L1_CONV_C) begin
                    // TOP_REORDER Configs
                    cfg_in_size         = 32'd19840;
                    cfg_out_size        = 32'd39424;
                    case (tile_counter)
                        0: begin cfg_in_vec = 32'h80B6_3000; cfg_out_vec = 32'h80BA_3000; end
                        1: begin cfg_in_vec = 32'h80B7_3000; cfg_out_vec = 32'h80BB_3000; end
                        2: begin cfg_in_vec = 32'h80B8_3000; cfg_out_vec = 32'h80BC_3000; end  
                        3: begin cfg_in_vec = 32'h80B9_3000; cfg_out_vec = 32'h80BD_3000; end
                        default:;
                    endcase
                end else if (return_state_reg == DONE) begin
                    // TOP_CONV Configs
                    cfg_num_kernels     = 3;
                    cfg_ker_vec         = 32'h80BD_3000;
                    cfg_ker_size        = 32'd24;
                    cfg_in_size         = 32'd39424;
                    cfg_out_size        = 32'd39424;
                    case (tile_counter)
                        0: begin cfg_in_vec = 32'h80BA_3000; cfg_out_vec = 32'h80BE_3000; end
                        1: begin cfg_in_vec = 32'h80BB_3000; cfg_out_vec = 32'h80BF_3000; end
                        2: begin cfg_in_vec = 32'h80BC_3000; cfg_out_vec = 32'h80C0_3000; end
                        3: begin cfg_in_vec = 32'h80BD_3000; cfg_out_vec = 32'h80C1_3000; end
                        default:;
                    endcase
                end
            end
            
            DONE: begin
               done = 1'b1;
            end
            
            default: ; 
        endcase
    end

endmodule