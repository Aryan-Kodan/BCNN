`timescale 1ns / 1ps

module BCNN_TOP #(
    parameter IMG_WIDTH       = 28,
    parameter IMG_HEIGHT      = 28,
    parameter KERNEL_SIZE     = 3,
    parameter PARALLEL_LANES  = 4,    // Process N pixels in parallel (2,4,8,16)
    parameter SUM_WIDTH       = 4,
    parameter THRESHOLD       = 5,
    parameter PIPELINE_LATENCY = 68   // Must match bcnn_ctrl
)(
    input  wire clk,
    input  wire reset,

    // Control interface (host)
    input  wire start,
    input  wire pixel_stream_valid,  // host-side valid for pixel data
    input  wire weight_ack,          // weight memory acknowledge

    // Parallel pixel input
    input  wire [PARALLEL_LANES-1:0] pixel_in,

    // Parallel binary output
    output wire [PARALLEL_LANES-1:0] pixel_out,
    output wire                       valid_out,

    // Status signals
    output wire        frame_done,
    output wire        busy,
    output wire [15:0] pixel_ctr,
    output wire [ 6:0] drain_ctr,
    output wire        weight_load_req
);

    // ── Internal wires from controller ──────────────────────────────────────
    wire ctrl_valid_in;

    // ── bcnn_ctrl instantiation ─────────────────────────────────────────────
    bcnn_ctrl #(
        .IMG_WIDTH        (IMG_WIDTH),
        .IMG_HEIGHT       (IMG_HEIGHT),
        .PIPELINE_LATENCY (PIPELINE_LATENCY)
    ) u_ctrl (
        .clk                (clk),
        .reset              (reset),
        .start              (start),
        .pixel_stream_valid (pixel_stream_valid),
        .weight_ack         (weight_ack),
        .pipeline_valid_out (CONV_LANES[0].activation_valid),
        .valid_in           (ctrl_valid_in),
        .weight_load_req    (weight_load_req),
        .pixel_ctr          (pixel_ctr),
        .drain_ctr          (drain_ctr),
        .frame_done         (frame_done),
        .busy               (busy)
    );

    // ── 4 parallel convolution lanes ────────────────────────────────────────
    genvar lane;
    generate
        for (lane = 0; lane < PARALLEL_LANES; lane = lane + 1) begin : CONV_LANES

            wire [SUM_WIDTH-1:0] conv_sum;
            wire                 conv_valid;
            reg                  activation_out;
            reg                  activation_valid;

            // Clock-gated convolution block
            bcnn_conv3x3_top_gated #(
                .IMG_WIDTH   (IMG_WIDTH),
                .IMG_HEIGHT  (IMG_HEIGHT),
                .KERNEL_SIZE (KERNEL_SIZE),
                .SUM_WIDTH   (SUM_WIDTH)
            ) conv_layer (
                .clk        (clk),
                .reset      (reset),
                .pixel_in   (pixel_in[lane]),
                .valid_in   (ctrl_valid_in),        // driven by bcnn_ctrl
                .weight_bits({KERNEL_SIZE*KERNEL_SIZE{1'b1}}), // real design: from weight mem
                .popcount   (conv_sum),
                .valid_out  (conv_valid)
            );

            // Threshold activation FF (1-cycle, uses ungated clk)
            always @(posedge clk) begin
                if (reset) begin
                    activation_out   <= 1'b0;
                    activation_valid <= 1'b0;
                end else begin
                    activation_valid <= conv_valid;
                    if (conv_valid)
                        activation_out <= (conv_sum >= THRESHOLD);
                end
            end

            assign pixel_out[lane] = activation_out;
        end
    endgenerate

    // valid_out taken from lane 0 (all lanes are synchronous — identical timing)
    assign valid_out = CONV_LANES[0].activation_valid;

endmodule

// =============================================================================
// CLOCK GATE CELL — Glitch-free (ASIC) / CE-mapped (FPGA)
// =============================================================================
module clock_gate (
    input  wire clk,
    input  wire enable,
    output wire clk_out
);

`ifdef ASIC_IMPLEMENTATION

    reg enable_latched;

    always @(clk or enable) begin
        if (!clk)
            enable_latched <= enable;
    end

    assign clk_out = clk & enable_latched;

`else
    assign clk_out = clk & enable;

`endif

endmodule


