`timescale 1ns/1ps

module fp_noncomp_tb;

  // ---------------------------------------------------------------------------
  // DUT connections
  // ---------------------------------------------------------------------------
  logic        clk;
  logic        rst_n;

  logic [31:0] operand_a_i;
  logic [31:0] operand_b_i;
  logic [1:0]  op_i;
  logic [2:0]  op_mode_i;
  logic        in_valid_i;
  logic        in_ready_o;

  logic [31:0] result_o;
  logic [9:0]  class_mask_o;
  logic [4:0]  status_o;
  logic        out_valid_o;
  logic        out_ready_i;

  fp_noncomp dut (
    .clk_i        (clk),
    .rst_ni       (rst_n),
    .operand_a_i  (operand_a_i),
    .operand_b_i  (operand_b_i),
    .op_i         (op_i),
    .op_mode_i    (op_mode_i),
    .in_valid_i   (in_valid_i),
    .in_ready_o   (in_ready_o),
    .result_o     (result_o),
    .class_mask_o (class_mask_o),
    .status_o     (status_o),
    .out_valid_o  (out_valid_o),
    .out_ready_i  (out_ready_i)
  );

  // ---------------------------------------------------------------------------
  // Provided plumbing
  // ---------------------------------------------------------------------------
  initial begin
    clk = 1'b0;
    forever #5 clk = ~clk;
  end

  initial rst_n = 1'b0;

  task automatic bfm_reset(input int cycles = 4);
    @(negedge clk);
    rst_n = 1'b0;
    repeat (cycles) @(posedge clk);
    @(negedge clk);
    rst_n = 1'b1;
  endtask

  task automatic bfm_issue(input logic [31:0] a,
                           input logic [31:0] b,
                           input logic [1:0]  op,
                           input logic [2:0]  mode);
    @(negedge clk);
    operand_a_i = a;
    operand_b_i = b;
    op_i        = op;
    op_mode_i   = mode;
    in_valid_i  = 1'b1;
    forever begin
      @(posedge clk);
      if (in_ready_o) break;
    end
  endtask

  task automatic bfm_idle();
    @(negedge clk);
    in_valid_i = 1'b0;
  endtask

  task automatic bfm_out_ready(input logic value);
    @(negedge clk);
    out_ready_i = value;
  endtask

  // ---------------------------------------------------------------------------
  // Operation encodings from section 0
  // ---------------------------------------------------------------------------
  localparam logic [1:0] OP_SGNJ     = 2'd0;
  localparam logic [1:0] OP_MINMAX   = 2'd1;
  localparam logic [1:0] OP_CMP      = 2'd2;
  localparam logic [1:0] OP_CLASSIFY = 2'd3;

  // ---------------------------------------------------------------------------
  // Scoreboard: entries are accepted operations, kept strictly in accept order.
  // ---------------------------------------------------------------------------
  typedef struct packed {
    logic [31:0] a;
    logic [31:0] b;
    logic [1:0]  op;
    logic [2:0]  mode;
    logic [31:0] seq;
  } item_t;

  item_t exp_q[$];

  item_t mon_new_item;
  item_t mon_cur_item;

  logic [31:0] mon_exp_result;
  logic [9:0]  mon_exp_class;
  logic [4:0]  mon_exp_status;
  logic        mon_bad_payload;
  logic        mon_bad_status;
  integer      mon_q_depth;

  integer accepted_count  = 0;
  integer delivered_count = 0;
  integer seq_counter     = 0;
  integer stall_cycles    = 0;
  integer error_count     = 0;

  logic reset_seen = 1'b0;
  logic flush_check = 1'b0;
  logic finished    = 1'b0;

  logic [31:0] prng_state = 32'h1bad_c0de;

  // ---------------------------------------------------------------------------
  // Binary32 helpers (A1-A3)
  // ---------------------------------------------------------------------------
  function automatic logic f_is_nan(input logic [31:0] v);
    begin
      f_is_nan = (v[30:23] == 8'hff) && (v[22:0] != 23'b0);
    end
  endfunction

  function automatic logic f_is_snan(input logic [31:0] v);
    begin
      f_is_snan = f_is_nan(v) && (v[22] == 1'b0);
    end
  endfunction

  function automatic logic f_is_zero(input logic [31:0] v);
    begin
      f_is_zero = (v[30:23] == 8'h00) && (v[22:0] == 23'b0);
    end
  endfunction

  // Non-NaN MINMAX ordering: IEEE ordering plus -0.0 < +0.0 (S3).
  function automatic logic f_minmax_less(input logic [31:0] a,
                                         input logic [31:0] b);
    logic sa, sb;
    logic [30:0] ma, mb;
    begin
      sa = a[31];
      sb = b[31];
      ma = a[30:0];
      mb = b[30:0];

      if (f_is_zero(a) && f_is_zero(b)) begin
        if (sa == sb)
          f_minmax_less = 1'b0;
        else
          f_minmax_less = sa;
      end else if (sa != sb) begin
        f_minmax_less = sa;
      end else if (ma == mb) begin
        f_minmax_less = 1'b0;
      end else if (sa == 1'b0) begin
        f_minmax_less = (ma < mb);
      end else begin
        f_minmax_less = (ma > mb);
      end
    end
  endfunction

  // Non-NaN IEEE comparison ordering, with the two zeros equal (S10).
  function automatic logic f_cmp_less(input logic [31:0] a,
                                      input logic [31:0] b);
    logic sa, sb;
    logic [30:0] ma, mb;
    begin
      sa = a[31];
      sb = b[31];
      ma = a[30:0];
      mb = b[30:0];

      if (f_is_zero(a) && f_is_zero(b)) begin
        f_cmp_less = 1'b0;
      end else if (sa != sb) begin
        f_cmp_less = sa;
      end else if (ma == mb) begin
        f_cmp_less = 1'b0;
      end else if (sa == 1'b0) begin
        f_cmp_less = (ma < mb);
      end else begin
        f_cmp_less = (ma > mb);
      end
    end
  endfunction

  // ---------------------------------------------------------------------------
  // Reference model
  // ---------------------------------------------------------------------------
  task automatic model(input  item_t it,
                       output logic [31:0] exp_result,
                       output logic [9:0]  exp_class,
                       output logic [4:0]  exp_status);
    logic a_nan;
    logic b_nan;
    logic less_ab;
    logic less_ba;
    logic equal_ab;
    begin
      exp_result = 32'b0;
      exp_class  = 10'b0;
      exp_status = 5'b0;

      a_nan    = f_is_nan(it.a);
      b_nan    = f_is_nan(it.b);
      less_ab  = 1'b0;
      less_ba  = 1'b0;
      equal_ab = 1'b0;

      case (it.op)
        // S1/S2: sign injection, including NaN payload pass-through.
        2'd0: begin
          case (it.mode)
            3'd0: exp_result = {it.b[31], it.a[30:0]};
            3'd1: exp_result = {~it.b[31], it.a[30:0]};
            default: exp_result = {it.a[31] ^ it.b[31], it.a[30:0]};
          endcase
        end

        // S3-S6: minNum/maxNum semantics.
        2'd1: begin
          if (a_nan && b_nan) begin
            exp_result = 32'h7fc0_0000;
          end else if (a_nan) begin
            exp_result = it.b;
          end else if (b_nan) begin
            exp_result = it.a;
          end else begin
            less_ab = f_minmax_less(it.a, it.b);
            less_ba = f_minmax_less(it.b, it.a);

            if (it.mode == 3'd1) begin
              // maximum
              if (less_ab)
                exp_result = it.b;
              else if (less_ba)
                exp_result = it.a;
              else
                exp_result = it.a;
            end else begin
              // minimum
              if (less_ab)
                exp_result = it.a;
              else if (less_ba)
                exp_result = it.b;
              else
                exp_result = it.a;
            end
          end

          if (f_is_snan(it.a) || f_is_snan(it.b))
            exp_status[4] = 1'b1;
        end

        // S7-S11: comparisons.
        2'd2: begin
          if (it.mode == 3'd2) begin
            // FEQ: quiet comparison.
            if (a_nan || b_nan) begin
              exp_result = 32'b0;
              if (f_is_snan(it.a) || f_is_snan(it.b))
                exp_status[4] = 1'b1;
            end else begin
              less_ab  = f_cmp_less(it.a, it.b);
              less_ba  = f_cmp_less(it.b, it.a);
              equal_ab = !less_ab && !less_ba;
              exp_result[0] = equal_ab;
            end
          end else begin
            // FLT/FLE: signalling comparisons.
            if (a_nan || b_nan) begin
              exp_result = 32'b0;
              exp_status[4] = 1'b1;
            end else begin
              less_ab  = f_cmp_less(it.a, it.b);
              less_ba  = f_cmp_less(it.b, it.a);
              equal_ab = !less_ab && !less_ba;

              if (it.mode == 3'd0)
                exp_result[0] = less_ab || equal_ab;
              else
                exp_result[0] = less_ab;
            end
          end
        end

        // S12/S13: classify operand A only.
        2'd3: begin
          if (a_nan) begin
            if (it.a[22])
              exp_class[9] = 1'b1;
            else
              exp_class[8] = 1'b1;
          end else if (it.a[30:23] == 8'hff) begin
            if (it.a[31])
              exp_class[0] = 1'b1;
            else
              exp_class[7] = 1'b1;
          end else if (it.a[30:23] == 8'h00) begin
            if (it.a[22:0] == 23'b0) begin
              if (it.a[31])
                exp_class[3] = 1'b1;
              else
                exp_class[4] = 1'b1;
            end else begin
              if (it.a[31])
                exp_class[2] = 1'b1;
              else
                exp_class[5] = 1'b1;
            end
          end else begin
            if (it.a[31])
              exp_class[1] = 1'b1;
            else
              exp_class[6] = 1'b1;
          end
        end

        default: begin
        end
      endcase
    end
  endtask

  // ---------------------------------------------------------------------------
  // Diagnostics and termination
  // ---------------------------------------------------------------------------
  task automatic finish_fail;
    begin
      if (!finished) begin
        finished = 1'b1;
        $display("RESULT: FAIL");
      end
      $finish;
    end
  endtask

  task automatic finish_pass;
    begin
      if (!finished) begin
        finished = 1'b1;
        $display("RESULT: PASS");
      end
      $finish;
    end
  endtask

  task automatic note_failure;
    begin
      error_count = error_count + 1;
      if (error_count >= 40)
        finish_fail();
    end
  endtask

  task automatic report_result_failure(input item_t it,
                                       input logic [31:0] got,
                                       input logic [31:0] exp);
    begin
      case (it.op)
        2'd0: begin
          $display("FAIL S1 seq=%0d result_o got=%08x expected=%08x",
                   it.seq, got, exp);
        end

        2'd1: begin
          if (f_is_nan(it.a) && f_is_nan(it.b))
            $display("FAIL S5 seq=%0d result_o got=%08x expected=%08x",
                     it.seq, got, exp);
          else if (f_is_nan(it.a) || f_is_nan(it.b))
            $display("FAIL S4 seq=%0d result_o got=%08x expected=%08x",
                     it.seq, got, exp);
          else
            $display("FAIL S3 seq=%0d result_o got=%08x expected=%08x",
                     it.seq, got, exp);
        end

        2'd2: begin
          if (f_is_nan(it.a) || f_is_nan(it.b)) begin
            if (it.mode == 3'd2)
              $display("FAIL S9 seq=%0d result_o got=%08x expected=%08x",
                       it.seq, got, exp);
            else
              $display("FAIL S8 seq=%0d result_o got=%08x expected=%08x",
                       it.seq, got, exp);
          end else if (f_is_zero(it.a) && f_is_zero(it.b)) begin
            $display("FAIL S10 seq=%0d result_o got=%08x expected=%08x",
                     it.seq, got, exp);
          end else begin
            $display("FAIL S7 seq=%0d result_o got=%08x expected=%08x",
                     it.seq, got, exp);
          end
        end

        default: begin
        end
      endcase
      note_failure();
    end
  endtask

  task automatic report_status_failure(input item_t it,
                                       input logic [4:0] got,
                                       input logic [4:0] exp);
    begin
      if (got[3:0] !== exp[3:0]) begin
        $display("FAIL S14 seq=%0d status_o got=%02x expected=%02x",
                 it.seq, got, exp);
      end else begin
        case (it.op)
          2'd0: begin
            $display("FAIL S2 seq=%0d status_o got=%02x expected=%02x",
                     it.seq, got, exp);
          end

          2'd1: begin
            $display("FAIL S6 seq=%0d status_o got=%02x expected=%02x",
                     it.seq, got, exp);
          end

          2'd2: begin
            if (f_is_nan(it.a) || f_is_nan(it.b)) begin
              if (it.mode == 3'd2)
                $display("FAIL S9 seq=%0d status_o got=%02x expected=%02x",
                         it.seq, got, exp);
              else
                $display("FAIL S8 seq=%0d status_o got=%02x expected=%02x",
                         it.seq, got, exp);
            end else begin
              $display("FAIL S11 seq=%0d status_o got=%02x expected=%02x",
                       it.seq, got, exp);
            end
          end

          2'd3: begin
            $display("FAIL S13 seq=%0d status_o got=%02x expected=%02x",
                     it.seq, got, exp);
          end

          default: begin
            $display("FAIL S14 seq=%0d status_o got=%02x expected=%02x",
                     it.seq, got, exp);
          end
        endcase
      end
      note_failure();
    end
  endtask

  // ---------------------------------------------------------------------------
  // Handshake monitor and checker (H1-H3, S15)
  // ---------------------------------------------------------------------------
  always @(posedge clk) begin
    if (!rst_n) begin
      exp_q.delete();
      reset_seen = 1'b1;
    end else begin
      if (reset_seen) begin
        if (out_valid_o !== 1'b0) begin
          $display("FAIL S15 out_valid_o high on first cycle after reset release");
          note_failure();
        end
        reset_seen = 1'b0;
      end

      if (out_ready_i === 1'b0)
        stall_cycles = stall_cycles + 1;

      // Acceptance is processed before delivery so zero-latency implementations
      // are handled correctly.
      if (in_valid_i && in_ready_o) begin
        mon_new_item.a    = operand_a_i;
        mon_new_item.b    = operand_b_i;
        mon_new_item.op   = op_i;
        mon_new_item.mode = op_mode_i;
        mon_new_item.seq  = seq_counter;
        exp_q.push_back(mon_new_item);

        seq_counter    = seq_counter + 1;
        accepted_count = accepted_count + 1;
      end

      if (out_valid_o && out_ready_i) begin
        delivered_count = delivered_count + 1;
        mon_q_depth = exp_q.size();

        if (mon_q_depth == 0) begin
          if (flush_check) begin
            $display("FAIL S15 result delivered after reset for discarded operation");
          end else begin
            $display("FAIL H2 result delivered with no accepted operation outstanding");
          end
          note_failure();
        end else begin
          mon_cur_item = exp_q.pop_front();
          model(mon_cur_item, mon_exp_result, mon_exp_class, mon_exp_status);

          mon_bad_payload = 1'b0;
          mon_bad_status  = 1'b0;

          if (mon_cur_item.op == 2'd3) begin
            if (class_mask_o !== mon_exp_class)
              mon_bad_payload = 1'b1;
          end else begin
            if (result_o !== mon_exp_result)
              mon_bad_payload = 1'b1;
          end

          if (status_o !== mon_exp_status)
            mon_bad_status = 1'b1;

          if ((mon_bad_payload || mon_bad_status) && (mon_q_depth > 1)) begin
            $display("FAIL H2 seq=%0d delivered result does not match oldest accepted operation",
                     mon_cur_item.seq);
          end

          if (mon_bad_payload) begin
            if (mon_cur_item.op == 2'd3) begin
              $display("FAIL S12 seq=%0d class_mask_o got=%03x expected=%03x",
                       mon_cur_item.seq, class_mask_o, mon_exp_class);
              note_failure();
            end else begin
              report_result_failure(mon_cur_item, result_o, mon_exp_result);
            end
          end

          if (mon_bad_status)
            report_status_failure(mon_cur_item, status_o, mon_exp_status);
        end
      end
    end
  end

  // ---------------------------------------------------------------------------
  // Directed and pseudo-random stimulus vectors
  // ---------------------------------------------------------------------------
  localparam integer NUM_COUNT   = 18;
  localparam integer NAN_COUNT   = 8;
  localparam integer SGNJ_COUNT  = 16;
  localparam integer CLASS_COUNT = 14;

  function automatic logic [31:0] num_vec(input integer idx);
    begin
      case (idx)
        0:  num_vec = 32'h0000_0000; // +0
        1:  num_vec = 32'h8000_0000; // -0
        2:  num_vec = 32'h3f80_0000; // +1
        3:  num_vec = 32'hbf80_0000; // -1
        4:  num_vec = 32'h4000_0000; // +2
        5:  num_vec = 32'hc000_0000; // -2
        6:  num_vec = 32'h7f80_0000; // +inf
        7:  num_vec = 32'hff80_0000; // -inf
        8:  num_vec = 32'h0000_0001; // +subnormal
        9:  num_vec = 32'h8000_0001; // -subnormal
        10: num_vec = 32'h7f7f_ffff; // +max normal
        11: num_vec = 32'hff7f_ffff; // -max normal
        12: num_vec = 32'h0080_0000; // +min normal
        13: num_vec = 32'h007f_ffff; // +max subnormal
        14: num_vec = 32'h3f80_0001; // next above +1
        15: num_vec = 32'h3f7f_ffff; // next below +1
        16: num_vec = 32'h8080_0000; // -min normal
        17: num_vec = 32'h807f_ffff; // -max subnormal
        default: num_vec = 32'h0000_0000;
      endcase
    end
  endfunction

  function automatic logic [31:0] nan_vec(input integer idx);
    begin
      case (idx)
        0: nan_vec = 32'h7fc0_0000; // canonical qNaN
        1: nan_vec = 32'hffc0_0000; // negative qNaN
        2: nan_vec = 32'h7fc1_2345; // qNaN payload
        3: nan_vec = 32'h7f80_0001; // sNaN
        4: nan_vec = 32'hff80_0001; // negative sNaN
        5: nan_vec = 32'h7fa1_2345; // sNaN payload
        6: nan_vec = 32'h7fff_ffff; // qNaN payload
        7: nan_vec = 32'hff80_0002; // negative sNaN
        default: nan_vec = 32'h7fc0_0000;
      endcase
    end
  endfunction

  function automatic logic [31:0] sgnj_vec(input integer idx);
    begin
      case (idx)
        0:  sgnj_vec = 32'h0000_0000;
        1:  sgnj_vec = 32'h8000_0000;
        2:  sgnj_vec = 32'h3f80_0000;
        3:  sgnj_vec = 32'hbf80_0000;
        4:  sgnj_vec = 32'h0000_0001;
        5:  sgnj_vec = 32'h8000_0001;
        6:  sgnj_vec = 32'h7f7f_ffff;
        7:  sgnj_vec = 32'hff7f_ffff;
        8:  sgnj_vec = 32'h7f80_0000;
        9:  sgnj_vec = 32'hff80_0000;
        10: sgnj_vec = 32'h7fc1_2345;
        11: sgnj_vec = 32'hffc1_2345;
        12: sgnj_vec = 32'h7fa1_2345;
        13: sgnj_vec = 32'hff80_0001;
        14: sgnj_vec = 32'h7fff_ffff;
        15: sgnj_vec = 32'hff80_0002;
        default: sgnj_vec = 32'h0000_0000;
      endcase
    end
  endfunction

  function automatic logic [31:0] class_vec(input integer idx);
    begin
      case (idx)
        0:  class_vec = 32'hff80_0000; // -infinity
        1:  class_vec = 32'hbf80_0000; // -normal
        2:  class_vec = 32'h8000_0001; // -subnormal
        3:  class_vec = 32'h8000_0000; // -zero
        4:  class_vec = 32'h0000_0000; // +zero
        5:  class_vec = 32'h0000_0001; // +subnormal
        6:  class_vec = 32'h3f80_0000; // +normal
        7:  class_vec = 32'h7f80_0000; // +infinity
        8:  class_vec = 32'h7f80_0001; // +sNaN
        9:  class_vec = 32'hff80_0001; // -sNaN
        10: class_vec = 32'h7fc0_0000; // +qNaN
        11: class_vec = 32'hffc1_2345; // -qNaN payload
        12: class_vec = 32'h7fa1_2345; // sNaN payload
        13: class_vec = 32'h7fff_ffff; // qNaN payload
        default: class_vec = 32'h0000_0000;
      endcase
    end
  endfunction

  function automatic logic [31:0] prng_next(input logic [31:0] x);
    logic [31:0] y;
    begin
      y = x;
      y = y ^ (y << 13);
      y = y ^ (y >> 17);
      y = y ^ (y << 5);
      prng_next = y;
    end
  endfunction

  task automatic do_op(input logic [31:0] a,
                       input logic [31:0] b,
                       input logic [1:0]  op,
                       input logic [2:0]  mode);
    begin
      bfm_issue(a, b, op, mode);
    end
  endtask

  task automatic do_minmax_pair(input logic [31:0] a,
                                input logic [31:0] b);
    begin
      do_op(a, b, OP_MINMAX, 3'd0);
      do_op(a, b, OP_MINMAX, 3'd1);
    end
  endtask

  task automatic do_cmp_pair(input logic [31:0] a,
                             input logic [31:0] b);
    begin
      do_op(a, b, OP_CMP, 3'd0);
      do_op(a, b, OP_CMP, 3'd1);
      do_op(a, b, OP_CMP, 3'd2);
    end
  endtask

  task automatic drain;
    begin
      bfm_idle();
      bfm_out_ready(1'b1);

      while (exp_q.size() != 0)
        @(negedge clk);

      repeat (2) @(negedge clk);

      if (accepted_count != delivered_count) begin
        $display("FAIL H2 accepted=%0d delivered=%0d after drain",
                 accepted_count, delivered_count);
        note_failure();
      end
    end
  endtask

  task automatic run_sgnj;
    integer i;
    integer j;
    logic [31:0] av;
    logic [31:0] bv;
    begin
      for (i = 0; i < SGNJ_COUNT; i = i + 1) begin
        av = sgnj_vec(i);
        for (j = 0; j < 4; j = j + 1) begin
          case (j)
            0: bv = 32'h3f80_0000;
            1: bv = 32'hbf80_0000;
            2: bv = 32'h7fa1_2345; // sNaN, sign 0
            default: bv = 32'hffa1_2345; // sNaN, sign 1
          endcase

          do_op(av, bv, OP_SGNJ, 3'd0);
          do_op(av, bv, OP_SGNJ, 3'd1);
          do_op(av, bv, OP_SGNJ, 3'd2);
        end
      end
    end
  endtask

  task automatic run_minmax;
    integer i;
    integer j;
    logic [31:0] av;
    logic [31:0] bv;
    begin
      // All numeric pairs, including both signed-zero orders.
      for (i = 0; i < NUM_COUNT; i = i + 1) begin
        for (j = 0; j < NUM_COUNT; j = j + 1) begin
          do_minmax_pair(num_vec(i), num_vec(j));
        end
      end

      // Exactly one NaN, in both operand positions.
      for (i = 0; i < NAN_COUNT; i = i + 1) begin
        for (j = 0; j < NUM_COUNT; j = j + 1) begin
          av = nan_vec(i);
          bv = num_vec(j);
          do_minmax_pair(av, bv);
          do_minmax_pair(bv, av);
        end
      end

      // Both NaNs, including quiet/signalling combinations.
      for (i = 0; i < NAN_COUNT; i = i + 1) begin
        for (j = 0; j < NAN_COUNT; j = j + 1) begin
          do_minmax_pair(nan_vec(i), nan_vec(j));
        end
      end
    end
  endtask

  task automatic run_cmp;
    integer i;
    integer j;
    logic [31:0] av;
    logic [31:0] bv;
    begin
      // All numeric pairs in both orders.
      for (i = 0; i < NUM_COUNT; i = i + 1) begin
        for (j = 0; j < NUM_COUNT; j = j + 1) begin
          do_cmp_pair(num_vec(i), num_vec(j));
        end
      end

      // Exactly one NaN, in both operand positions.
      for (i = 0; i < NAN_COUNT; i = i + 1) begin
        for (j = 0; j < NUM_COUNT; j = j + 1) begin
          av = nan_vec(i);
          bv = num_vec(j);
          do_cmp_pair(av, bv);
          do_cmp_pair(bv, av);
        end
      end

      // Both NaNs.
      for (i = 0; i < NAN_COUNT; i = i + 1) begin
        for (j = 0; j < NAN_COUNT; j = j + 1) begin
          do_cmp_pair(nan_vec(i), nan_vec(j));
        end
      end
    end
  endtask

  task automatic run_classify;
    integer i;
    logic [31:0] av;
    logic [31:0] bv;
    logic [2:0]  mode_v;
    begin
      for (i = 0; i < CLASS_COUNT; i = i + 1) begin
        av = class_vec(i);
        if (i[0])
          bv = 32'h7fa1_2345; // ignored sNaN operand
        else
          bv = 32'hffc0_0000; // ignored qNaN operand

        mode_v = i[2:0];      // CLASSIFY ignores op_mode_i
        do_op(av, bv, OP_CLASSIFY, mode_v);
      end
    end
  endtask

  task automatic random_ops(input integer count);
    integer n;
    logic [31:0] a;
    logic [31:0] b;
    logic [31:0] r;
    logic [1:0]  op;
    logic [2:0]  mode;
    begin
      for (n = 0; n < count; n = n + 1) begin
        prng_state = prng_next(prng_state);
        r = prng_state;
        a = prng_state;

        prng_state = prng_next(prng_state);
        b = prng_state;

        op = r[1:0];

        case (op)
          2'd0: begin
            case (r[3:2])
              2'd0: mode = 3'd0;
              2'd1: mode = 3'd1;
              default: mode = 3'd2;
            endcase
          end

          2'd1: begin
            mode = {2'b00, r[2]};
          end

          2'd2: begin
            case (r[4:3])
              2'd0: mode = 3'd0;
              2'd1: mode = 3'd1;
              default: mode = 3'd2;
            endcase
          end

          default: begin
            mode = r[7:5];
          end
        endcase

        // Frequently inject interesting values and operand relationships.
        case (r[11:8])
          4'd0:  a = 32'h0000_0000;
          4'd1:  a = 32'h8000_0000;
          4'd2:  a = 32'h7f80_0000;
          4'd3:  a = 32'hff80_0000;
          4'd4:  a = 32'h7fc0_0000;
          4'd5:  a = 32'h7f80_0001;
          4'd6:  a = 32'h3f80_0000;
          4'd7:  a = 32'hbf80_0000;
          4'd8:  b = a;
          4'd9:  b = {~a[31], a[30:0]};
          4'd10: b = a ^ 32'h0000_0001;
          default: begin
          end
        endcase

        do_op(a, b, op, mode);
      end
    end
  endtask

  // H3: create a long sink stall followed by irregular backpressure while
  // operations are being issued.  The FIFO scoreboard remains active throughout.
  task automatic run_stall_test;
    integer base;
    integer k;
    logic [31:0] sr;
    begin
      drain();
      base = accepted_count;
      bfm_out_ready(1'b1);

      fork
        begin
          random_ops(100);
          bfm_idle();
        end

        begin
          sr = 32'h3141_5926;
          wait (accepted_count > base);

          @(negedge clk);
          out_ready_i = 1'b0;
          repeat (25) @(negedge clk);

          for (k = 0; k < 120; k = k + 1) begin
            sr = prng_next(sr);
            out_ready_i = (sr[1:0] != 2'b00);
            @(negedge clk);
          end

          out_ready_i = 1'b1;
        end
      join

      drain();
    end
  endtask

  // S15: leave a nonzero-latency result pending, reset, then require silence.
  task automatic run_reset_flush;
    begin
      drain();
      bfm_out_ready(1'b1);

      do_op(32'h7fa1_2345, 32'h3f80_0000, OP_MINMAX, 3'd0);

      // Acceptance has occurred.  Stop the source and stall the result before
      // the next rising edge whenever the design has nonzero latency.
      bfm_idle();
      out_ready_i = 1'b0;

      repeat (4) @(negedge clk);

      flush_check = 1'b1;
      bfm_reset(4);

      // Keep the sink stalled across the first post-reset cycle.
      repeat (2) @(negedge clk);
      out_ready_i = 1'b1;

      repeat (100) @(negedge clk);
      flush_check = 1'b0;
    end
  endtask

  // ---------------------------------------------------------------------------
  // Main test sequence
  // ---------------------------------------------------------------------------
  initial begin : main_proc
    operand_a_i = 32'b0;
    operand_b_i = 32'b0;
    op_i        = 2'b0;
    op_mode_i   = 3'b0;
    in_valid_i  = 1'b0;
    out_ready_i = 1'b0;

    bfm_reset(4);

    // Guarantee the required backpressure floor even if a faulty design hangs
    // before the later, result-dependent stall test.
    repeat (25) @(negedge clk);
    bfm_out_ready(1'b1);

    run_sgnj();
    drain();

    run_minmax();
    drain();

    run_cmp();
    drain();

    run_classify();
    drain();

    random_ops(400);
    drain();

    run_stall_test();

    run_reset_flush();

    if (stall_cycles < 20) begin
      $display("FAIL H3 testbench produced only %0d stall cycles", stall_cycles);
      note_failure();
    end

    if (error_count == 0)
      finish_pass();
    else
      finish_fail();
  end

  // ---------------------------------------------------------------------------
  // Independent watchdog (S16)
  // ---------------------------------------------------------------------------
  initial begin : watchdog_proc
    #200_000_000;
    if (!finished) begin
      $display("FAIL S16 watchdog: no forward progress (possible H2 result loss)");
      finish_fail();
    end else begin
      $finish;
    end
  end

endmodule
