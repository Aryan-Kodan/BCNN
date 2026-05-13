`timescale 1ns / 1ps

module tb_bcnn_conv3x3_top;

    localparam IMG_WIDTH   = 28;
    localparam IMG_HEIGHT  = 28;
    localparam KERNEL_SIZE = 3;
    localparam SUM_WIDTH   = 4;

    reg clk;
    reg reset;
    reg pixel_in;
    reg valid_in;
    reg [KERNEL_SIZE*KERNEL_SIZE-1:0] weight_bits;

    wire [SUM_WIDTH-1:0] popcount;
    wire valid_out;

    // Threshold outputs
    wire activation;
    wire valid_thresh;

    // DUT (Convolution)
    bcnn_conv3x3_top #(
        .IMG_WIDTH(IMG_WIDTH),
        .IMG_HEIGHT(IMG_HEIGHT),
        .KERNEL_SIZE(KERNEL_SIZE),
        .SUM_WIDTH(SUM_WIDTH)
    ) dut (
        .clk(clk),
        .reset(reset),
        .pixel_in(pixel_in),
        .valid_in(valid_in),
        .weight_bits(weight_bits),
        .popcount(popcount),
        .valid_out(valid_out)
    );

    // Threshold module
    threshold_activation #(
        .SUM_WIDTH(SUM_WIDTH),
        .THRESHOLD(3)
    ) thresh_unit (
        .clk(clk),
        .reset(reset),
        .valid_in(valid_out),
        .popcount(popcount),
        .activation(activation),
        .valid_out(valid_thresh)
    );

    // Clock generation
    initial clk = 0;
    always #5 clk = ~clk;

    // Image memory
    reg [IMG_WIDTH*IMG_HEIGHT-1:0] image_bits;

    integer patch_row;
    integer patch_col;

    localparam OUT_ROWS = IMG_HEIGHT - KERNEL_SIZE + 1;
    localparam OUT_COLS = IMG_WIDTH  - KERNEL_SIZE + 1;

    reg [SUM_WIDTH-1:0] conv_image [0:OUT_ROWS-1][0:OUT_COLS-1];
    reg thresh_image [0:OUT_ROWS-1][0:OUT_COLS-1];

    integer fd_conv;
    integer fd_thresh;

    integer i;
    integer r, c;

    initial begin
        reset    = 1;
        pixel_in = 0;
        valid_in = 0;
        weight_bits = 9'b111111111;

        image_bits=784'b00000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000111000000000000000000000000111110000000000000000000000111111000000000000000000000111110110000000000000000001111111011100000000000000000111101100110000000000000000111100000011000000000000000111100000001110000000000000111000000000111000000000000110000000000111000000000000111000000000011100000000000110000000000011100000000000011000000000011100000000000001100000000011100000000000000110000000011100000000000000011000000011100000000000000001110001111100000000000000000111111111100000000000000000011111111000000000000000000000111110000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000;

        patch_row = 0;
        patch_col = 0;

        #20 reset = 0;

        valid_in = 1;
        for (i = 0; i < IMG_WIDTH*IMG_HEIGHT; i = i + 1) begin
            pixel_in = image_bits[i];
            #10;
        end
        valid_in = 0;

        #500;

        // Dump convolution output
        fd_conv = $fopen("conv_output.csv","w");
        for (r = 0; r < OUT_ROWS; r = r + 1) begin
            for (c = 0; c < OUT_COLS; c = c + 1) begin
                $fwrite(fd_conv, "%0d", conv_image[r][c]);
                if (c != OUT_COLS-1) $fwrite(fd_conv, ",");
            end
            $fwrite(fd_conv, "\n");
        end
        $fclose(fd_conv);

        // Dump threshold output
        fd_thresh = $fopen("threshold_output.csv","w");
        for (r = 0; r < OUT_ROWS; r = r + 1) begin
            for (c = 0; c < OUT_COLS; c = c + 1) begin
                $fwrite(fd_thresh, "%0d", thresh_image[r][c]);
                if (c != OUT_COLS-1) $fwrite(fd_thresh, ",");
            end
            $fwrite(fd_thresh, "\n");
        end
        $fclose(fd_thresh);

        $display("Outputs saved: conv_output.csv & threshold_output.csv");
        $finish;
    end

    // Store outputs
    always @(posedge clk) begin
        if (reset) begin
            patch_row <= 0;
            patch_col <= 0;
        end else if (valid_thresh) begin

            conv_image[patch_row][patch_col] <= popcount;
            thresh_image[patch_row][patch_col] <= activation;

            $display("Time %0t : (%0d,%0d) Popcount=%0d Threshold=%0d",
                     $time, patch_row, patch_col, popcount, activation);

            if (patch_col == (OUT_COLS - 1)) begin
                patch_col <= 0;
                patch_row <= patch_row + 1;
            end else begin
                patch_col <= patch_col + 1;
            end
        end
    end

endmodule