module bcnn_ctrl #(
    parameter IMG_WIDTH        = 28,
    parameter IMG_HEIGHT       = 28,
    parameter PIPELINE_LATENCY = 68   // line_buf(56) + col_warmup(2) + chain(9) + thresh_ff(1)
)(
    input  wire clk,
    input  wire reset,

    // Host interface
    input  wire start,               // 1-cycle pulse: begin processing a frame
    input  wire pixel_stream_valid,  // host asserts when pixel data is valid/ready
    input  wire weight_ack,          // weight memory acknowledges load complete

    // Datapath feedback
    input  wire pipeline_valid_out,  // LANE[0].activation_valid — pipeline output active

    // Datapath control outputs
    output reg  valid_in,            // → all lane CG enables + patch_valid_ctrl
    output reg  weight_load_req,     // → weight memory / external weight source

    // Status outputs (to host / system)
    output reg  [15:0] pixel_ctr,    // pixels streamed this frame (0 → W×H)
    output reg  [ 6:0] drain_ctr,    // drain countdown (PIPELINE_LATENCY → 0)
    output reg  frame_done,          // 1-cycle pulse when full pipeline has drained
    output reg  busy                 // high during STREAM and DRAIN
);

    // ── Parameters ────────────────────────────────────────────────────────────
    localparam [15:0] TOTAL_PIXELS = IMG_WIDTH * IMG_HEIGHT; // 784 for 28×28

    // ── State encoding ────────────────────────────────────────────────────────
    localparam [2:0]
        IDLE   = 3'd0,
        LOAD_W = 3'd1,
        STREAM = 3'd2,
        DRAIN  = 3'd3,
        DONE   = 3'd4;

    reg [2:0] state;

    // ── FSM ───────────────────────────────────────────────────────────────────
    always @(posedge clk) begin
        if (reset) begin
            state           <= IDLE;
            valid_in        <= 1'b0;
            weight_load_req <= 1'b0;
            pixel_ctr       <= 16'd0;
            drain_ctr       <= PIPELINE_LATENCY[6:0];
            frame_done      <= 1'b0;
            busy            <= 1'b0;
        end else begin
            // Default: clear single-cycle pulses
            frame_done <= 1'b0;

            case (state)

                // ── IDLE ──────────────────────────────────────────────────────
                // Wait for start. Reset counters.
                IDLE: begin
                    valid_in        <= 1'b0;
                    busy            <= 1'b0;
                    weight_load_req <= 1'b0;
                    pixel_ctr       <= 16'd0;
                    drain_ctr       <= PIPELINE_LATENCY[6:0];

                    if (start)
                        state <= LOAD_W;
                end

                // ── LOAD_W ────────────────────────────────────────────────────
                // Request weight load from memory. Wait for ack.
                // In a cached design, skip to STREAM immediately.
                LOAD_W: begin
                    weight_load_req <= 1'b1;
                    if (weight_ack) begin
                        weight_load_req <= 1'b0;
                        state           <= STREAM;
                    end
                end

                // ── STREAM ────────────────────────────────────────────────────
                // Gate valid_in with pixel_stream_valid.
                // Count valid pixels; transition to DRAIN after last pixel.
                STREAM: begin
                    busy     <= 1'b1;
                    valid_in <= pixel_stream_valid;

                    if (pixel_stream_valid) begin
                        pixel_ctr <= pixel_ctr + 16'd1;

                        if (pixel_ctr == TOTAL_PIXELS - 16'd1) begin
                            valid_in <= 1'b0;   // immediately deassert on last pixel
                            state    <= DRAIN;
                        end
                    end
                end

                // ── DRAIN ─────────────────────────────────────────────────────
                // Last pixel has entered. Hold valid_in=0 and let the pipeline
                // flush. Countdown from PIPELINE_LATENCY to 0.
                DRAIN: begin
                    valid_in <= 1'b0;
                    busy     <= 1'b1;

                    if (drain_ctr > 7'd0) begin
                        drain_ctr <= drain_ctr - 7'd1;
                    end else begin
                        state <= DONE;
                    end
                end

                // ── DONE ──────────────────────────────────────────────────────
                // Pulse frame_done for exactly 1 cycle, then return to IDLE.
                DONE: begin
                    frame_done <= 1'b1;
                    busy       <= 1'b0;
                    state      <= IDLE;
                end

                default: state <= IDLE;

            endcase
        end
    end

endmodule





// =============================================================================
// CLOCK-GATED CONVOLUTION TOP MODULE
// =============================================================================
module bcnn_conv3x3_top_gated #(
    parameter IMG_WIDTH   = 28,
    parameter IMG_HEIGHT  = 28,
    parameter KERNEL_SIZE = 3,
    parameter SUM_WIDTH   = 4
)(
    input  wire clk,
    input  wire reset,
    input  wire pixel_in,
    input  wire valid_in,
    input  wire [KERNEL_SIZE*KERNEL_SIZE-1:0] weight_bits,
    output wire [SUM_WIDTH-1:0] popcount,
    output wire valid_out
);

    wire [KERNEL_SIZE*KERNEL_SIZE-1:0] patch_bits;
    wire patch_valid;

    patch_extractor_gated #(
        .IMG_WIDTH   (IMG_WIDTH),
        .IMG_HEIGHT  (IMG_HEIGHT),
        .KERNEL_SIZE (KERNEL_SIZE)
    ) patch_extractor_inst (
        .clk       (clk),
        .reset     (reset),
        .pixel_in  (pixel_in),
        .valid_in  (valid_in),
        .patch_out (patch_bits),
        .valid_out (patch_valid)
    );

    systolic_chain_3x3_gated #(
        .SUM_WIDTH (SUM_WIDTH)
    ) systolic_chain_inst (
        .clk         (clk),
        .reset       (reset),
        .valid_in    (patch_valid),
        .patch_bits  (patch_bits),
        .weight_bits (weight_bits),
        .popcount    (popcount),
        .valid_out   (valid_out)
    );

