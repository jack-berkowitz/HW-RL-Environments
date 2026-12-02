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

  logic [127:0] converted_word;

  // Two-word elastic store.  in_ready is a state bit, not a combinational
  // function of out_ready or the current occupancy.
  logic [127:0] storage [0:1];
  logic [1:0]   count;
  logic         read_ptr;
  logic         write_ptr;
  logic         do_push;
  logic         do_pop;

  function automatic logic [31:0] convert_lane(
      input logic               [15:0] lane,
      input logic               [ 1:0] precision,
      input logic signed        [31:0] offset,
      input logic signed        [15:0] scale,
      input logic               [ 5:0] truncate,
      input logic                      bypass,
      input logic                      nan_to_zero
  );
    logic signed [32:0] diff;
    logic        [32:0] diff_abs;
    logic        [31:0] diff_mag;
    logic        [15:0] scale_mag;
    logic        [47:0] product_mag;
    logic        [47:0] rounded_mag;
    logic               product_sign;
    logic        [ 7:0] normal_exp;
    logic        [31:0] value;

    begin
      diff         = 33'sd0;
      diff_abs     = 33'd0;
      diff_mag     = 32'd0;
      scale_mag    = 16'd0;
      product_mag  = 48'd0;
      rounded_mag  = 48'd0;
      product_sign = 1'b0;
      normal_exp   = 8'd0;
      value        = 32'd0;

      if (precision == 2'd2) begin
        // Exact binary16 -> binary32 conversion.
        normal_exp = {3'b0, lane[14:10]} + 8'd112;

        if (nan_to_zero && (lane[14:10] == 5'd31) && (lane[9:0] != 10'd0)) begin
          value = 32'h00000000;
        end else if (lane[14:10] == 5'd0) begin
          if (lane[9:0] == 10'd0) begin
            // Preserve signed zero.
            value = {lane[15], 31'd0};
          end else begin
            // Every binary16 subnormal is a normal binary32.  The case is a
            // leading-bit detector; the selected exponent is p + 103, where
            // p is the position of the highest set fraction bit.
            casez (lane[9:0])
              10'b1?????????: value = {lane[15], 8'd112, lane[8:0], 14'd0};
              10'b01????????: value = {lane[15], 8'd111, lane[7:0], 15'd0};
              10'b001???????: value = {lane[15], 8'd110, lane[6:0], 16'd0};
              10'b0001??????: value = {lane[15], 8'd109, lane[5:0], 17'd0};
              10'b00001?????: value = {lane[15], 8'd108, lane[4:0], 18'd0};
              10'b000001????: value = {lane[15], 8'd107, lane[3:0], 19'd0};
              10'b0000001???: value = {lane[15], 8'd106, lane[2:0], 20'd0};
              10'b00000001??: value = {lane[15], 8'd105, lane[1:0], 21'd0};
              10'b000000001?: value = {lane[15], 8'd104, lane[0],   22'd0};
              default:        value = {lane[15], 8'd103, 23'd0};
            endcase
          end
        end else if (lane[14:10] == 5'd31) begin
          if (lane[9:0] == 10'd0) begin
            // Infinity clamps to FLT_MAX rather than propagating.
            value = {lane[15], 8'hfe, 23'h7fffff};
          end else begin
            // NaN payload occupies the low ten binary32 mantissa bits.
            value = {lane[15], 8'hff, 13'd0, lane[9:0]};
          end
        end else begin
          value = {lane[15], normal_exp, lane[9:0], 13'd0};
        end
      end else if (bypass) begin
        value = {{16{lane[15]}}, lane};
      end else begin
        // x - offset is exact in 33 signed bits.  Forming unsigned
        // magnitudes then gives an exact 32 by 16 product in 48 bits while
        // making ties-away rounding a single magnitude-domain operation.
        diff = $signed({{17{lane[15]}}, lane})
             - $signed({offset[31], offset});

        diff_abs = diff[32] ? (~diff + 33'd1) : diff;
        diff_mag = diff_abs[31:0];

        scale_mag = scale[15] ? (~scale + 16'd1) : scale;
        product_sign = diff[32] ^ scale[15];

        // Explicitly widen one multiply operand so the expression width does
        // not depend on assignment-context sizing rules.
        product_mag = {16'd0, diff_mag} * scale_mag;

        // For every legal input |product| < 2^47.  Thus shifts of 48 or more
        // necessarily round to zero.  The 48-bit sum also has headroom for
        // the rounding increment at truncate = 47.
        if (truncate == 6'd0)
          rounded_mag = product_mag;
        else if (truncate >= 6'd48)
          rounded_mag = 48'd0;
        else
          rounded_mag = (product_mag
                       + (48'd1 << (truncate - 6'd1))) >> truncate;

        // Saturation is last, after the exact shift and rounding.
        if (!product_sign) begin
          if (|rounded_mag[47:31])
            value = 32'h7fffffff;
          else
            value = rounded_mag[31:0];
        end else begin
          if (|rounded_mag[47:31])
            value = 32'h80000000;
          else
            value = (~rounded_mag[31:0]) + 32'd1;
        end
      end

      convert_lane = value;
    end
  endfunction

  always_comb begin
    converted_word[31:0] = convert_lane(
        in_data[15:0], cfg_precision, cfg_offset, cfg_scale,
        cfg_truncate, cfg_bypass, cfg_nan_to_zero);

    converted_word[63:32] = convert_lane(
        in_data[31:16], cfg_precision, cfg_offset, cfg_scale,
        cfg_truncate, cfg_bypass, cfg_nan_to_zero);

    converted_word[95:64] = convert_lane(
        in_data[47:32], cfg_precision, cfg_offset, cfg_scale,
        cfg_truncate, cfg_bypass, cfg_nan_to_zero);

    converted_word[127:96] = convert_lane(
        in_data[63:48], cfg_precision, cfg_offset, cfg_scale,
        cfg_truncate, cfg_bypass, cfg_nan_to_zero);
  end

  always_comb begin
    out_valid = (count != 2'd0);
    out_data  = out_valid ? storage[read_ptr] : 128'd0;
    do_push   = in_valid && in_ready;
    do_pop    = out_valid && out_ready;
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      count     <= 2'd0;
      read_ptr  <= 1'b0;
      write_ptr <= 1'b0;
      in_ready  <= 1'b1;
    end else begin
      if (do_push) begin
        storage[write_ptr] <= converted_word;
        write_ptr <= ~write_ptr;
      end

      if (do_pop)
        read_ptr <= ~read_ptr;

      case ({do_push, do_pop})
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
          in_ready <= in_ready;
        end
      endcase
    end
  end

endmodule
