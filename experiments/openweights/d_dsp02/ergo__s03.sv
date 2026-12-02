`timescale 1ns/1ps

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

    localparam logic [2:0] RND_RNE = 3'd0;
    localparam logic [2:0] RND_RTZ = 3'd1;
    localparam logic [2:0] RND_RDN = 3'd2;
    localparam logic [2:0] RND_RUP = 3'd3;
    localparam logic [2:0] RND_RMM = 3'd4;

    localparam logic [31:0] CANONICAL_QNAN = 32'h7fc00000;

    function automatic [6:0] msb96(input logic [95:0] value);
        integer i;
        begin
            msb96 = 7'd0;
            for (i = 0; i < 96; i = i + 1) begin
                if (value[i])
                    msb96 = i[6:0];
            end
        end
    endfunction

    // -------------------------------------------------------------------------
    // Pipeline control
    // -------------------------------------------------------------------------
    logic v1, v2, v3;
    logic advance_pipe;

    assign advance_pipe = ~v3 | out_ready;
    assign in_ready     = advance_pipe;
    assign out_valid    = v3;

    // -------------------------------------------------------------------------
    // Stage 1: classify, handle special values, multiply
    // -------------------------------------------------------------------------
    logic        s1_special;
    logic [31:0] s1_special_result;
    logic        s1_special_invalid;
    logic [47:0] s1_prod;
    logic [23:0] s1_csig;
    logic signed [10:0] s1_pexp;
    logic signed [10:0] s1_cexp;
    logic        s1_psign;
    logic        s1_csign;
    logic [2:0]  s1_rnd;

    logic        s1_special_d;
    logic [31:0] s1_special_result_d;
    logic        s1_special_invalid_d;
    logic [47:0] s1_prod_d;
    logic [23:0] s1_csig_d;
    logic signed [10:0] s1_pexp_d;
    logic signed [10:0] s1_cexp_d;
    logic        s1_psign_d;
    logic        s1_csign_d;
    logic [2:0]  s1_rnd_d;

    logic [7:0]  a_exp_t, b_exp_t, c_exp_t;
    logic [7:0]  a_eff_t, b_eff_t, c_eff_t;
    logic [23:0] a_sig_t, b_sig_t, c_sig_t;
    logic [47:0] prod_t;
    logic signed [10:0] pexp_t, cexp_t;
    logic        psign_t;
    logic        a_zero_t, b_zero_t;
    logic        a_inf_t, b_inf_t, c_inf_t;
    logic        a_nan_t, b_nan_t, c_nan_t;
    logic        a_snan_t, b_snan_t, c_snan_t;
    logic        any_nan_t, any_snan_t;
    logic        prod_inf_t, mul_invalid_t;

    always_comb begin
        a_exp_t = a[30:23];
        b_exp_t = b[30:23];
        c_exp_t = c[30:23];

        a_zero_t = (a[30:23] == 8'd0) && (a[22:0] == 23'd0);
        b_zero_t = (b[30:23] == 8'd0) && (b[22:0] == 23'd0);

        a_inf_t = (a[30:23] == 8'hff) && (a[22:0] == 23'd0);
        b_inf_t = (b[30:23] == 8'hff) && (b[22:0] == 23'd0);
        c_inf_t = (c[30:23] == 8'hff) && (c[22:0] == 23'd0);

        a_nan_t = (a[30:23] == 8'hff) && (a[22:0] != 23'd0);
        b_nan_t = (b[30:23] == 8'hff) && (b[22:0] != 23'd0);
        c_nan_t = (c[30:23] == 8'hff) && (c[22:0] != 23'd0);

        a_snan_t = a_nan_t && !a[22];
        b_snan_t = b_nan_t && !b[22];
        c_snan_t = c_nan_t && !c[22];

        any_nan_t  = a_nan_t | b_nan_t | c_nan_t;
        any_snan_t = a_snan_t | b_snan_t | c_snan_t;

        a_eff_t = (a_exp_t == 8'd0) ? 8'd1 : a_exp_t;
        b_eff_t = (b_exp_t == 8'd0) ? 8'd1 : b_exp_t;
        c_eff_t = (c_exp_t == 8'd0) ? 8'd1 : c_exp_t;

        a_sig_t = (a_exp_t == 8'd0) ? {1'b0, a[22:0]} : {1'b1, a[22:0]};
        b_sig_t = (b_exp_t == 8'd0) ? {1'b0, b[22:0]} : {1'b1, b[22:0]};
        c_sig_t = (c_exp_t == 8'd0) ? {1'b0, c[22:0]} : {1'b1, c[22:0]};

        prod_t  = a_sig_t * b_sig_t;
        pexp_t  = $signed({3'b000, a_eff_t}) +
                  $signed({3'b000, b_eff_t}) - 11'sd300;
        cexp_t  = $signed({3'b000, c_eff_t}) - 11'sd150;
        psign_t = a[31] ^ b[31];

        prod_inf_t    = a_inf_t | b_inf_t;
        mul_invalid_t = (a_inf_t && b_zero_t) | (b_inf_t && a_zero_t);

        s1_prod_d  = prod_t;
        s1_csig_d  = c_sig_t;
        s1_pexp_d  = pexp_t;
        s1_cexp_d  = cexp_t;
        s1_psign_d = psign_t;
        s1_csign_d = c[31];
        s1_rnd_d   = rnd_mode;

        s1_special_d         = 1'b0;
        s1_special_result_d  = 32'd0;
        s1_special_invalid_d = 1'b0;

        if (any_nan_t) begin
            s1_special_d         = 1'b1;
            s1_special_result_d  = CANONICAL_QNAN;
            s1_special_invalid_d = any_snan_t | mul_invalid_t;
        end else if (mul_invalid_t) begin
            s1_special_d         = 1'b1;
            s1_special_result_d  = CANONICAL_QNAN;
            s1_special_invalid_d = 1'b1;
        end else if (prod_inf_t) begin
            s1_special_d = 1'b1;
            if (c_inf_t && (psign_t != c[31])) begin
                s1_special_result_d  = CANONICAL_QNAN;
                s1_special_invalid_d = 1'b1;
            end else begin
                s1_special_result_d  = {psign_t, 8'hff, 23'd0};
                s1_special_invalid_d = 1'b0;
            end
        end else if (c_inf_t) begin
            s1_special_d         = 1'b1;
            s1_special_result_d  = {c[31], 8'hff, 23'd0};
            s1_special_invalid_d = 1'b0;
        end
    end

    // -------------------------------------------------------------------------
    // Stage 2: exact alignment where needed, signed add, sticky compression
    // -------------------------------------------------------------------------
    logic        s2_special;
    logic [31:0] s2_special_result;
    logic        s2_special_invalid;
    logic [95:0] s2_sum_mag;
    logic signed [10:0] s2_sum_exp;
    logic        s2_sign;
    logic [2:0]  s2_rnd;

    logic        s2_special_d;
    logic [31:0] s2_special_result_d;
    logic        s2_special_invalid_d;
    logic [95:0] s2_sum_mag_d;
    logic signed [10:0] s2_sum_exp_d;
    logic        s2_sign_d;
    logic [2:0]  s2_rnd_d;

    logic [95:0] align_a_t, align_b_t;
    logic [47:0] coarse_m_t, fine_n_t;
    logic [47:0] fine_q_t, fine_fq_t, fine_disc_t;
    logic [95:0] coarse_shift_t;
    logic signed [10:0] base_exp_t;
    logic [10:0] exp_diff_t, fine_sh_t;
    logic        fine_sticky_t;
    logic        coarse_sign_t;
    logic        do_exact_t, do_nonexact_t;

    always_comb begin
        s2_special_d         = s1_special;
        s2_special_result_d  = s1_special_result;
        s2_special_invalid_d = s1_special_invalid;
        s2_sum_mag_d         = 96'd0;
        s2_sum_exp_d         = 11'sd0;
        s2_sign_d            = 1'b0;
        s2_rnd_d             = s1_rnd;

        align_a_t      = 96'd0;
        align_b_t      = 96'd0;
        coarse_m_t     = 48'd0;
        fine_n_t       = 48'd0;
        fine_q_t       = 48'd0;
        fine_fq_t      = 48'd0;
        fine_disc_t    = 48'd0;
        coarse_shift_t = 96'd0;
        base_exp_t     = 11'sd0;
        exp_diff_t     = 11'd0;
        fine_sh_t      = 11'd0;
        fine_sticky_t  = 1'b0;
        coarse_sign_t  = 1'b0;
        do_exact_t     = 1'b0;
        do_nonexact_t  = 1'b0;

        if (!s1_special) begin
            if ((s1_prod == 48'd0) && (s1_csig == 24'd0)) begin
                s2_sum_mag_d = 96'd0;
                s2_sum_exp_d = 11'sd0;
                if (s1_psign == s1_csign)
                    s2_sign_d = s1_psign;
                else
                    s2_sign_d = (s1_rnd == RND_RDN);
            end else if (s1_prod == 48'd0) begin
                s2_sum_mag_d = {72'd0, s1_csig};
                s2_sum_exp_d = s1_cexp;
                s2_sign_d    = s1_csign;
            end else if (s1_csig == 24'd0) begin
                s2_sum_mag_d = {48'd0, s1_prod};
                s2_sum_exp_d = s1_pexp;
                s2_sign_d    = s1_psign;
            end else begin
                if (s1_pexp >= s1_cexp) begin
                    exp_diff_t = s1_pexp - s1_cexp;
                    if (exp_diff_t <= 11'd47) begin
                        align_a_t  = {48'd0, s1_prod} << exp_diff_t;
                        align_b_t  = {72'd0, s1_csig};
                        do_exact_t = 1'b1;
                    end else begin
                        coarse_m_t    = s1_prod;
                        fine_n_t      = {24'd0, s1_csig};
                        coarse_sign_t = s1_psign;
                        base_exp_t    = s1_pexp;
                        do_nonexact_t = 1'b1;
                    end
                end else begin
                    exp_diff_t = s1_cexp - s1_pexp;
                    if (exp_diff_t <= 11'd71) begin
                        align_a_t  = {48'd0, s1_prod};
                        align_b_t  = {72'd0, s1_csig} << exp_diff_t;
                        do_exact_t = 1'b1;
                    end else begin
                        coarse_m_t    = {24'd0, s1_csig};
                        fine_n_t      = s1_prod;
                        coarse_sign_t = s1_csign;
                        base_exp_t    = s1_cexp;
                        do_nonexact_t = 1'b1;
                    end
                end

                if (do_exact_t) begin
                    s2_sum_exp_d = (s1_pexp >= s1_cexp) ? s1_cexp : s1_pexp;
                    if (s1_psign == s1_csign) begin
                        s2_sum_mag_d = align_a_t + align_b_t;
                        s2_sign_d    = s1_psign;
                    end else if (align_a_t == align_b_t) begin
                        s2_sum_mag_d = 96'd0;
                        s2_sign_d    = (s1_rnd == RND_RDN);
                    end else if (align_a_t > align_b_t) begin
                        s2_sum_mag_d = align_a_t - align_b_t;
                        s2_sign_d    = s1_psign;
                    end else begin
                        s2_sum_mag_d = align_b_t - align_a_t;
                        s2_sign_d    = s1_csign;
                    end
                end else if (do_nonexact_t) begin
                    fine_sh_t = exp_diff_t - 11'd47;
                    if (fine_sh_t >= 11'd48) begin
                        fine_q_t      = 48'd0;
                        fine_sticky_t = |fine_n_t;
                    end else begin
                        fine_q_t      = fine_n_t >> fine_sh_t;
                        fine_disc_t   = fine_n_t << (11'd48 - fine_sh_t);
                        fine_sticky_t = |fine_disc_t;
                    end

                    fine_fq_t = fine_q_t;
                    if (fine_sticky_t)
                        fine_fq_t[0] = 1'b1;

                    coarse_shift_t = {1'b0, coarse_m_t, 47'd0};
                    s2_sum_exp_d   = base_exp_t - 11'sd47;

                    if (s1_psign == s1_csign) begin
                        s2_sum_mag_d = coarse_shift_t + {48'd0, fine_fq_t};
                        s2_sign_d    = s1_psign;
                    end else begin
                        s2_sum_mag_d = coarse_shift_t - {48'd0, fine_fq_t};
                        s2_sign_d    = coarse_sign_t;
                    end
                end
            end
        end
    end

    // -------------------------------------------------------------------------
    // Stage 3: normalize, round once, form result and flags
    // -------------------------------------------------------------------------
    logic [31:0] s3_result_d;
    logic        s3_invalid_d;
    logic        s3_overflow_d;
    logic        s3_underflow_d;
    logic        s3_inexact_d;

    logic [6:0]  msb_t;
    integer      exp_unb_t;
    integer      shift_t;
    logic [7:0]  exp_field_t;
    logic [95:0] trunc_t;
    logic [95:0] discarded_t;
    logic        guard_t;
    logic        sticky_t;
    logic        nx_t;
    logic        round_up_t;
    logic [24:0] sig_rounded_t;

    always_comb begin
        s3_result_d     = 32'd0;
        s3_invalid_d    = 1'b0;
        s3_overflow_d   = 1'b0;
        s3_underflow_d  = 1'b0;
        s3_inexact_d    = 1'b0;

        msb_t        = 7'd0;
        exp_unb_t    = 0;
        shift_t      = 0;
        exp_field_t  = 8'd0;
        trunc_t      = 96'd0;
        discarded_t  = 96'd0;
        guard_t      = 1'b0;
        sticky_t     = 1'b0;
        nx_t         = 1'b0;
        round_up_t   = 1'b0;
        sig_rounded_t = 25'd0;

        if (s2_special) begin
            s3_result_d  = s2_special_result;
            s3_invalid_d = s2_special_invalid;
        end else if (s2_sum_mag == 96'd0) begin
            s3_result_d = {s2_sign, 31'd0};
        end else begin
            msb_t     = msb96(s2_sum_mag);
            exp_unb_t = $signed(s2_sum_exp) + $signed({1'b0, msb_t});

            if (exp_unb_t < -126) begin
                shift_t = -149 - $signed(s2_sum_exp);

                if (shift_t > 0) begin
                    if (shift_t < 96) begin
                        trunc_t     = s2_sum_mag >> shift_t;
                        discarded_t = s2_sum_mag << (96 - shift_t);
                        guard_t     = discarded_t[95];
                        sticky_t    = |discarded_t[94:0];
                    end else if (shift_t == 96) begin
                        trunc_t  = 96'd0;
                        guard_t  = s2_sum_mag[95];
                        sticky_t = |s2_sum_mag[94:0];
                    end else begin
                        trunc_t  = 96'd0;
                        guard_t  = 1'b0;
                        sticky_t = |s2_sum_mag;
                    end
                    nx_t = guard_t | sticky_t;
                end else if (shift_t < 0) begin
                    trunc_t = s2_sum_mag << (-shift_t);
                    nx_t    = 1'b0;
                end else begin
                    trunc_t = s2_sum_mag;
                    nx_t    = 1'b0;
                end

                case (s2_rnd)
                    RND_RNE: round_up_t = guard_t & (sticky_t | trunc_t[0]);
                    RND_RTZ: round_up_t = 1'b0;
                    RND_RDN: round_up_t = s2_sign & nx_t;
                    RND_RUP: round_up_t = (~s2_sign) & nx_t;
                    RND_RMM: round_up_t = guard_t;
                    default: round_up_t = 1'b0;
                endcase

                sig_rounded_t = {1'b0, trunc_t[23:0]} + {24'd0, round_up_t};
                s3_result_d   = {s2_sign, 7'd0, sig_rounded_t[23:0]};
                s3_inexact_d  = nx_t;

                if (nx_t && (s3_result_d[30:23] == 8'd0))
                    s3_underflow_d = 1'b1;
            end else begin
                if (msb_t > 7'd23) begin
                    shift_t     = msb_t - 23;
                    trunc_t     = s2_sum_mag >> shift_t;
                    discarded_t = s2_sum_mag << (96 - shift_t);
                    guard_t     = discarded_t[95];
                    sticky_t    = |discarded_t[94:0];
                    nx_t        = guard_t | sticky_t;
                end else if (msb_t < 7'd23) begin
                    trunc_t = s2_sum_mag << (23 - msb_t);
                    nx_t    = 1'b0;
                end else begin
                    trunc_t = s2_sum_mag;
                    nx_t    = 1'b0;
                end

                case (s2_rnd)
                    RND_RNE: round_up_t = guard_t & (sticky_t | trunc_t[0]);
                    RND_RTZ: round_up_t = 1'b0;
                    RND_RDN: round_up_t = s2_sign & nx_t;
                    RND_RUP: round_up_t = (~s2_sign) & nx_t;
                    RND_RMM: round_up_t = guard_t;
                    default: round_up_t = 1'b0;
                endcase

                sig_rounded_t = {1'b0, trunc_t[23:0]} + {24'd0, round_up_t};

                if (sig_rounded_t[24]) begin
                    sig_rounded_t = sig_rounded_t >> 1;
                    exp_unb_t     = exp_unb_t + 1;
                end

                if (exp_unb_t > 127) begin
                    s3_overflow_d = 1'b1;
                    s3_inexact_d  = 1'b1;
                    if ((s2_rnd == RND_RNE) || (s2_rnd == RND_RMM) ||
                        ((s2_rnd == RND_RUP) && !s2_sign) ||
                        ((s2_rnd == RND_RDN) && s2_sign))
                        s3_result_d = {s2_sign, 8'hff, 23'd0};
                    else
                        s3_result_d = {s2_sign, 8'hfe, 23'h7fffff};
                end else begin
                    exp_field_t  = exp_unb_t + 127;
                    s3_result_d  = {s2_sign, exp_field_t, sig_rounded_t[22:0]};
                    s3_inexact_d = nx_t;
                end
            end
        end
    end

    // -------------------------------------------------------------------------
    // Pipeline registers
    // -------------------------------------------------------------------------
    always_ff @(posedge clk) begin
        if (!rst_n) begin
            v1            <= 1'b0;
            v2            <= 1'b0;
            v3            <= 1'b0;
            result        <= 32'd0;
            flag_invalid  <= 1'b0;
            flag_overflow <= 1'b0;
            flag_underflow<= 1'b0;
            flag_inexact  <= 1'b0;
        end else if (advance_pipe) begin
            v1 <= in_valid;
            v2 <= v1;
            v3 <= v2;

            if (in_valid) begin
                s1_special         <= s1_special_d;
                s1_special_result  <= s1_special_result_d;
                s1_special_invalid <= s1_special_invalid_d;
                s1_prod            <= s1_prod_d;
                s1_csig            <= s1_csig_d;
                s1_pexp            <= s1_pexp_d;
                s1_cexp            <= s1_cexp_d;
                s1_psign           <= s1_psign_d;
                s1_csign           <= s1_csign_d;
                s1_rnd             <= s1_rnd_d;
            end

            if (v1) begin
                s2_special         <= s2_special_d;
                s2_special_result  <= s2_special_result_d;
                s2_special_invalid <= s2_special_invalid_d;
                s2_sum_mag         <= s2_sum_mag_d;
                s2_sum_exp         <= s2_sum_exp_d;
                s2_sign            <= s2_sign_d;
                s2_rnd             <= s2_rnd_d;
            end

            if (v2) begin
                result         <= s3_result_d;
                flag_invalid   <= s3_invalid_d;
                flag_overflow  <= s3_overflow_d;
                flag_underflow <= s3_underflow_d;
                flag_inexact   <= s3_inexact_d;
            end
        end
    end

endmodule
