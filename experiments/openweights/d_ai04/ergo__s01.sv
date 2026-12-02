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

    // -------------------------------------------------------------------------
    // Integer lane
    //
    // x - cfg_offset requires 33 signed bits.  Its magnitude fits in 32
    // unsigned bits, and |cfg_scale| fits in 16 unsigned bits, so the exact
    // product magnitude is 32x16 -> 48 bits.  The product sign is kept apart.
    // -------------------------------------------------------------------------
    function automatic logic [31:0] integer_lane(
        input logic [15:0] x,
        input logic [31:0] offset,
        input logic [15:0] scale,
        input logic [ 5:0] truncate
    );
        logic signed [32:0] diff;
        logic        [31:0] diff_mag;
        logic        [15:0] scale_mag;
        logic        [47:0] product_mag;
        logic        [63:0] magnitude_ext;
        logic        [63:0] rounded_mag;
        logic               product_sign;
        logic        [31:0] result;

        begin
            diff = $signed({{17{x[15]}}, x})
                 - $signed({offset[31], offset});

            if (diff[32])
                diff_mag = (~diff[31:0]) + 32'd1;
            else
                diff_mag = diff[31:0];

            if (scale[15])
                scale_mag = (~scale) + 16'd1;
            else
                scale_mag = scale;

            product_sign = diff[32] ^ scale[15];

            // Zero-extending the first operand to the result width makes the
            // multiplication width explicit; synthesis can still reduce this
            // to a 32-by-16 unsigned multiplier.
            product_mag = {16'b0, diff_mag} * scale_mag;
            magnitude_ext = {16'b0, product_mag};

            // Round the magnitude to nearest.  Bit (truncate-1) is the
            // remainder's half-way bit: it is set exactly when the discarded
            // remainder is at least one half of a quantum.
            if (truncate == 6'd0) begin
                rounded_mag = magnitude_ext;
            end else begin
                rounded_mag = magnitude_ext >> truncate;
                if (magnitude_ext[truncate - 6'd1])
                    rounded_mag = rounded_mag + 64'd1;
            end

            // Saturation is last, after exact multiplication and rounding.
            if (product_sign) begin
                if (rounded_mag >= 64'd2147483648)
                    result = 32'h80000000;
                else
                    result = 32'd0 - rounded_mag[31:0];
            end else begin
                if (rounded_mag > 64'd2147483647)
                    result = 32'h7fffffff;
                else
                    result = rounded_mag[31:0];
            end

            integer_lane = result;
        end
    endfunction

    // -------------------------------------------------------------------------
    // binary16 -> binary32
    // -------------------------------------------------------------------------
    function automatic logic [31:0] float_lane(
        input logic [15:0] half,
        input logic        nan_to_zero
    );
        logic               sign;
        logic [4:0]         half_exp;
        logic [9:0]         half_frac;
        logic [3:0]         leading_zeros;
        logic [7:0]         float_exp;
        logic [31:0]        normalised;
        logic [31:0]        result;

        begin
            sign      = half[15];
            half_exp  = half[14:10];
            half_frac = half[9:0];

            leading_zeros = 4'd0;
            float_exp     = 8'd0;
            normalised    = 32'd0;
            result        = 32'd0;

            if (half_exp == 5'd0) begin
                if (half_frac == 10'd0) begin
                    // Preserves both signed zeroes.
                    result = {sign, 31'b0};
                end else begin
                    // A binary16 subnormal is a normal binary32 value.
                    // leading_zeros is in 0..9 for a nonzero 10-bit fraction.
                    if      (half_frac[9]) leading_zeros = 4'd0;
                    else if (half_frac[8]) leading_zeros = 4'd1;
                    else if (half_frac[7]) leading_zeros = 4'd2;
                    else if (half_frac[6]) leading_zeros = 4'd3;
                    else if (half_frac[5]) leading_zeros = 4'd4;
                    else if (half_frac[4]) leading_zeros = 4'd5;
                    else if (half_frac[3]) leading_zeros = 4'd6;
                    else if (half_frac[2]) leading_zeros = 4'd7;
                    else if (half_frac[1]) leading_zeros = 4'd8;
                    else                   leading_zeros = 4'd9;

                    // Move the leading one to bit 23.  Bits [22:0] are then
                    // exactly the binary32 fraction.
                    normalised = {22'b0, half_frac}
                               << (5'd14 + {1'b0, leading_zeros});
                    float_exp  = 8'd112 - {4'b0, leading_zeros};
                    result     = {sign, float_exp, normalised[22:0]};
                end
            end else if (half_exp == 5'd31) begin
                if (half_frac == 10'd0) begin
                    // Infinity clamps to signed FLT_MAX.
                    result = {sign, 8'hfe, 23'h7fffff};
                end else if (nan_to_zero) begin
                    result = 32'h00000000;
                end else begin
                    // NaN payload goes to the low mantissa bits.
                    result = {sign, 8'hff, 13'b0, half_frac};
                end
            end else begin
                // Normal binary16: rebias exponent from 15 to 127 and move
                // the ten fraction bits to the top of the binary32 fraction.
                float_exp = {3'b000, half_exp} + 8'd112;
                result    = {sign, float_exp, half_frac, 13'b0};
            end

            float_lane = result;
        end
    endfunction

    function automatic logic [31:0] convert_lane(
        input logic [15:0] x,
        input logic [ 1:0] precision,
        input logic [31:0] offset,
        input logic [15:0] scale,
        input logic [ 5:0] truncate,
        input logic        bypass,
        input logic        nan_to_zero
    );
        logic [31:0] result;

        begin
            if (precision == 2'd2) begin
                // bypass, offset, scale and truncate are all inert here.
                result = float_lane(x, nan_to_zero);
            end else if (bypass) begin
                result = {{16{x[15]}}, x};
            end else begin
                // nan_to_zero is inert in integer mode.
                result = integer_lane(x, offset, scale, truncate);
            end

            convert_lane = result;
        end
    endfunction

    logic [127:0] converted_data;

    always_comb begin
        converted_data[ 31:  0] = convert_lane(
            in_data[15: 0], cfg_precision, cfg_offset, cfg_scale,
            cfg_truncate, cfg_bypass, cfg_nan_to_zero
        );
        converted_data[ 63: 32] = convert_lane(
            in_data[31:16], cfg_precision, cfg_offset, cfg_scale,
            cfg_truncate, cfg_bypass, cfg_nan_to_zero
        );
        converted_data[ 95: 64] = convert_lane(
            in_data[47:32], cfg_precision, cfg_offset, cfg_scale,
            cfg_truncate, cfg_bypass, cfg_nan_to_zero
        );
        converted_data[127: 96] = convert_lane(
            in_data[63:48], cfg_precision, cfg_offset, cfg_scale,
            cfg_truncate, cfg_bypass, cfg_nan_to_zero
        );
    end

    // -------------------------------------------------------------------------
    // Two-word elastic buffer.
    //
    // in_ready is a register, not a combinational function of out_ready.
    // Two entries suffice to accept a word while the output is stalled and
    // simultaneously sustain one word per cycle in open flow.
    // -------------------------------------------------------------------------
    logic [127:0] storage [0:1];
    logic [1:0]   count;
    logic [1:0]   count_next;
    logic         read_ptr;
    logic         write_ptr;
    logic         push;
    logic         pop;

    assign push = in_valid & in_ready;
    assign pop  = out_valid & out_ready;

    always_comb begin
        out_valid = (count != 2'd0);

        if (count == 2'd0)
            out_data = 128'd0;
        else
            out_data = storage[read_ptr];
    end

    always_comb begin
        case ({push, pop})
            2'b10:   count_next = count + 2'd1;
            2'b01:   count_next = count - 2'd1;
            default: count_next = count;
        endcase
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            count     <= 2'd0;
            read_ptr  <= 1'b0;
            write_ptr <= 1'b0;
            in_ready  <= 1'b1;
        end else begin
            count    <= count_next;
            in_ready <= (count_next < 2'd2);

            if (push)
                write_ptr <= ~write_ptr;
            if (pop)
                read_ptr <= ~read_ptr;
        end
    end

    // Storage needs no reset: count == 0 makes every old entry unreachable.
    always_ff @(posedge clk) begin
        if (push)
            storage[write_ptr] <= converted_data;
    end

endmodule
