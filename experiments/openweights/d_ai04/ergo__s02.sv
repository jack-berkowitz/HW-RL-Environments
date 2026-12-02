module sdp_requant (
    input  logic         clk,
    input  logic         rst_n,

    input  logic [63:0]  in_data,
    input  logic         in_valid,
    output logic         in_ready,

    input  logic [ 1:0]  cfg_precision,
    input  logic [31:0]  cfg_offset,
    input  logic [15:0]  cfg_scale,
    input  logic [ 5:0]  cfg_truncate,
    input  logic         cfg_bypass,
    input  logic         cfg_nan_to_zero,

    output logic [127:0] out_data,
    output logic         out_valid,
    input  logic         out_ready
);

    // Integer lane conversion.
    //
    // x - cfg_offset requires 33 signed bits.  The subsequent product
    // requires 48 signed bits: |x-offset| <= 2^31+32767 and
    // |scale| <= 32768, so |product| < 2^47.
    function automatic logic [31:0] integer_lane_convert (
        input logic signed [15:0] x,
        input logic signed [31:0] offset,
        input logic signed [15:0] scale,
        input logic        [5:0]  trunc,
        input logic               bypass
    );
        logic signed [32:0] difference;
        logic signed [47:0] product;
        logic        [47:0] magnitude;
        logic        [48:0] shifted;
        logic        [47:0] quotient;
        logic               negative;

        begin
            if (bypass) begin
                integer_lane_convert = {{16{x[15]}}, x};
            end else begin
                difference = $signed({{17{x[15]}}, x})
                           - $signed({offset[31], offset});
                product = difference * scale;

                negative = product[47];
                if (product[47])
                    magnitude = -product;
                else
                    magnitude = product;

                // For t > 0, bit zero of ({magnitude,1'b0} >> t) is
                // magnitude[t-1], exactly the round-to-nearest increment
                // bit.  The remaining bits are magnitude >> t.  At t = 0
                // the increment bit is zero, so truncation is a no-op.
                //
                // Operating on the magnitude makes an exact half-way case
                // round away from zero for both signs.
                shifted = {magnitude, 1'b0} >> trunc;
                quotient = shifted[48:1];
                if (shifted[0])
                    quotient = quotient + 48'd1;

                // Saturation is deliberately after rounding.
                if (negative) begin
                    if (quotient > 48'd2147483648)
                        integer_lane_convert = 32'h80000000;
                    else
                        integer_lane_convert = 32'd0 - quotient[31:0];
                end else begin
                    if (quotient > 48'd2147483647)
                        integer_lane_convert = 32'h7fffffff;
                    else
                        integer_lane_convert = quotient[31:0];
                end
            end
        end
    endfunction

    // Exact binary16 to binary32 conversion, including subnormal
    // normalisation and the contract's infinity/NaN behaviour.
    function automatic logic [31:0] float_lane_convert (
        input logic [15:0] half_word,
        input logic        nan_to_zero
    );
        logic               sign_bit;
        logic        [4:0]  half_exp;
        logic        [9:0]  half_frac;
        logic        [3:0]  leading_zeros;
        logic        [23:0] normalised;
        logic        [7:0]  single_exp;

        begin
            sign_bit  = half_word[15];
            half_exp  = half_word[14:10];
            half_frac = half_word[9:0];

            if (half_exp == 5'd0) begin
                if (half_frac == 10'd0) begin
                    // Preserves signed zero.
                    float_lane_convert = {sign_bit, 31'b0};
                end else begin
                    // Every binary16 subnormal is a normal binary32.
                    casez (half_frac)
                        10'b1?????????: leading_zeros = 4'd0;
                        10'b01????????: leading_zeros = 4'd1;
                        10'b001???????: leading_zeros = 4'd2;
                        10'b0001??????: leading_zeros = 4'd3;
                        10'b00001?????: leading_zeros = 4'd4;
                        10'b000001????: leading_zeros = 4'd5;
                        10'b0000001???: leading_zeros = 4'd6;
                        10'b00000001??: leading_zeros = 4'd7;
                        10'b000000001?: leading_zeros = 4'd8;
                        default:        leading_zeros = 4'd9;
                    endcase

                    normalised = {half_frac, 14'b0} << leading_zeros;
                    single_exp = 8'd112 - {4'd0, leading_zeros};
                    float_lane_convert = {
                        sign_bit, single_exp, normalised[22:0]
                    };
                end
            end else if (half_exp == 5'd31) begin
                if (half_frac == 10'd0) begin
                    // Infinity clamps to signed FLT_MAX.
                    float_lane_convert = {sign_bit, 8'hfe, 23'h7fffff};
                end else if (nan_to_zero) begin
                    float_lane_convert = 32'h00000000;
                end else begin
                    float_lane_convert = {
                        sign_bit, 8'hff, 13'b0, half_frac
                    };
                end
            end else begin
                // Normal binary16: rebias exponent, shift the fraction.
                single_exp = {3'b0, half_exp} + 8'd112;
                float_lane_convert = {
                    sign_bit, single_exp, half_frac, 13'b0
                };
            end
        end
    endfunction

    logic [127:0] converted_word;
    logic [127:0] store0;
    logic [127:0] store1;
    logic [1:0]   count;
    logic         push_word;
    logic         pop_word;
    integer       lane;

    always_comb begin
        converted_word = 128'b0;
        for (lane = 0; lane < 4; lane = lane + 1) begin
            if (cfg_precision == 2'd2) begin
                converted_word[lane*32 +: 32] =
                    float_lane_convert(
                        in_data[lane*16 +: 16],
                        cfg_nan_to_zero
                    );
            end else begin
                converted_word[lane*32 +: 32] =
                    integer_lane_convert(
                        in_data[lane*16 +: 16],
                        cfg_offset,
                        cfg_scale,
                        cfg_truncate,
                        cfg_bypass
                    );
            end
        end
    end

    assign out_data  = store0;
    assign out_valid = (count != 2'd0);

    assign push_word = in_valid && in_ready;
    assign pop_word  = out_valid && out_ready;

    // Two-word elastic store.  in_ready is a register, so there is no
    // combinational out_ready-to-in_ready path.  The second slot absorbs
    // a word accepted on the cycle in which the consumer stalls.
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            count    <= 2'd0;
            in_ready <= 1'b1;
        end else begin
            case ({push_word, pop_word})
                2'b10: begin
                    count    <= count + 2'd1;
                    in_ready <= (count == 2'd0);
                end

                2'b01: begin
                    count    <= count - 2'd1;
                    in_ready <= 1'b1;
                end

                default: begin
                    count    <= count;
                    in_ready <= (count != 2'd2);
                end
            endcase

            if (pop_word) begin
                if (count == 2'd2)
                    store0 <= store1;
                else if ((count == 2'd1) && push_word)
                    store0 <= converted_word;
            end else if (push_word) begin
                if (count == 2'd0)
                    store0 <= converted_word;
                else if (count == 2'd1)
                    store1 <= converted_word;
            end
        end
    end

endmodule
