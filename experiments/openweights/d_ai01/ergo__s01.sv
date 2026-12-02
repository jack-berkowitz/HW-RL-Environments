module fp16_gemm_array #(
  parameter int unsigned HEIGHT = 8,
  parameter int unsigned WIDTH  = 8
) (
  input  logic                               clk_i,
  input  logic                               rst_ni,
  input  logic [WIDTH-1:0][HEIGHT-1:0][15:0] x_i,
  input  logic            [HEIGHT-1:0][15:0] w_i,
  input  logic [WIDTH-1:0]            [15:0] y_i,
  output logic [WIDTH-1:0]            [15:0] z_o,
  input  logic [2:0]                         rnd_i,
  input  logic                               accumulate_i,
  input  logic [WIDTH-1:0]                   row_clk_gate_en_i,
  input  logic                               reg_enable_i,
  input  logic                               flush_i,
  output logic [WIDTH-1:0][HEIGHT-1:0][4:0]  status_o
);

  // Stage pipeline:
  //   edge s   : operand registers capture the stage inputs
  //   edge s+1 : exact aligned product-plus-addend is captured
  //   edge s+2 : rounded result and flags are captured
  //   edge s+3 : stage output register is updated
  // The following stage samples that output on edge s+4.
  logic [WIDTH-1:0][HEIGHT-1:0][15:0] a_q, b_q, c_q;
  logic [WIDTH-1:0][HEIGHT-1:0][2:0]  rnd_q;

  logic [WIDTH-1:0][HEIGHT-1:0][81:0] mag_q;
  logic [WIDTH-1:0][HEIGHT-1:0]       sign_q;
  logic [WIDTH-1:0][HEIGHT-1:0][2:0]  rnd_align_q;
  logic [WIDTH-1:0][HEIGHT-1:0]       special_q;
  logic [WIDTH-1:0][HEIGHT-1:0][15:0] special_value_q;
  logic [WIDTH-1:0][HEIGHT-1:0][4:0]  special_status_q;

  logic [WIDTH-1:0][HEIGHT-1:0][15:0] result_q;
  logic [WIDTH-1:0][HEIGHT-1:0][15:0] out_q;
  logic [WIDTH-1:0][HEIGHT-1:0][4:0]  status_q;

  logic [WIDTH-1:0] flush_seen_q;

  logic [WIDTH-1:0][HEIGHT-1:0][15:0] addend_d;

  logic [WIDTH-1:0][HEIGHT-1:0][81:0] align_mag_d;
  logic [WIDTH-1:0][HEIGHT-1:0]       align_sign_d;
  logic [WIDTH-1:0][HEIGHT-1:0]       align_special_d;
  logic [WIDTH-1:0][HEIGHT-1:0][15:0] align_special_value_d;
  logic [WIDTH-1:0][HEIGHT-1:0][4:0]  align_special_status_d;

  logic [WIDTH-1:0][HEIGHT-1:0][15:0] round_result_d;
  logic [WIDTH-1:0][HEIGHT-1:0][4:0]  round_status_d;

  generate
    for (genvar r = 0; r < WIDTH; r++) begin : g_row
      assign z_o[r] = out_q[r][HEIGHT-1];

      // flush_seen_q counts enabled ticks of the current flush assertion.
      // It is armed whenever flush is low, even if the row itself is gated.
      always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni) begin
          flush_seen_q[r] <= 1'b0;
        end else if (!flush_i) begin
          flush_seen_q[r] <= 1'b0;
        end else if (row_clk_gate_en_i[r] && reg_enable_i) begin
          if (!flush_seen_q[r])
            flush_seen_q[r] <= 1'b1;
        end
      end

      for (genvar k = 0; k < HEIGHT; k++) begin : g_stage
        if (k == 0) begin : g_seed
          // z_o is already registered, hence the extra feedback tick.
          assign addend_d[r][k] = accumulate_i
                                ? out_q[r][HEIGHT-1]
                                : y_i[r];
        end else begin : g_chain
          assign addend_d[r][k] = out_q[r][k-1];
        end

        fp16_fma_align_d_ai01 u_align (
          .a_i            (a_q[r][k]),
          .b_i            (b_q[r][k]),
          .c_i            (c_q[r][k]),
          .rnd_i          (rnd_q[r][k]),
          .mag_o          (align_mag_d[r][k]),
          .sign_o         (align_sign_d[r][k]),
          .special_o      (align_special_d[r][k]),
          .special_value_o(align_special_value_d[r][k]),
          .special_status_o(align_special_status_d[r][k])
        );

        fp16_fma_round_d_ai01 u_round (
          .mag_i          (mag_q[r][k]),
          .sign_i         (sign_q[r][k]),
          .rnd_i          (rnd_align_q[r][k]),
          .special_i      (special_q[r][k]),
          .special_value_i(special_value_q[r][k]),
          .special_status_i(special_status_q[r][k]),
          .result_o       (round_result_d[r][k]),
          .status_o       (round_status_d[r][k])
        );

        assign status_o[r][k] = status_q[r][k];

        always_ff @(posedge clk_i or negedge rst_ni) begin
          if (!rst_ni) begin
            a_q[r][k]              <= 16'd0;
            b_q[r][k]              <= 16'd0;
            c_q[r][k]              <= 16'd0;
            rnd_q[r][k]            <= 3'd0;
            mag_q[r][k]            <= 82'd0;
            sign_q[r][k]           <= 1'b0;
            rnd_align_q[r][k]      <= 3'd0;
            special_q[r][k]        <= 1'b0;
            special_value_q[r][k]  <= 16'd0;
            special_status_q[r][k] <= 5'd0;
            result_q[r][k]         <= 16'd0;
            out_q[r][k]            <= 16'd0;
            status_q[r][k]         <= 5'd0;
          end else if (row_clk_gate_en_i[r]) begin
            // A10 status timing is two enabled ticks from operand sampling.
            // C2 suspends it after the first enabled tick of a flush assertion.
            if (reg_enable_i) begin
              if (flush_i) begin
                if (!flush_seen_q[r])
                  status_q[r][k] <= round_status_d[r][k];
              end else begin
                status_q[r][k] <= round_status_d[r][k];
              end
            end

            if (flush_i) begin
              // flush_i has priority over reg_enable_i for the data registers.
              a_q[r][k]      <= 16'd0;
              b_q[r][k]      <= 16'd0;
              c_q[r][k]      <= 16'd0;
              rnd_q[r][k]    <= 3'd0;
              result_q[r][k] <= 16'd0;
              out_q[r][k]    <= 16'd0;

              // Preserve the in-flight flag state across a reg_enable_i freeze
              // so the first enabled flush tick still reports A10's operation.
              if (reg_enable_i) begin
                mag_q[r][k]            <= 82'd0;
                sign_q[r][k]           <= 1'b0;
                rnd_align_q[r][k]      <= 3'd0;
                special_q[r][k]        <= 1'b0;
                special_value_q[r][k]  <= 16'd0;
                special_status_q[r][k] <= 5'd0;
              end
            end else if (reg_enable_i) begin
              a_q[r][k]   <= x_i[r][k];
              b_q[r][k]   <= w_i[k];
              c_q[r][k]   <= addend_d[r][k];
              rnd_q[r][k] <= rnd_i;

              mag_q[r][k]            <= align_mag_d[r][k];
              sign_q[r][k]           <= align_sign_d[r][k];
              rnd_align_q[r][k]      <= rnd_q[r][k];
              special_q[r][k]        <= align_special_d[r][k];
              special_value_q[r][k]  <= align_special_value_d[r][k];
              special_status_q[r][k] <= align_special_status_d[r][k];

              result_q[r][k] <= round_result_d[r][k];
              out_q[r][k]    <= result_q[r][k];
            end
          end
        end
      end
    end
  endgenerate

