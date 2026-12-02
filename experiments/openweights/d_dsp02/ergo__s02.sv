module fp32_fma_ii1 (
    input  logic        clk,
    input  logic        rst_n,

    input  logic        in_valid,
    output logic        in_ready,
    input  logic [31:0] a,
    input  logic [31:0] b,
    input  logic [31:0] c,
    input  logic [2:0]  rnd_mode,

    output logic        out_valid,
    input  logic        out_ready,
    output logic [31:0] result,
    output logic        flag_invalid,
    output logic        flag_overflow,
    output logic        flag_underflow,
    output logic        flag_inexact
);

  localparam logic [1:0] SP_FINITE = 2'd0;
  localparam logic [1:0] SP_NAN    = 2'd1;
  localparam logic [1:0] SP_INF    = 2'd2;

  logic valid1, valid2, valid3;
  logic pipe_advance;

  // Stage 1: decoded operands, exact product, and special-case classification.
  logic [47:0]        s1_p_sig;
  logic signed [11:0] s1_p_scale;
  logic               s1_p_sign;
  logic               s1_p_zero;
  logic [23:0]        s1_c_sig;
  logic signed [11:0] s1_c_scale;
  logic               s1_c_sign;
  logic               s1_c_zero;
  logic [1:0]         s1_special;
  logic               s1_special_sign;
  logic               s1_invalid;
  logic [2:0]         s1_rnd;

  // Stage 2: exact sign-magnitude sum in a 96-bit window plus sticky.
  logic [95:0]        s2_N;
  logic signed [11:0] s2_q;
  logic               s2_sign;
  logic               s2_sticky;
  logic [1:0]         s2_special;
  logic               s2_invalid;
  logic [2:0]         s2_rnd;

  // Decode/classify temporaries.
  logic [23:0]        dec_a_sig, dec_b_sig, dec_c_sig;
  logic signed [11:0] dec_a_scale, dec_b_scale, dec_c_scale, dec_p_scale;
  logic [47:0]        dec_p_sig;
  logic               dec_p_zero, dec_c_zero;
  logic               dec_a_zero, dec_b_zero;
  logic               dec_a_inf, dec_b_inf, dec_c_inf;
  logic               dec_a_nan, dec_b_nan, dec_c_nan;
  logic               dec_a_snan, dec_b_snan, dec_c_snan;
  logic               dec_any_nan, dec_any_snan;
  logic               dec_prod_inf, dec_invalid_mul, dec_sp;
  logic [1:0]         dec_special;
  logic               dec_special_sign, dec_invalid;

  // Alignment/addition temporaries.
  logic [95:0]        align_N, align_ma, align_mb, align_other_ext;
  logic [47:0]        align_other_sig48;
  logic               align_sticky, align_sign, align_f;
  logic               align_base_sign, align_other_sign;
  logic signed [11:0] align_q;
  logic [1:0]         align_special;
  logic               align_invalid;
  logic [2:0]         align_rnd;
  logic [11:0]        align_diff;
  logic [6:0]         align_sh;

  // Normalize/round temporaries.
  logic [31:0]        res_d;
  logic               flag_invalid_d, flag_overflow_d;
  logic               flag_underflow_d, flag_inexact_d;
  logic [6:0]         msb_idx;
  integer             msb_int;
  integer             exp_work;
  integer             r_calc;
  logic [6:0]         shift_r;
  logic [4:0]         shift_l;
  logic [6:0]         lower_sh;
  logic [95:0]        round_shift_tmp;
  logic [23:0]        kept24;
  logic               guard, lower, any_disc, round_up;
  logic [24:0]        sig_round;
  logic [7:0]         out_exp;
  logic [22:0]        out_frac;

  function automatic [6:0] msb_index(input logic [95:0] x);
    integer j;
    begin
      msb_index = 7'd0;
      for (j = 0; j < 96; j = j + 1) begin
        if (x[j]) msb_index = j[6:0];
      end
    end
  endfunction

  // --------------------------------------------------------------------------
  // Stage 1 combinational logic
  // --------------------------------------------------------------------------
  always_comb begin
    dec_a_sig   = {1'b0, a[22:0]};
    dec_a_scale = 12'sd1 - 12'sd150;
    if (a[30:23] != 8'd0) begin
      dec_a_sig   = {1'b1, a[22:0]};
      dec_a_scale = $signed({1'b0, a[30:23]}) - 12'sd150;
    end

    dec_b_sig   = {1'b0, b[22:0]};
    dec_b_scale = 12'sd1 - 12'sd150;
    if (b[30:23] != 8'd0) begin
      dec_b_sig   = {1'b1, b[22:0]};
      dec_b_scale = $signed({1'b0, b[30:23]}) - 12'sd150;
    end

    dec_c_sig   = {1'b0, c[22:0]};
    dec_c_scale = 12'sd1 - 12'sd150;
    if (c[30:23] != 8'd0) begin
      dec_c_sig   = {1'b1, c[22:0]};
      dec_c_scale = $signed({1'b0, c[30:23]}) - 12'sd150;
    end

    dec_p_sig   = {24'b0, dec_a_sig} * {24'b0, dec_b_sig};
    dec_p_scale = dec_a_scale + dec_b_scale;
    dec_p_zero  = (dec_a_sig == 24'd0) | (dec_b_sig == 24'd0);
    dec_c_zero  = (dec_c_sig == 24'd0);

    dec_a_zero = (a[30:23] == 8'd0) && (a[22:0] == 23'd0);
    dec_b_zero = (b[30:23] == 8'd0) && (b[22:0] == 23'd0);

    dec_a_inf = (a[30:23] == 8'hff) && (a[22:0] == 23'd0);
    dec_b_inf = (b[30:23] == 8'hff) && (b[22:0] == 23'd0);
    dec_c_inf = (c[30:23] == 8'hff) && (c[22:0] == 23'd0);

    dec_a_nan = (a[30:23] == 8'hff) && (a[22:0] != 23'd0);
    dec_b_nan = (b[30:23] == 8'hff) && (b[22:0] != 23'd0);
    dec_c_nan = (c[30:23] == 8'hff) && (c[22:0] != 23'd0);

    dec_a_snan = dec_a_nan && !a[22];
    dec_b_snan = dec_b_nan && !b[22];
    dec_c_snan = dec_c_nan && !c[22];

    dec_any_nan  = dec_a_nan | dec_b_nan | dec_c_nan;
    dec_any_snan = dec_a_snan | dec_b_snan | dec_c_snan;
    dec_prod_inf = dec_a_inf | dec_b_inf;
    dec_invalid_mul = (dec_a_zero & dec_b_inf) |
                      (dec_b_zero & dec_a_inf);
    dec_sp = a[31] ^ b[31];

    dec_invalid = dec_any_snan | dec_invalid_mul;
    if (!dec_any_nan && dec_prod_inf && dec_c_inf &&
        (dec_sp != c[31])) begin
      dec_invalid = 1'b1;
    end

    dec_special      = SP_FINITE;
    dec_special_sign = 1'b0;
    if (dec_any_nan) begin
      dec_special = SP_NAN;
    end else if (dec_invalid_mul) begin
      dec_special = SP_NAN;
    end else if (dec_prod_inf && dec_c_inf && (dec_sp != c[31])) begin
      dec_special = SP_NAN;
    end else if (dec_prod_inf) begin
      dec_special      = SP_INF;
      dec_special_sign = dec_sp;
    end else if (dec_c_inf) begin
      dec_special      = SP_INF;
      dec_special_sign = c[31];
    end
  end

  // --------------------------------------------------------------------------
  // Stage 2 combinational logic: align and add exact magnitudes.
  // --------------------------------------------------------------------------
  always_comb begin
    align_N           = 96'd0;
    align_q           = 12'sd0;
    align_sign        = s1_special_sign;
    align_sticky      = 1'b0;
    align_special     = s1_special;
    align_invalid     = s1_invalid;
    align_rnd         = s1_rnd;
    align_ma          = 96'd0;
    align_mb          = 96'd0;
    align_other_ext   = 96'd0;
    align_other_sig48 = 48'd0;
    align_base_sign   = 1'b0;
    align_other_sign  = 1'b0;
    align_diff        = 12'd0;
    align_sh          = 7'd0;
    align_f           = 1'b0;

    if (s1_special == SP_FINITE) begin
      if (s1_p_zero && s1_c_zero) begin
        align_N = 96'd0;
        if (s1_p_sign == s1_c_sign)
          align_sign = s1_p_sign;
        else
          align_sign = (s1_rnd == 3'd2);
      end else if (s1_p_zero) begin
        align_N    = {24'b0, s1_c_sig, 48'b0};
        align_q    = s1_c_scale - 12'sd48;
        align_sign = s1_c_sign;
      end else if (s1_c_zero) begin
        align_N    = {s1_p_sig, 48'b0};
        align_q    = s1_p_scale - 12'sd48;
        align_sign = s1_p_sign;
      end else begin
        if (s1_p_scale >= s1_c_scale) begin
          align_diff        = s1_p_scale - s1_c_scale;
          align_q           = s1_p_scale - 12'sd48;
          align_ma          = {s1_p_sig, 48'b0};
          align_other_ext   = {72'b0, s1_c_sig};
          align_other_sig48 = {24'b0, s1_c_sig};
          align_base_sign   = s1_p_sign;
          align_other_sign  = s1_c_sign;
        end else begin
          align_diff        = s1_c_scale - s1_p_scale;
          align_q           = s1_c_scale - 12'sd48;
          align_ma          = {24'b0, s1_c_sig, 48'b0};
          align_other_ext   = {48'b0, s1_p_sig};
          align_other_sig48 = s1_p_sig;
          align_base_sign   = s1_c_sign;
          align_other_sign  = s1_p_sign;
        end

        if (align_diff <= 12'd48) begin
          align_sh = 7'd48 - align_diff[6:0];
          align_mb = align_other_ext << align_sh;
          align_f  = 1'b0;
        end else if (align_diff >= 12'd96) begin
          align_mb = 96'd0;
          align_f  = |align_other_sig48;
        end else begin
          align_sh = align_diff[6:0] - 7'd48;
          align_mb = align_other_ext >> align_sh;
          align_f  = |(align_other_sig48 &
                       ((48'h1 << align_sh) - 48'd1));
        end

        if (align_base_sign == align_other_sign) begin
          align_N      = align_ma + align_mb;
          align_sticky = align_f;
          align_sign   = align_base_sign;
        end else if (align_f) begin
          // The base operand dominates whenever bits were shifted off.
          align_N      = align_ma - align_mb - 96'd1;
          align_sticky = 1'b1;
          align_sign   = align_base_sign;
        end else if (align_ma > align_mb) begin
          align_N      = align_ma - align_mb;
          align_sticky = 1'b0;
          align_sign   = align_base_sign;
        end else if (align_mb > align_ma) begin
          align_N      = align_mb - align_ma;
          align_sticky = 1'b0;
          align_sign   = align_other_sign;
        end else begin
          align_N      = 96'd0;
          align_sticky = 1'b0;
          align_sign   = (s1_rnd == 3'd2);
        end
      end
    end
  end

  // --------------------------------------------------------------------------
  // Stage 3 combinational logic: normalize once, round once.
  // --------------------------------------------------------------------------
  always_comb begin
    res_d            = 32'd0;
    flag_invalid_d   = 1'b0;
    flag_overflow_d  = 1'b0;
    flag_underflow_d = 1'b0;
    flag_inexact_d   = 1'b0;

    msb_idx         = 7'd0;
    msb_int         = 0;
    exp_work        = 0;
    r_calc          = 0;
    shift_r         = 7'd0;
    shift_l         = 5'd0;
    lower_sh        = 7'd0;
    round_shift_tmp = 96'd0;
    kept24          = 24'd0;
    guard           = 1'b0;
    lower           = 1'b0;
    any_disc        = 1'b0;
    round_up        = 1'b0;
    sig_round       = 25'd0;
    out_exp         = 8'd0;
    out_frac        = 23'd0;

    msb_idx  = msb_index(s2_N);
    msb_int  = {25'b0, msb_idx};
    exp_work = s2_q + msb_int;

    if (s2_special == SP_NAN) begin
      res_d          = 32'h7fc00000;
      flag_invalid_d = s2_invalid;
    end else if (s2_special == SP_INF) begin
      res_d = {s2_sign, 8'hff, 23'b0};
    end else if ((s2_N == 96'd0) && !s2_sticky) begin
      res_d = {s2_sign, 31'b0};
    end else if (exp_work >= -126) begin
      // Normal destination precision: 24 significant bits.
      if (msb_int > 23) begin
        shift_r         = msb_idx - 7'd23;
        round_shift_tmp = s2_N >> shift_r;
        kept24          = round_shift_tmp[23:0];
        guard           = s2_N[shift_r - 1'b1];
        lower_sh        = 7'd97 - shift_r;
        lower           = s2_sticky | (|(s2_N << lower_sh));
      end else begin
        shift_l         = 5'd23 - msb_idx[4:0];
        round_shift_tmp = s2_N << shift_l;
        kept24          = round_shift_tmp[23:0];
        guard           = 1'b0;
        lower           = s2_sticky;
      end

      any_disc = guard | lower;
      case (s2_rnd)
        3'd0: round_up = guard & (lower | kept24[0]);
        3'd1: round_up = 1'b0;
        3'd2: round_up = s2_sign & any_disc;
        3'd3: round_up = ~s2_sign & any_disc;
        3'd4: round_up = guard;
        default: round_up = 1'b0;
      endcase

      sig_round = {1'b0, kept24} + {24'b0, round_up};
      if (sig_round[24]) begin
        sig_round = sig_round >> 1;
        exp_work  = exp_work + 1;
      end

      if (exp_work > 127) begin
        flag_overflow_d = 1'b1;
        flag_inexact_d  = 1'b1;
        case (s2_rnd)
          3'd0, 3'd4: res_d = {s2_sign, 8'hff, 23'b0};
          3'd1:       res_d = {s2_sign, 8'hfe, 23'h7fffff};
          3'd2: begin
            if (s2_sign) res_d = {s2_sign, 8'hff, 23'b0};
            else         res_d = {s2_sign, 8'hfe, 23'h7fffff};
          end
          3'd3: begin
            if (s2_sign) res_d = {s2_sign, 8'hfe, 23'h7fffff};
            else         res_d = {s2_sign, 8'hff, 23'b0};
          end
          default: res_d = {s2_sign, 8'hfe, 23'h7fffff};
        endcase
      end else begin
        out_exp        = exp_work[7:0] + 8'd127;
        res_d          = {s2_sign, out_exp, sig_round[22:0]};
        flag_inexact_d = any_disc;
      end
    end else begin
      // Subnormal destination grid: quantum is 2^-149.
      r_calc = -149 - s2_q;
      if (r_calc > 0) begin
        if (r_calc >= 97) begin
          kept24 = 24'd0;
          guard  = 1'b0;
          lower  = 1'b1;
        end else begin
          shift_r         = r_calc[6:0];
          round_shift_tmp = s2_N >> shift_r;
          kept24          = round_shift_tmp[23:0];
          guard           = s2_N[shift_r - 1'b1];
          lower_sh        = 7'd97 - shift_r;
          lower           = s2_sticky | (|(s2_N << lower_sh));
        end
      end else begin
        shift_l         = 5'd0 - r_calc[4:0];
        round_shift_tmp = s2_N << shift_l;
        kept24          = round_shift_tmp[23:0];
        guard           = 1'b0;
        lower           = s2_sticky;
      end

      any_disc = guard | lower;
      case (s2_rnd)
        3'd0: round_up = guard & (lower | kept24[0]);
        3'd1: round_up = 1'b0;
        3'd2: round_up = s2_sign & any_disc;
        3'd3: round_up = ~s2_sign & any_disc;
        3'd4: round_up = guard;
        default: round_up = 1'b0;
      endcase

      sig_round = {1'b0, kept24} + {24'b0, round_up};
      if (sig_round[23]) begin
        out_exp   = 8'd1;
        out_frac  = sig_round[22:0];
      end else begin
        out_exp   = 8'd0;
        out_frac  = sig_round[22:0];
      end

      res_d            = {s2_sign, out_exp, out_frac};
      flag_inexact_d   = any_disc;
      flag_underflow_d = any_disc & (out_exp == 8'd0);
    end
  end

  // --------------------------------------------------------------------------
  // Three-stage elastic pipeline.  A global stall preserves output stability.
  // --------------------------------------------------------------------------
  assign out_valid    = valid3 & rst_n;
  assign pipe_advance = ~(out_valid & ~out_ready);
  assign in_ready     = rst_n & pipe_advance;

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      valid1 <= 1'b0;
      valid2 <= 1'b0;
      valid3 <= 1'b0;
    end else if (pipe_advance) begin
      valid1 <= in_valid & in_ready;
      valid2 <= valid1;
      valid3 <= valid2;

      if (in_valid & in_ready) begin
        s1_p_sig         <= dec_p_sig;
        s1_p_scale       <= dec_p_scale;
        s1_p_sign        <= a[31] ^ b[31];
        s1_p_zero        <= dec_p_zero;
        s1_c_sig         <= dec_c_sig;
        s1_c_scale       <= dec_c_scale;
        s1_c_sign        <= c[31];
        s1_c_zero        <= dec_c_zero;
        s1_special       <= dec_special;
        s1_special_sign  <= dec_special_sign;
        s1_invalid       <= dec_invalid;
        s1_rnd           <= rnd_mode;
      end

      if (valid1) begin
        s2_N       <= align_N;
        s2_q       <= align_q;
        s2_sign    <= align_sign;
        s2_sticky  <= align_sticky;
        s2_special <= align_special;
        s2_invalid <= align_invalid;
        s2_rnd     <= align_rnd;
      end

      if (valid2) begin
        result         <= res_d;
        flag_invalid   <= flag_invalid_d;
        flag_overflow  <= flag_overflow_d;
        flag_underflow <= flag_underflow_d;
        flag_inexact   <= flag_inexact_d;
      end
    end
  end

endmodule