endmodule


// =============================================================================
// CLOCK-GATED PATCH EXTRACTOR
// =============================================================================
module patch_extractor_gated #(
    parameter IMG_WIDTH   = 28,
    parameter IMG_HEIGHT  = 28,
    parameter KERNEL_SIZE = 3
)(
    input  wire clk,
    input  wire reset,
    input  wire pixel_in,
    input  wire valid_in,
    output wire [KERNEL_SIZE*KERNEL_SIZE-1:0] patch_out,
    output wire valid_out
);

    wire pixel_l1, pixel_l2;
    wire [KERNEL_SIZE-1:0] r0, r1, r2;

    // Vertical line buffers (clock-gated)
    line_buffer_bank_gated #(
        .IMG_WIDTH (IMG_WIDTH)
    ) lbb (
        .clk      (clk),
        .reset    (reset),
        .enable   (valid_in),
        .pixel_in (pixel_in),
        .pixel_l1 (pixel_l1),
        .pixel_l2 (pixel_l2)
    );

    // Horizontal shift registers (clock-gated), one per kernel row
    window_shift_row_gated #(.KERNEL_SIZE(KERNEL_SIZE)) rw0 (
        .clk      (clk), .reset (reset), .enable (valid_in),
        .pixel_in (pixel_in), .row_out (r0)
    );
    window_shift_row_gated #(.KERNEL_SIZE(KERNEL_SIZE)) rw1 (
        .clk      (clk), .reset (reset), .enable (valid_in),
        .pixel_in (pixel_l1), .row_out (r1)
    );
    window_shift_row_gated #(.KERNEL_SIZE(KERNEL_SIZE)) rw2 (
        .clk      (clk), .reset (reset), .enable (valid_in),
        .pixel_in (pixel_l2), .row_out (r2)
    );

    // 3×3 patch (row-major: r2 = oldest row, r0 = current row)
    assign patch_out = {r2, r1, r0};

    // Valid control (clock-gated)
    patch_valid_ctrl_gated #(
        .IMG_WIDTH   (IMG_WIDTH),
        .IMG_HEIGHT  (IMG_HEIGHT),
        .KERNEL_SIZE (KERNEL_SIZE)
    ) pvc (
        .clk       (clk),
        .reset     (reset),
        .enable    (valid_in),
        .valid_out (valid_out)
    );

endmodule


module line_buffer_bank_gated #(
    parameter IMG_WIDTH = 28
)(
    input  wire clk,
    input  wire reset,
    input  wire enable,      // clock gate signal (= valid_in)
    input  wire pixel_in,
    output wire pixel_l1,    // pixel from 1 row ago (same column)
    output wire pixel_l2     // pixel from 2 rows ago (same column)
);

    (* ram_style = "block" *) reg [IMG_WIDTH-1:0] row1;
    (* ram_style = "block" *) reg [IMG_WIDTH-1:0] row2;
    reg [$clog2(IMG_WIDTH)-1:0] col;

    wire clk_gated;
    clock_gate cg_linebuf (
        .clk     (clk),
        .enable  (enable),
        .clk_out (clk_gated)
    );

    always @(posedge clk_gated) begin
        if (reset) begin
            col  <= 0;
            row1 <= 0;
            row2 <= 0;
        end else begin
            // Shift: row1 → row2, pixel_in → row1 at current column
            row2[col] <= row1[col];
            row1[col] <= pixel_in;

            // Column counter: wrap at IMG_WIDTH-1
            if (col == IMG_WIDTH - 1)
                col <= 0;
            else
                col <= col + 1;
        end
    end

    // Combinational read — always reflect current column
    assign pixel_l1 = row1[col];
    assign pixel_l2 = row2[col];