endmodule


// -----------------------------------------------------------------------------
// Exact finite alignment for one fused multiply-add.
//
// A finite operand is represented as sig * 2**(sh-48), where sig is an
// integer.  The exact product-plus-addend is then an integer multiple of
// 2**-48.  The 82-bit fixed-point sum is exact for every binary16 operand.
// -----------------------------------------------------------------------------
module fp16_fma_align_d_ai01 (
  input  logic [15:0] a_i,
  input  logic [15:0] b_i,
  input  logic [15:0] c_i,
  input  logic [2:0]  rnd_i,
  output logic [81:0] mag_o,
  output logic        sign_o,
  output logic        special_o,
  output logic [15:0] special_value_o,
  output logic [4:0]  special_status_o
);

  logic        sa, sb, sc;
  logic [4:0]  ea, eb, ec;
  logic [9:0]  fa, fb, fc;
  logic        a_zero, b_zero, c_zero;
  logic        a_inf, b_inf, c_inf;
  logic        a_nan, b_nan, c_nan;
  logic        a_snan, b_snan, c_snan;
  logic        any_snan;
  logic [10:0] sig_a, sig_b, sig_c;
  logic        psign;

  logic [5:0]  ash, bsh, csh;
  logic [6:0]  pshift_ext;
  logic [5:0]  pshift;
  logic [21:0] product_sig;
  logic [81:0] prod_aligned;
  logic [81:0] c_aligned;

  always_comb begin
    sa = a_i[15];
    sb = b_i[15];
    sc = c_i[15];
    ea = a_i[14:10];
    eb = b_i[14:10];
    ec = c_i[14:10];
    fa = a_i[9:0];
    fb = b_i[9:0];
    fc = c_i[9:0];

    a_zero = (ea == 5'd0) && (fa == 10'd0);
    b_zero = (eb == 5'd0) && (fb == 10'd0);
    c_zero = (ec == 5'd0) && (fc == 10'd0);

    a_inf = (ea == 5'd31) && (fa == 10'd0);
    b_inf = (eb == 5'd31) && (fb == 10'd0);
    c_inf = (ec == 5'd31) && (fc == 10'd0);

    a_nan = (ea == 5'd31) && (fa != 10'd0);
    b_nan = (eb == 5'd31) && (fb != 10'd0);
    c_nan = (ec == 5'd31) && (fc != 10'd0);

    a_snan = a_nan && !fa[9];
    b_snan = b_nan && !fb[9];
    c_snan = c_nan && !fc[9];
    any_snan = a_snan || b_snan || c_snan;

    sig_a = (ea == 5'd0) ? {1'b0, fa} : {1'b1, fa};
    sig_b = (eb == 5'd0) ? {1'b0, fb} : {1'b1, fb};
    sig_c = (ec == 5'd0) ? {1'b0, fc} : {1'b1, fc};

    psign = sa ^ sb;

    mag_o            = 82'd0;
    sign_o           = 1'b0;
    special_o        = 1'b0;
    special_value_o  = 16'd0;
    special_status_o = 5'd0;

    ash         = 6'd0;
    bsh         = 6'd0;
    csh         = 6'd0;
    pshift_ext  = 7'd0;
    pshift      = 6'd0;
    product_sig = 22'd0;
    prod_aligned = 82'd0;
    c_aligned    = 82'd0;

    if (a_nan || b_nan || c_nan) begin
      special_o       = 1'b1;
      special_value_o = 16'h7E00;
      if (any_snan)
        special_status_o = 5'b01000;
    end else if ((a_inf && b_zero) || (b_inf && a_zero)) begin
      special_o        = 1'b1;
      special_value_o  = 16'h7E00;
      special_status_o = 5'b01000;
    end else if (a_inf || b_inf) begin
      special_o = 1'b1;
      if (c_inf && (sc != psign)) begin
        special_value_o  = 16'h7E00;
        special_status_o = 5'b01000;
      end else begin
        special_value_o = {psign, 5'd31, 10'd0};
      end
    end else if (c_inf) begin
      special_o       = 1'b1;
      special_value_o = {sc, 5'd31, 10'd0};
    end else begin
      // Finite exact product plus finite exact addend.
      ash = (ea == 5'd0) ? 6'd24 : ({1'b0, ea} + 6'd23);
      bsh = (eb == 5'd0) ? 6'd24 : ({1'b0, eb} + 6'd23);
      csh = (ec == 5'd0) ? 6'd24 : ({1'b0, ec} + 6'd23);

      pshift_ext = {1'b0, ash} + {1'b0, bsh} - 7'd48;
      pshift     = pshift_ext[5:0];

      product_sig  = {11'd0, sig_a} * {11'd0, sig_b};
      prod_aligned = {60'd0, product_sig} << pshift;
      c_aligned    = {71'd0, sig_c} << csh;

      if (psign == sc) begin
        mag_o  = prod_aligned + c_aligned;
        sign_o = psign;
      end else if (prod_aligned > c_aligned) begin
        mag_o  = prod_aligned - c_aligned;
        sign_o = psign;
      end else if (c_aligned > prod_aligned) begin
        mag_o  = c_aligned - prod_aligned;
        sign_o = sc;
      end else begin
        mag_o  = 82'd0;
        sign_o = (rnd_i == 3'd2);
      end
    end
  end

endmodule


// -----------------------------------------------------------------------------
// Single rounding of the exact magnitude produced by fp16_fma_align_d_ai01.
// -----------------------------------------------------------------------------
module fp16_fma_round_d_ai01 (
  input  logic [81:0] mag_i,
  input  logic        sign_i,
  input  logic [2:0]  rnd_i,
  input  logic        special_i,
  input  logic [15:0] special_value_i,
  input  logic [4:0]  special_status_i,
  output logic [15:0] result_o,
  output logic [4:0]  status_o
);

  logic [6:0]  msb;
  logic [81:0] norm;
  logic [11:0] q_base;
  logic [11:0] q_rounded;
  logic        tiny;
  logic        guard;
  logic        sticky;
  logic        nx;
  logic        round_up;
  logic [4:0]  exp_field;
  logic [9:0]  frac_field;

  function automatic [6:0] find_msb(input logic [81:0] v);
    logic [83:0] p;
    logic [3:0]  gi;
    logic [5:0]  g;
    logic [2:0]  bi;
    begin
      p = {2'b00, v};

      if      (|p[83:78]) gi = 4'd13;
      else if (|p[77:72]) gi = 4'd12;
      else if (|p[71:66]) gi = 4'd11;
      else if (|p[65:60]) gi = 4'd10;
      else if (|p[59:54]) gi = 4'd9;
      else if (|p[53:48]) gi = 4'd8;
      else if (|p[47:42]) gi = 4'd7;
      else if (|p[41:36]) gi = 4'd6;
      else if (|p[35:30]) gi = 4'd5;
      else if (|p[29:24]) gi = 4'd4;
      else if (|p[23:18]) gi = 4'd3;
      else if (|p[17:12]) gi = 4'd2;
      else if (|p[11:6])  gi = 4'd1;
      else                gi = 4'd0;

      g = p[(gi * 6) +: 6];

      casez (g)
        6'b1?????: bi = 3'd5;
        6'b01????: bi = 3'd4;
        6'b001???: bi = 3'd3;
        6'b0001??: bi = 3'd2;
        6'b00001?: bi = 3'd1;
        default:   bi = 3'd0;
      endcase

      find_msb = (gi * 7'd6) + bi;
    end
  endfunction

  always_comb begin
    result_o = 16'd0;
    status_o = 5'd0;

    msb       = 7'd0;
    norm      = 82'd0;
    q_base    = 12'd0;
    q_rounded = 12'd0;
    tiny      = 1'b0;
    guard     = 1'b0;
    sticky    = 1'b0;
    nx        = 1'b0;
    round_up  = 1'b0;
    exp_field = 5'd0;
    frac_field = 10'd0;

    if (special_i) begin
      result_o = special_value_i;
      status_o = special_status_i;
    end else if (mag_i == 82'd0) begin
      result_o = {sign_i, 15'd0};
      status_o = 5'd0;
    end else begin
      msb = find_msb(mag_i);

      if (msb < 7'd34) begin
        // Below 2^-14: the target quantum is the fixed subnormal quantum.
        tiny   = 1'b1;
        q_base = {2'b00, mag_i[33:24]};
        guard  = mag_i[23];
        sticky = |mag_i[22:0];
      end else begin
        // Normalise so the leading one is at bit 81.
        norm   = mag_i << (7'd81 - msb);
        q_base = {1'b0, norm[81:71]};
        guard  = norm[70];
        sticky = |norm[69:0];
      end

      nx = guard | sticky;

      case (rnd_i)
        3'd0: round_up = guard & (sticky | q_base[0]); // RNE
        3'd1: round_up = 1'b0;                        // RTZ
        3'd2: round_up = sign_i & nx;                 // RDN
        3'd3: round_up = !sign_i & nx;                // RUP
        3'd4: round_up = guard;                       // RMM
        default: round_up = guard & (sticky | q_base[0]);
      endcase

      q_rounded = q_base + {11'd0, round_up};

      if (tiny) begin
        if (q_rounded == 12'd0)
          result_o = {sign_i, 15'd0};
        else if (q_rounded[10])
          result_o = {sign_i, 5'd1, 10'd0};
        else
          result_o = {sign_i, 5'd0, q_rounded[9:0]};

        status_o = nx ? 5'b00011 : 5'b00000;
      end else if ((msb > 7'd63) ||
                   ((msb == 7'd63) && q_rounded[11])) begin
        // Overflow.  Delivered values are tabulated by A5.
        if (!sign_i) begin
          case (rnd_i)
            3'd1, 3'd2: result_o = 16'h7BFF;
            default:    result_o = 16'h7C00;
          endcase
        end else begin
          case (rnd_i)
            3'd1, 3'd3: result_o = 16'hFBFF;
            default:    result_o = 16'hFC00;
          endcase
        end
        status_o = 5'b00101;
      end else begin
        if (q_rounded[11]) begin
          exp_field  = msb - 7'd32;
          frac_field = 10'd0;
        end else begin
          exp_field  = msb - 7'd33;
          frac_field = q_rounded[9:0];
        end
        result_o = {sign_i, exp_field, frac_field};
        status_o = {4'b0000, nx};
      end
    end
  end

endmodule
