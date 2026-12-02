// =============================================================================
// fp_multifmt_fma.sv
//
// Fully combinational, lane-parallel fused multiply-add for FP32/FP16/BF16.
// The fixed-point alignment window uses at most 4*p active bits per format:
// 96 bits for FP32, 44 for FP16, and 32 for BF16.  The shared vector is sized
// for FP32; the upper bits remain zero for the narrower formats.
// =============================================================================

module fp_multifmt_fma #(
  parameter int unsigned WIDTH = 64        // {32, 64}
) (
  input  logic             clk_i,
  input  logic             rst_ni,         // active low

  // ---- operation in ---------------------------------------------------------
  input  logic             in_valid_i,
  output logic             in_ready_o,
  input  logic [1:0]       fmt_i,          // 0 = FP32, 1 = FP16, 2 = BF16
  input  logic             vec_i,          // 1 = packed SIMD lanes
  input  logic [WIDTH-1:0] a_i,
  input  logic [WIDTH-1:0] b_i,
  input  logic [WIDTH-1:0] c_i,
  input  logic [2:0]       rnd_i,          // 0 RNE, 1 RTZ, 2 RDN, 3 RUP, 4 RMM

  // ---- result out -----------------------------------------------------------
  output logic             out_valid_o,
  input  logic             out_ready_i,
  output logic [WIDTH-1:0] result_o,
  output logic [4:0]       flags_o         // {NV, DZ, OF, UF, NX}
);

  // ---------------------------------------------------------------------------
  // One lane.  The return value is {NV, DZ, OF, UF, NX, result[31:0]}.
  // For FP16/BF16 the result occupies the low 16 bits.
  // ---------------------------------------------------------------------------
  function automatic [36:0] fma_lane(
    input logic [31:0] a,
    input logic [31:0] b,
    input logic [31:0] c,
    input logic [1:0]  fmt,
    input logic [2:0]  rnd
  );
    logic [31:0] res32;
    logic        nv, of, uf, nx;
    logic [31:0] nan_res;

    logic        sa, sb, sc;
    logic [7:0]  ea_f, eb_f, ec_f;
    logic [7:0]  exp_ones;
    logic [22:0] fa, fb, fc;
    logic        quiet_a, quiet_b, quiet_c;

    logic        a_zero, b_zero, c_zero;
    logic        a_inf, b_inf, c_inf;
    logic        a_nan, b_nan, c_nan;
    logic        a_snan, b_snan, c_snan;

    integer      p, bias, emax, emin, l_span;
    logic [23:0] sig_a, sig_b, sig_c;
    integer      exp_a, exp_b, exp_c;

    logic        prod_sign;
    logic [47:0] prod_sig;
    integer      prod_exp_i, add_exp_i;

    logic [47:0] big_sig, small_sig;
    logic        big_sign, small_sign;
    integer      emax_exp, exp_diff;

    logic [95:0] big_mag, small_mag;
    logic [95:0] small_ext, restored;
    logic [95:0] m_int;
    logic [5:0]  d_short, l_short, sh_short;
    integer      sh;
    logic        rem;

    logic        delta, sign_sum;
    logic        zsign, exact_zero;

    integer      f_exp, h, eval, qexp, shift_amt;
    logic [6:0]  sh_round, left_shift;
    logic [96:0] t_val;
    logic [96:0] min_normal_sig;
    logic        guard, sticky, discard, round_inc;
    logic        overflow_now, round_carry;
    logic [7:0]  exp_out;

    integer      i;

    begin
      // Defaults keep every path of this combinational function assigned.
      res32         = 32'd0;
      nv            = 1'b0;
      of            = 1'b0;
      uf            = 1'b0;
      nx            = 1'b0;
      nan_res       = 32'd0;

      sa            = 1'b0;
      sb            = 1'b0;
      sc            = 1'b0;
      ea_f          = 8'd0;
      eb_f          = 8'd0;
      ec_f          = 8'd0;
      exp_ones      = 8'hff;
      fa            = 23'd0;
      fb            = 23'd0;
      fc            = 23'd0;
      quiet_a       = 1'b0;
      quiet_b       = 1'b0;
      quiet_c       = 1'b0;

      p             = 24;
      bias          = 127;
      emax          = 127;
      emin          = -126;
      l_span        = 46;

      sig_a         = 24'd0;
      sig_b         = 24'd0;
      sig_c         = 24'd0;
      exp_a         = 0;
      exp_b         = 0;
      exp_c         = 0;

      prod_sign     = 1'b0;
      prod_sig      = 48'd0;
      prod_exp_i    = 0;
      add_exp_i     = 0;

      big_sig       = 48'd0;
      small_sig     = 48'd0;
      big_sign      = 1'b0;
      small_sign    = 1'b0;
      emax_exp      = 0;
      exp_diff      = 0;

      big_mag       = 96'd0;
      small_mag     = 96'd0;
      small_ext     = 96'd0;
      restored      = 96'd0;
      m_int         = 96'd0;
      d_short       = 6'd0;
      l_short       = 6'd0;
      sh_short      = 6'd0;
      sh            = 0;
      rem           = 1'b0;

      delta         = 1'b0;
      sign_sum      = 1'b0;
      zsign         = 1'b0;
      exact_zero    = 1'b0;

      f_exp         = 0;
      h             = 0;
      eval          = 0;
      qexp          = 0;
      shift_amt     = 0;
      sh_round      = 7'd0;
      left_shift    = 7'd0;
      t_val         = 97'd0;
      min_normal_sig= 97'd0;
      guard         = 1'b0;
      sticky        = 1'b0;
      discard       = 1'b0;
      round_inc     = 1'b0;
      overflow_now  = 1'b0;
      round_carry   = 1'b0;
      exp_out       = 8'd0;
      i             = 0;

      // -----------------------------------------------------------------------
      // Format decode.  A finite nonzero value is sig * 2^exp, where sig is a
      // p-bit integer including the implicit bit for normals.
      // -----------------------------------------------------------------------
      case (fmt)
        2'd0: begin
          sa       = a[31];
          sb       = b[31];
          sc       = c[31];
          ea_f     = a[30:23];
          eb_f     = b[30:23];
          ec_f     = c[30:23];
          fa       = a[22:0];
          fb       = b[22:0];
          fc       = c[22:0];
          quiet_a  = a[22];
          quiet_b  = b[22];
          quiet_c  = c[22];
          p        = 24;
          bias     = 127;
          emax     = 127;
          emin     = -126;
          l_span   = 46;
          exp_ones = 8'hff;
          nan_res  = 32'h7fc00000;
        end

        2'd1: begin
          sa       = a[15];
          sb       = b[15];
          sc       = c[15];
          ea_f     = {3'd0, a[14:10]};
          eb_f     = {3'd0, b[14:10]};
          ec_f     = {3'd0, c[14:10]};
          fa       = {13'd0, a[9:0]};
          fb       = {13'd0, b[9:0]};
          fc       = {13'd0, c[9:0]};
          quiet_a  = a[9];
          quiet_b  = b[9];
          quiet_c  = c[9];
          p        = 11;
          bias     = 15;
          emax     = 15;
          emin     = -14;
          l_span   = 20;
          exp_ones = 8'h1f;
          nan_res  = 32'h00007e00;
        end

        default: begin
          sa       = a[15];
          sb       = b[15];
          sc       = c[15];
          ea_f     = a[14:7];
          eb_f     = b[14:7];
          ec_f     = c[14:7];
          fa       = {16'd0, a[6:0]};
          fb       = {16'd0, b[6:0]};
          fc       = {16'd0, c[6:0]};
          quiet_a  = a[6];
          quiet_b  = b[6];
          quiet_c  = c[6];
          p        = 8;
          bias     = 127;
          emax     = 127;
          emin     = -126;
          l_span   = 14;
          exp_ones = 8'hff;
          nan_res  = 32'h00007fc0;
        end
      endcase

      a_zero = (ea_f == 8'd0) && (fa == 23'd0);
      b_zero = (eb_f == 8'd0) && (fb == 23'd0);
      c_zero = (ec_f == 8'd0) && (fc == 23'd0);

      a_inf  = (ea_f == exp_ones) && (fa == 23'd0);
      b_inf  = (eb_f == exp_ones) && (fb == 23'd0);
      c_inf  = (ec_f == exp_ones) && (fc == 23'd0);

      a_nan  = (ea_f == exp_ones) && (fa != 23'd0);
      b_nan  = (eb_f == exp_ones) && (fb != 23'd0);
      c_nan  = (ec_f == exp_ones) && (fc != 23'd0);

      a_snan = a_nan && !quiet_a;
      b_snan = b_nan && !quiet_b;
      c_snan = c_nan && !quiet_c;

      if (ea_f == 8'd0) begin
        sig_a = {1'b0, fa};
        exp_a = emin - (p - 1);
      end else begin
        sig_a = {1'b0, fa};
        sig_a[p-1] = 1'b1;
        exp_a = ea_f;
        exp_a = exp_a - bias - (p - 1);
      end

      if (eb_f == 8'd0) begin
        sig_b = {1'b0, fb};
        exp_b = emin - (p - 1);
      end else begin
        sig_b = {1'b0, fb};
        sig_b[p-1] = 1'b1;
        exp_b = eb_f;
        exp_b = exp_b - bias - (p - 1);
      end

      if (ec_f == 8'd0) begin
        sig_c = {1'b0, fc};
        exp_c = emin - (p - 1);
      end else begin
        sig_c = {1'b0, fc};
        sig_c[p-1] = 1'b1;
        exp_c = ec_f;
        exp_c = exp_c - bias - (p - 1);
      end

      // -----------------------------------------------------------------------
      // NaN, infinity, and invalid-operation handling.
      // -----------------------------------------------------------------------
      if (a_snan || b_snan || c_snan) begin
        nv    = 1'b1;
        res32 = nan_res;
      end else if ((a_inf && b_zero) || (b_inf && a_zero)) begin
        // 0 * infinity is invalid regardless of c, including a quiet-NaN c.
        nv    = 1'b1;
        res32 = nan_res;
      end else if (a_nan || b_nan) begin
        res32 = nan_res;
      end else if (c_nan) begin
        res32 = nan_res;
      end else if (a_inf || b_inf) begin
        if (c_inf && (sc != (sa ^ sb))) begin
          nv    = 1'b1;
          res32 = nan_res;
        end else begin
          case (fmt)
            2'd0:    res32 = {sa ^ sb, 8'hff, 23'd0};
            2'd1:    res32 = {16'd0, (sa ^ sb), 5'h1f, 10'd0};
            default: res32 = {16'd0, (sa ^ sb), 8'hff, 7'd0};
          endcase
        end
      end else if (c_inf) begin
        case (fmt)
          2'd0:    res32 = {sc, 8'hff, 23'd0};
          2'd1:    res32 = {16'd0, sc, 5'h1f, 10'd0};
          default: res32 = {16'd0, sc, 8'hff, 7'd0};
        endcase
      end else begin
        // ---------------------------------------------------------------------
        // Finite fused path.  The exact product is never rounded.
        // ---------------------------------------------------------------------
        prod_sign  = sa ^ sb;
        prod_sig   = sig_a * sig_b;
        prod_exp_i = exp_a + exp_b;
        add_exp_i  = exp_c;

        // A zero term is placed on the other term's exponent grid.  This avoids
        // letting a meaningless zero-term exponent drive the aligner.
        if (prod_sig == 48'd0)
          prod_exp_i = add_exp_i;
        if (sig_c == 24'd0)
          add_exp_i = prod_exp_i;

        if (prod_exp_i >= add_exp_i) begin
          big_sig    = prod_sig;
          big_sign   = prod_sign;
          small_sig  = {24'd0, sig_c};
          small_sign = sc;
          emax_exp   = prod_exp_i;
          exp_diff   = prod_exp_i - add_exp_i;
        end else begin
          big_sig    = {24'd0, sig_c};
          big_sign   = sc;
          small_sig  = prod_sig;
          small_sign = prod_sign;
          emax_exp   = add_exp_i;
          exp_diff   = add_exp_i - prod_exp_i;
        end

        // ---------------------------------------------------------------------
        // Exact common-grid alignment.  If the exponent difference exceeds
        // l_span, the larger term is kept with l_span guard bits and the
        // smaller term is shifted right.  Only a nonzero fractional remainder
        // is needed below the retained integer window.
        // ---------------------------------------------------------------------
        if (exp_diff <= l_span) begin
          f_exp     = emax_exp - exp_diff;
          d_short   = exp_diff;
          big_mag   = {48'd0, big_sig} << d_short;
          small_mag = {48'd0, small_sig};
          rem       = 1'b0;
        end else begin
          f_exp     = emax_exp - l_span;
          l_short   = l_span;
          big_mag   = {48'd0, big_sig} << l_short;
          small_ext = {48'd0, small_sig};
          sh        = exp_diff - l_span;

          if (sh >= 48) begin
            small_mag = 96'd0;
            rem       = (small_sig != 48'd0);
          end else begin
            sh_short  = sh;
            small_mag = small_ext >> sh_short;
            restored  = small_mag << sh_short;
            rem       = (restored != small_ext);
          end
        end

        // ---------------------------------------------------------------------
        // Signed sum.  The exact magnitude is (m_int + delta_fraction)*2^f_exp,
        // where delta_fraction is zero when delta=0 and lies strictly between
        // zero and one when delta=1.
        // ---------------------------------------------------------------------
        if (big_sign == small_sign) begin
          m_int    = big_mag + small_mag;
          delta    = rem;
          sign_sum = big_sign;
        end else if (!rem) begin
          delta = 1'b0;
          if (big_mag > small_mag) begin
            m_int    = big_mag - small_mag;
            sign_sum = big_sign;
          end else if (small_mag > big_mag) begin
            m_int    = small_mag - big_mag;
            sign_sum = small_sign;
          end else begin
            m_int    = 96'd0;
            sign_sum = big_sign;
          end
        end else begin
          delta = 1'b1;
          if (big_mag > small_mag) begin
            // B - (A+r) = (B-A-1) + (1-r)
            m_int    = big_mag - small_mag - 96'd1;
            sign_sum = big_sign;
          end else if (small_mag > big_mag) begin
            // (A+r) - B = (A-B) + r
            m_int    = small_mag - big_mag;
            sign_sum = small_sign;
          end else begin
            // The exact result is a fraction of one common-grid unit.
            m_int    = 96'd0;
            sign_sum = small_sign;
          end
        end

        if ((m_int == 96'd0) && !delta) begin
          exact_zero = 1'b1;
          if (big_sign != small_sign)
            zsign = (rnd == 3'd2);       // exact cancellation: -0 only for RDN
          else
            zsign = big_sign;            // equal-signed zeros
        end

        if (exact_zero) begin
          case (fmt)
            2'd0:    res32 = {zsign, 31'd0};
            default: res32 = {16'd0, zsign, 15'd0};
          endcase
        end else if (m_int == 96'd0) begin
          // Reachable only for a nonzero result far below one subnormal quantum.
          nx = 1'b1;
          uf = 1'b1;
          if (((rnd == 3'd3) && !sign_sum) ||
              ((rnd == 3'd2) &&  sign_sum)) begin
            case (fmt)
              2'd0:    res32 = {sign_sum, 31'd1};
              default: res32 = {16'd0, sign_sum, 15'd1};
            endcase
          end else begin
            case (fmt)
              2'd0:    res32 = {sign_sum, 31'd0};
              default: res32 = {16'd0, sign_sum, 15'd0};
            endcase
          end
        end else begin
          // -------------------------------------------------------------------
          // Normalize and round once.
          // -------------------------------------------------------------------
          h = 0;
          for (i = 0; i < 96; i = i + 1) begin
            if (m_int[i])
              h = i;
          end

          eval = f_exp + h;
          overflow_now = 1'b0;

          if (eval > emax) begin
            overflow_now = 1'b1;
          end else begin
            if (eval < emin)
              qexp = emin - (p - 1);       // fixed subnormal quantum
            else
              qexp = eval - (p - 1);       // p-bit normal quantum

            shift_amt = qexp - f_exp;
            t_val     = 97'd0;
            guard     = 1'b0;
            sticky    = delta;

            if (shift_amt > 0) begin
              if (shift_amt > 96) begin
                t_val  = 97'd0;
                guard  = 1'b0;
                sticky = delta | (|m_int);
              end else begin
                sh_round = shift_amt;
                t_val    = {1'b0, m_int} >> sh_round;
                guard    = m_int[sh_round - 7'd1];
                sticky   = delta;
                for (i = 0; i < 96; i = i + 1) begin
                  if (i < (sh_round - 7'd1))
                    sticky = sticky | m_int[i];
                end
              end
            end else begin
              if (shift_amt < 0) begin
                if ((-shift_amt) < 97) begin
                  left_shift = -shift_amt;
                  t_val      = {1'b0, m_int} << left_shift;
                end else begin
                  t_val = 97'd0;
                end
              end else begin
                t_val = {1'b0, m_int};
              end
              guard  = 1'b0;
              sticky = delta;
            end

            discard = guard | sticky;
            nx      = discard;

            case (rnd)
              3'd0: round_inc = guard & (sticky | t_val[0]); // RNE
              3'd1: round_inc = 1'b0;                        // RTZ
              3'd2: round_inc = sign_sum & discard;          // RDN
              3'd3: round_inc = (!sign_sum) & discard;       // RUP
              3'd4: round_inc = guard;                       // RMM
              default: round_inc = 1'b0;
            endcase

            t_val = t_val + round_inc;

            if (eval < emin) begin
              // Subnormal or zero delivered result.
              case (fmt)
                2'd0: begin
                  min_normal_sig = 97'd8388608; // 2^23
                  res32 = {sign_sum, t_val[30:0]};
                end
                2'd1: begin
                  min_normal_sig = 97'd1024;    // 2^10
                  res32 = {16'd0, sign_sum, t_val[14:0]};
                end
                default: begin
                  min_normal_sig = 97'd128;     // 2^7
                  res32 = {16'd0, sign_sum, t_val[14:0]};
                end
              endcase

              // A7a: UF iff inexact and the delivered exponent field is zero.
              if (t_val < min_normal_sig)
                uf = nx;
              else
                uf = 1'b0;
            end else begin
              // Normal result.  A carry out of the p-bit significand moves the
              // result into the next binade.
              case (fmt)
                2'd0:    round_carry = t_val[24];
                2'd1:    round_carry = t_val[11];
                default: round_carry = t_val[8];
              endcase

              if (round_carry) begin
                t_val = t_val >> 1;
                eval  = eval + 1;
              end

              if (eval > emax) begin
                overflow_now = 1'b1;
              end else begin
                exp_out = eval + bias;
                case (fmt)
                  2'd0:    res32 = {sign_sum, exp_out, t_val[22:0]};
                  2'd1:    res32 = {16'd0, sign_sum, exp_out[4:0], t_val[9:0]};
                  default: res32 = {16'd0, sign_sum, exp_out, t_val[6:0]};
                endcase
                uf = 1'b0;
              end
            end
          end

          if (overflow_now) begin
            // Overflow always sets NX.  The delivered value is infinity for
            // nearest modes and for a directed mode pointing away from zero;
            // otherwise it is the largest finite magnitude.
            if ((rnd == 3'd0) || (rnd == 3'd4) ||
                ((rnd == 3'd3) && !sign_sum) ||
                ((rnd == 3'd2) &&  sign_sum)) begin
              case (fmt)
                2'd0:    res32 = {sign_sum, 8'hff, 23'd0};
                2'd1:    res32 = {16'd0, sign_sum, 5'h1f, 10'd0};
                default: res32 = {16'd0, sign_sum, 8'hff, 7'd0};
              endcase
            end else begin
              case (fmt)
                2'd0:    res32 = {sign_sum, 8'hfe, 23'h7fffff};
                2'd1:    res32 = {16'd0, sign_sum, 5'h1e, 10'h3ff};
                default: res32 = {16'd0, sign_sum, 8'hfe, 7'h7f};
              endcase
            end
            of = 1'b1;
            nx = 1'b1;
            uf = 1'b0;
          end
        end
      end

      fma_lane = {nv, 1'b0, of, uf, nx, res32};
    end
  endfunction

  // ---------------------------------------------------------------------------
  // Lane replication.  There are WIDTH/16 physical lane slots; a 32-bit
  // operation uses the first WIDTH/32 of them, and a 16-bit operation uses all.
  // ---------------------------------------------------------------------------
  logic [63:0] a_pad, b_pad, c_pad;
  logic [63:0] result_pad;
  logic [4:0]  flags_accum;

  logic [63:0] lane_a, lane_b, lane_c;
  logic [36:0] lane_pkg;
  logic [63:0] lane_res_shift;
  logic [63:0] lane_mask_shift;
  logic        lane_active;
  integer      lane_shift;
  integer      k;

  always_comb begin
    // Permitted combinational handshake paths only.
    in_ready_o  = out_ready_i;
    out_valid_o = in_valid_i;

    a_pad = a_i;
    b_pad = b_i;
    c_pad = c_i;

    result_pad   = {64{1'b1}};
    flags_accum  = 5'd0;
    lane_a       = 64'd0;
    lane_b       = 64'd0;
    lane_c       = 64'd0;
    lane_pkg     = 37'd0;
    lane_res_shift  = 64'd0;
    lane_mask_shift = 64'd0;
    lane_active  = 1'b0;
    lane_shift   = 0;

    for (k = 0; k < (WIDTH/16); k = k + 1) begin
      if (fmt_i == 2'd0) begin
        lane_a = a_pad >> (k*32);
        lane_b = b_pad >> (k*32);
        lane_c = c_pad >> (k*32);
      end else begin
        lane_a = {48'd0, a_pad[k*16 +: 16]};
        lane_b = {48'd0, b_pad[k*16 +: 16]};
        lane_c = {48'd0, c_pad[k*16 +: 16]};
      end

      lane_pkg = fma_lane(lane_a[31:0], lane_b[31:0], lane_c[31:0],
                          fmt_i, rnd_i);

      lane_active = vec_i | (k == 0);

      if (fmt_i == 2'd0) begin
        if (k >= (WIDTH/32))
          lane_active = 1'b0;
        lane_res_shift  = {32'd0, lane_pkg[31:0]};
        lane_mask_shift = 64'h00000000ffffffff;
        lane_shift      = k*32;
      end else begin
        lane_res_shift  = {48'd0, lane_pkg[15:0]};
        lane_mask_shift = 64'h000000000000ffff;
        lane_shift      = k*16;
      end

      if (lane_active) begin
        result_pad = (result_pad & ~(lane_mask_shift << lane_shift)) |
                     ((lane_res_shift & lane_mask_shift) << lane_shift);
        flags_accum = flags_accum | lane_pkg[36:32];
      end
    end

    result_o = result_pad[WIDTH-1:0];
    flags_o  = flags_accum;
  end

endmodule