endmodule


module window_shift_row_gated #(
    parameter KERNEL_SIZE = 3
)(
    input  wire clk,
    input  wire reset,
    input  wire enable,
    input  wire pixel_in,
    output reg  [KERNEL_SIZE-1:0] row_out
);

    wire clk_gated;
    clock_gate cg_window (
        .clk     (clk),
        .enable  (enable),
        .clk_out (clk_gated)
    );

    always @(posedge clk_gated) begin
        if (reset)
            row_out <= 0;
        else
            // Shift left, insert new pixel at bit 0
            row_out <= {row_out[KERNEL_SIZE-2:0], pixel_in};
    end

endmodule


module patch_valid_ctrl_gated #(
    parameter IMG_WIDTH   = 28,
    parameter IMG_HEIGHT  = 28,
    parameter KERNEL_SIZE = 3
)(
    input  wire clk,
    input  wire reset,
    input  wire enable,      // clock gate signal (= valid_in from bcnn_ctrl)
    output reg  valid_out
);

    integer col_count;
    integer row_count;

    wire clk_gated;
    clock_gate cg_valid (
        .clk     (clk),
        .enable  (enable),
        .clk_out (clk_gated)
    );

    always @(posedge clk_gated) begin
        if (reset) begin
            col_count <= 0;
            row_count <= 0;
            valid_out <= 0;
        end else begin
            // Column counter with row-wrap
            if (col_count == IMG_WIDTH - 1) begin
                col_count <= 0;
                if (row_count != IMG_HEIGHT - 1)
                    row_count <= row_count + 1;
            end else begin
                col_count <= col_count + 1;
            end

            // Output valid once the 3×3 window is fully populated
            if (row_count >= KERNEL_SIZE - 1 && col_count >= KERNEL_SIZE - 1)
                valid_out <= 1'b1;
            else
                valid_out <= 1'b0;
        end
    end

endmodule


module systolic_chain_3x3_gated #(
    parameter SUM_WIDTH = 4
)(
    input  wire clk,
    input  wire reset,
    input  wire valid_in,
    input  wire [8:0] patch_bits,    // {r2c2..r0c0} row-major
    input  wire [8:0] weight_bits,   // same ordering as patch_bits
    output wire [SUM_WIDTH-1:0] popcount,
    output wire valid_out
);

    wire [SUM_WIDTH-1:0] psum [0:9];
    wire [9:0]           vld;

    assign psum[0] = {SUM_WIDTH{1'b0}};
    assign vld[0]  = valid_in;

    genvar i;
    generate
        for (i = 0; i < 9; i = i + 1) begin : PE_CHAIN
            systolic_pe_gated #(
                .SUM_WIDTH (SUM_WIDTH)
            ) pe_inst (
                .clk              (clk),
                .reset            (reset),
                .valid_in         (vld[i]),
                .in_bit           (patch_bits[i]),
                .weight_bit       (weight_bits[i]),
                .partial_sum_in   (psum[i]),
                .partial_sum_out  (psum[i+1]),
                .valid_out        (vld[i+1])
            );
        end
    endgenerate

    assign popcount  = psum[9];
    assign valid_out = vld[9];

endmodule



module systolic_pe_gated #(
    parameter SUM_WIDTH = 4
)(
    input  wire clk,
    input  wire reset,
    input  wire valid_in,
    input  wire in_bit,
    input  wire weight_bit,
    input  wire [SUM_WIDTH-1:0] partial_sum_in,
    output reg  [SUM_WIDTH-1:0] partial_sum_out,
    output reg  valid_out
);

    // XNOR: 1 when bits match (both contribute +1 to popcount)
    wire xnor_bit;
    assign xnor_bit = ~(in_bit ^ weight_bit);

    // Gate the clock; always run during reset to guarantee clean initialisation
    wire clk_gated;
    clock_gate cg_pe (
        .clk     (clk),
        .enable  (valid_in | reset),
        .clk_out (clk_gated)
    );

    always @(posedge clk_gated) begin
        if (reset) begin
            partial_sum_out <= {SUM_WIDTH{1'b0}};
            valid_out       <= 1'b0;
        end else begin
            valid_out <= valid_in;

            if (valid_in)
                partial_sum_out <= partial_sum_in + xnor_bit;
            else
                partial_sum_out <= {SUM_WIDTH{1'b0}};  // clear on invalid beat
        end
    end

endmodule
