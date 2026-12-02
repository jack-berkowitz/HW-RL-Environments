`timescale 1ns/1ps

module fp_noncomp_tb;

  // -------------------------------------------------------------------------
  // DUT connections
  // -------------------------------------------------------------------------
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

  // -------------------------------------------------------------------------
  // Clock and reset
  // -------------------------------------------------------------------------
  initial begin
    clk = 1'b0;
    forever #5 clk = ~clk;
  end

  initial rst_n = 1'b0;

  // -------------------------------------------------------------------------
  // Bookkeeping
  // -------------------------------------------------------------------------
  localparam integer TEST_VALUE_COUNT = 32;

  typedef struct packed {
    logic [31:0] result;
    logic [9:0]  class_mask;
    logic [4:0]  status;
    logic        check_result;
    logic        check_class;
    logic [1:0]  op;
    logic [2:0]  mode;
    integer      id;
  } exp_t;

  exp_t exp_q[$];
  exp_t mon_new_exp;
  exp_t mon_got_exp;

  integer errors;
  integer accept_seq;
  integer ready_low_cycles;
  logic   after_reset;

  integer ti;
  integer tj;
  integer tk;
  integer bp_i;
  integer bp_wait;
  integer rnd_idx;

  logic [31:0] stim_a;
  logic [31:0] stim_b;
  logic [1:0]  stim_op;
  logic [2:0]  stim_mode;
  logic [31:0] rng_state;

  task automatic fail(input string req_name, input string msg);
    begin
      $display("FAIL %s: %s", req_name, msg);
      errors = errors + 1;
      if (errors >= 50) begin
        $display("RESULT: FAIL");
        $finish;
      end
    end
  endtask

  // -------------------------------------------------------------------------
  // Reference model
  // -------------------------------------------------------------------------
  function automatic logic is_nan(input logic [31:0] v);
    begin
      is_nan = (v[30:23] == 8'hff) && (v[22:0] != 23'b0);
    end
  endfunction

  function automatic logic is_snan(input logic [31:0] v);
    begin
      is_snan = (v[30:23] == 8'hff) && (v[22:0] != 23'b0) && !v[22];
    end
  endfunction

  function automatic logic [9:0] classify_value(input logic [31:0] v);
    logic        s;
    logic [7:0]  e_field;
    logic [22:0] frac;
    begin
      s       = v[31];
      e_field = v[30:23];
      frac    = v[22:0];
      classify_value = 10'b0;

      if ((e_field == 8'hff) && (frac != 23'b0)) begin
        if (frac[22])
          classify_value[9] = 1'b1;
        else
          classify_value[8] = 1'b1;
      end else if (e_field == 8'hff) begin
        if (s)
          classify_value[0] = 1'b1;
        else
          classify_value[7] = 1'b1;
      end else if ((e_field == 8'h00) && (frac == 23'b0)) begin
        if (s)
          classify_value[3] = 1'b1;
        else
          classify_value[4] = 1'b1;
      end else if (e_field == 8'h00) begin
        if (s)
          classify_value[2] = 1'b1;
        else
          classify_value[5] = 1'b1;
      end else begin
        if (s)
          classify_value[1] = 1'b1;
        else
          classify_value[6] = 1'b1;
      end
    end
  endfunction

  // Returns -1, 0, +1.  minmax_zero selects the MINMAX-only -0 < +0 rule.
  function automatic integer compare_values(
    input logic [31:0] a,
    input logic [31:0] b,
    input logic        minmax_zero
  );
    begin
      if ((a[30:0] == 31'b0) && (b[30:0] == 31'b0)) begin
        if (a[31] == b[31]) begin
          compare_values = 0;
        end else if (minmax_zero) begin
          if (a[31])
            compare_values = -1;
          else
            compare_values = 1;
        end else begin
          compare_values = 0;
        end
      end else if (a[31] != b[31]) begin
        if (a[31])
          compare_values = -1;
        else
          compare_values = 1;
      end else if (!a[31]) begin
        if (a[30:0] < b[30:0])
          compare_values = -1;
        else if (a[30:0] > b[30:0])
          compare_values = 1;
        else
          compare_values = 0;
      end else begin
        if (a[30:0] < b[30:0])
          compare_values = 1;
        else if (a[30:0] > b[30:0])
          compare_values = -1;
        else
          compare_values = 0;
      end
    end
  endfunction

  task automatic make_expected(
    input  logic [31:0] a,
    input  logic [31:0] b,
    input  logic [1:0]  op,
    input  logic [2:0]  mode,
    input  integer      id,
    output exp_t        e
  );
    integer c;
    logic   a_nan;
    logic   b_nan;
    begin
      e = '0;
      e.id    = id;
      e.op    = op;
      e.mode  = mode;
      e.check_result = 1'b1;
      e.check_class  = 1'b0;

      a_nan = is_nan(a);
      b_nan = is_nan(b);
      c = 0;

      case (op)
        2'd0: begin
          // SGNJ: payload is copied even for either kind of NaN.
          case (mode)
            3'd0: e.result = {b[31], a[30:0]};
            3'd1: e.result = {~b[31], a[30:0]};
            3'd2: e.result = {a[31] ^ b[31], a[30:0]};
            default: e.result = {a[31], a[30:0]};
          endcase
          e.status = 5'b00000;
        end

        2'd1: begin
          // MINMAX: IEEE 754-2008 minNum/maxNum behaviour, as required by S4.
          if (a_nan && b_nan) begin
            e.result = 32'h7fc0_0000;
          end else if (a_nan) begin
            e.result = b;
          end else if (b_nan) begin
            e.result = a;
          end else begin
            c = compare_values(a, b, 1'b1);
            if (mode == 3'd0) begin
              if (c <= 0)
                e.result = a;
              else
                e.result = b;
            end else begin
              if (c >= 0)
                e.result = a;
              else
                e.result = b;
            end
          end

          if (is_snan(a) || is_snan(b))
            e.status = 5'b10000;
          else
            e.status = 5'b00000;
        end

        2'd2: begin
          // CMP
          if (mode == 3'd2) begin
            // FEQ: quiet comparison.
            if (a_nan || b_nan) begin
              e.result = 32'h0000_0000;
              if (is_snan(a) || is_snan(b))
                e.status = 5'b10000;
              else
                e.status = 5'b00000;
            end else begin
              c = compare_values(a, b, 1'b0);
              if (c == 0)
                e.result = 32'h0000_0001;
              else
                e.result = 32'h0000_0000;
              e.status = 5'b00000;
            end
          end else begin
            // FLE/FLT: signalling comparison.
            if (a_nan || b_nan) begin
              e.result = 32'h0000_0000;
              e.status = 5'b10000;
            end else begin
              c = compare_values(a, b, 1'b0);
              if (mode == 3'd0) begin
                if (c <= 0)
                  e.result = 32'h0000_0001;
                else
                  e.result = 32'h0000_0000;
              end else begin
                if (c < 0)
                  e.result = 32'h0000_0001;
                else
                  e.result = 32'h0000_0000;
              end
              e.status = 5'b00000;
            end
          end
        end

        2'd3: begin
          // CLASSIFY: result_o is deliberately not checked.
          e.check_result = 1'b0;
          e.check_class  = 1'b1;
          e.class_mask   = classify_value(a);
          e.status       = 5'b00000;
        end

        default: begin
          e.check_result = 1'b0;
          e.check_class  = 1'b0;
          e.status       = 5'b00000;
        end
      endcase
    end
  endtask

  // -------------------------------------------------------------------------
  // Handshake monitor and scoreboard
  // -------------------------------------------------------------------------
  always @(posedge clk) begin : monitor_blk
    if (!rst_n) begin
      // Reset discards all work accepted before or during reset.
      exp_q.delete();
      after_reset = 1'b1;
    end else begin
      if (after_reset) begin
        if (out_valid_o !== 1'b0) begin
          fail("S15", $sformatf(
            "out_valid_o was not low on the first cycle after reset release (got %b)",
            out_valid_o));
        end
        after_reset = 1'b0;
      end

      if (out_ready_i === 1'b0)
        ready_low_cycles = ready_low_cycles + 1;

      if ((out_valid_o !== 1'b0) && (out_valid_o !== 1'b1)) begin
        fail("H2", $sformatf("out_valid_o is unknown: %b", out_valid_o));
      end

      // An acceptance appends its prediction before any same-edge delivery.
      if ((in_valid_i === 1'b1) && (in_ready_o === 1'b1)) begin
        make_expected(operand_a_i, operand_b_i, op_i, op_mode_i,
                      accept_seq, mon_new_exp);
        exp_q.push_back(mon_new_exp);
        accept_seq = accept_seq + 1;
      end

      if ((out_valid_o === 1'b1) && (out_ready_i === 1'b1)) begin
        if (exp_q.size() == 0) begin
          fail("H2/S15", $sformatf(
            "unexpected result: result=%08x class=%03x status=%02x",
            result_o, class_mask_o, status_o));
        end else begin
          mon_got_exp = exp_q.pop_front();

          if (mon_got_exp.check_result &&
              (result_o !== mon_got_exp.result)) begin
            case (mon_got_exp.op)
              2'd0: fail("S1", $sformatf(
                "id=%0d SGNJ result=%08x expected=%08x",
                mon_got_exp.id, result_o, mon_got_exp.result));
              2'd1: fail("S3/S4/S5", $sformatf(
                "id=%0d MINMAX mode=%0d result=%08x expected=%08x",
                mon_got_exp.id, mon_got_exp.mode,
                result_o, mon_got_exp.result));
              2'd2: fail("S7/S8/S9/S10", $sformatf(
                "id=%0d CMP mode=%0d result=%08x expected=%08x",
                mon_got_exp.id, mon_got_exp.mode,
                result_o, mon_got_exp.result));
              default: fail("S7", $sformatf(
                "id=%0d unexpected result=%08x expected=%08x",
                mon_got_exp.id, result_o, mon_got_exp.result));
            endcase
          end

          if (mon_got_exp.check_class &&
              (class_mask_o !== mon_got_exp.class_mask)) begin
            fail("S12", $sformatf(
              "id=%0d class_mask=%03x expected=%03x",
              mon_got_exp.id, class_mask_o, mon_got_exp.class_mask));
          end

          if (status_o !== mon_got_exp.status) begin
            case (mon_got_exp.op)
              2'd0: fail("S2/S14", $sformatf(
                "id=%0d SGNJ status=%02x expected=%02x",
                mon_got_exp.id, status_o, mon_got_exp.status));
              2'd1: fail("S6/S14", $sformatf(
                "id=%0d MINMAX status=%02x expected=%02x",
                mon_got_exp.id, status_o, mon_got_exp.status));
              2'd2: fail("S8/S9/S11/S14", $sformatf(
                "id=%0d CMP status=%02x expected=%02x",
                mon_got_exp.id, status_o, mon_got_exp.status));
              default: fail("S13/S14", $sformatf(
                "id=%0d CLASSIFY status=%02x expected=%02x",
                mon_got_exp.id, status_o, mon_got_exp.status));
            endcase
          end
        end
      end
    end
  end

  // -------------------------------------------------------------------------
  // Bus-functional tasks
  // -------------------------------------------------------------------------
  task automatic bfm_reset(input int cycles = 4);
    begin
      @(negedge clk);
      rst_n = 1'b0;
      repeat (cycles) @(posedge clk);
      @(negedge clk);
      rst_n = 1'b1;
    end
  endtask

  task automatic bfm_issue(
    input logic [31:0] a,
    input logic [31:0] b,
    input logic [1:0]  op,
    input logic [2:0]  mode
  );
    begin
      @(negedge clk);
      operand_a_i = a;
      operand_b_i = b;
      op_i        = op;
      op_mode_i   = mode;
      in_valid_i  = 1'b1;
      forever begin
        @(posedge clk);
        if (in_ready_o)
          break;
      end
    end
  endtask

  task automatic bfm_idle();
    begin
      @(negedge clk);
      in_valid_i = 1'b0;
    end
  endtask

  task automatic bfm_out_ready(input logic value);
    begin
      @(negedge clk);
      out_ready_i = value;
    end
  endtask

  task automatic run_op(
    input logic [31:0] a,
    input logic [31:0] b,
    input logic [1:0]  op,
    input logic [2:0]  mode
  );
    begin
      bfm_issue(a, b, op, mode);
      bfm_idle();
    end
  endtask

  task automatic wait_empty();
    begin
      while (exp_q.size() != 0)
        @(negedge clk);
    end
  endtask

  // -------------------------------------------------------------------------
  // Directed operand collection
  // -------------------------------------------------------------------------
  task automatic get_test_value(
    input  integer      idx,
    output logic [31:0] value
  );
    begin
      case (idx)
        0:  value = 32'h0000_0000; // +0
        1:  value = 32'h8000_0000; // -0
        2:  value = 32'h3f80_0000; // +1.0
        3:  value = 32'hbf80_0000; // -1.0
        4:  value = 32'h4000_0000; // +2.0
        5:  value = 32'hc000_0000; // -2.0
        6:  value = 32'h3f00_0000; // +0.5
        7:  value = 32'hbf00_0000; // -0.5
        8:  value = 32'h7f80_0000; // +infinity
        9:  value = 32'hff80_0000; // -infinity
        10: value = 32'h0000_0001; // smallest +subnormal
        11: value = 32'h8000_0001; // smallest -subnormal
        12: value = 32'h007f_ffff; // largest +subnormal
        13: value = 32'hff80_0000 ^ 32'h7f00_0000; // -max subnormal pattern
        14: value = 32'h0080_0000; // smallest +normal
        15: value = 32'h8080_0000; // smallest -normal
        16: value = 32'h7f7f_ffff; // largest +normal
        17: value = 32'hff7f_ffff; // largest -normal
        18: value = 32'h7fc0_0000; // canonical qNaN
        19: value = 32'hffc0_0000; // negative qNaN
        20: value = 32'h7fc1_2345; // qNaN with payload
        21: value = 32'h7f80_0001; // sNaN
        22: value = 32'hff80_0001; // negative sNaN
        23: value = 32'h7fbf_ffff; // sNaN, bit 22 clear
        24: value = 32'h7fff_ffff; // qNaN, all payload bits set
        25: value = 32'h3f80_0001;
        26: value = 32'hbf80_0001;
        27: value = 32'h0080_0001;
        28: value = 32'h7f7f_fffe;
        29: value = 32'h3380_0000;
        30: value = 32'h4b18_9680;
        31: value = 32'hdead_beef;
        default: value = 32'h0000_0000;
      endcase
    end
  endtask

  function automatic [31:0] prng_next(input logic [31:0] x);
    logic [31:0] y;
    begin
      y = x;
      y = y ^ (y << 13);
      y = y ^ (y >> 17);
      y = y ^ (y << 5);
      prng_next = y;
    end
  endfunction

  task automatic issue_indexed(input integer idx);
    logic [31:0] a_v;
    logic [31:0] b_v;
    logic [1:0]  op_v;
    logic [2:0]  mode_v;
    integer      sel;
    begin
      get_test_value(idx % TEST_VALUE_COUNT, a_v);
      get_test_value(TEST_VALUE_COUNT - 1 - (idx % TEST_VALUE_COUNT), b_v);

      sel = idx & 3;
      case (sel)
        0: begin
          op_v = 2'd0;
          case (idx % 3)
            0: mode_v = 3'd0;
            1: mode_v = 3'd1;
            default: mode_v = 3'd2;
          endcase
        end
        1: begin
          op_v = 2'd1;
          if ((idx % 2) == 0)
            mode_v = 3'd0;
          else
            mode_v = 3'd1;
        end
        2: begin
          op_v = 2'd2;
          case (idx % 3)
            0: mode_v = 3'd0;
            1: mode_v = 3'd1;
            default: mode_v = 3'd2;
          endcase
        end
        default: begin
          op_v = 2'd3;
          case (idx % 8)
            0: mode_v = 3'd0;
            1: mode_v = 3'd1;
            2: mode_v = 3'd2;
            3: mode_v = 3'd3;
            4: mode_v = 3'd4;
            5: mode_v = 3'd5;
            6: mode_v = 3'd6;
            default: mode_v = 3'd7;
          endcase
        end
      endcase

      bfm_issue(a_v, b_v, op_v, mode_v);
    end
  endtask

  // -------------------------------------------------------------------------
  // Watchdog: independent, unconditional termination (S16)
  // -------------------------------------------------------------------------
  initial begin
    #200_000_000;
    $display("FAIL S16: watchdog timeout, no forward progress");
    $display("RESULT: FAIL");
    $finish;
  end

  // -------------------------------------------------------------------------
  // Test sequence
  // -------------------------------------------------------------------------
  initial begin : main_test
    operand_a_i = 32'b0;
    operand_b_i = 32'b0;
    op_i        = 2'b0;
    op_mode_i   = 3'b0;
    in_valid_i  = 1'b0;
    out_ready_i = 1'b0;

    errors           = 0;
    accept_seq       = 0;
    ready_low_cycles = 0;
    after_reset      = 1'b0;
    rng_state        = 32'h1bad_f00d;

    bfm_reset(4);
    bfm_out_ready(1'b1);

    // SGNJ: all payload classes and both possible injected signs.
    for (ti = 0; ti < TEST_VALUE_COUNT; ti = ti + 1) begin
      get_test_value(ti, stim_a);
      for (tj = 0; tj < TEST_VALUE_COUNT; tj = tj + 1) begin
        get_test_value(tj, stim_b);
        for (tk = 0; tk < 3; tk = tk + 1) begin
          run_op(stim_a, stim_b, 2'd0, tk[2:0]);
        end
      end
    end
    wait_empty();

    // MINMAX: every directed pair, in both operand orders, min and max.
    for (ti = 0; ti < TEST_VALUE_COUNT; ti = ti + 1) begin
      get_test_value(ti, stim_a);
      for (tj = 0; tj < TEST_VALUE_COUNT; tj = tj + 1) begin
        get_test_value(tj, stim_b);
        for (tk = 0; tk < 2; tk = tk + 1) begin
          run_op(stim_a, stim_b, 2'd1, tk[2:0]);
        end
      end
    end
    wait_empty();

    // CMP: every directed pair and all three comparison variants.
    for (ti = 0; ti < TEST_VALUE_COUNT; ti = ti + 1) begin
      get_test_value(ti, stim_a);
      for (tj = 0; tj < TEST_VALUE_COUNT; tj = tj + 1) begin
        get_test_value(tj, stim_b);
        for (tk = 0; tk < 3; tk = tk + 1) begin
          run_op(stim_a, stim_b, 2'd2, tk[2:0]);
        end
      end
    end
    wait_empty();

    // CLASSIFY: every class, with ignored operand and mode varied.
    for (ti = 0; ti < TEST_VALUE_COUNT; ti = ti + 1) begin
      get_test_value(ti, stim_a);
      get_test_value(TEST_VALUE_COUNT - 1 - ti, stim_b);
      run_op(stim_a, 32'h0000_0000, 2'd3, 3'd0);
      run_op(stim_a, 32'hffff_ffff, 2'd3, 3'd7);
      run_op(stim_a, stim_b,         2'd3, ti[2:0]);
    end
    wait_empty();

    // Deterministic pseudo-random traffic, biased toward interesting values.
    for (ti = 0; ti < 600; ti = ti + 1) begin
      rng_state = prng_next(rng_state);
      stim_op = rng_state[1:0];

      case (stim_op)
        2'd0: begin
          case (rng_state[4:3])
            2'd0: stim_mode = 3'd0;
            2'd1: stim_mode = 3'd1;
            default: stim_mode = 3'd2;
          endcase
        end
        2'd1: begin
          if (rng_state[3])
            stim_mode = 3'd1;
          else
            stim_mode = 3'd0;
        end
        2'd2: begin
          case (rng_state[4:3])
            2'd0: stim_mode = 3'd0;
            2'd1: stim_mode = 3'd1;
            default: stim_mode = 3'd2;
          endcase
        end
        default: stim_mode = rng_state[6:4];
      endcase

      if (rng_state[8]) begin
        rnd_idx = rng_state[15:8];
        rnd_idx = rnd_idx % TEST_VALUE_COUNT;
        get_test_value(rnd_idx, stim_a);
      end else begin
        rng_state = prng_next(rng_state);
        stim_a = rng_state;
      end

      if (rng_state[9]) begin
        rnd_idx = rng_state[23:16];
        rnd_idx = rnd_idx % TEST_VALUE_COUNT;
        get_test_value(rnd_idx, stim_b);
      end else begin
        rng_state = prng_next(rng_state);
        stim_b = rng_state;
      end

      run_op(stim_a, stim_b, stim_op, stim_mode);
    end
    wait_empty();

    // Preload one operation with ready high, then stall its result.  This
    // guarantees real out_valid && !out_ready cycles on ordinary pipelines.
    bfm_out_ready(1'b1);
    bfm_issue(32'h7f80_0001, 32'h8000_0000, 2'd0, 3'd0);
    @(negedge clk);
    in_valid_i  = 1'b0;
    out_ready_i = 1'b0;

    bp_wait = 0;
    while ((out_valid_o !== 1'b1) && (bp_wait < 200)) begin
      @(negedge clk);
      bp_wait = bp_wait + 1;
    end
    repeat (25) @(negedge clk);
    bfm_out_ready(1'b1);
    wait_empty();

    // Sustained backpressure with many operations offered.  The sink always
    // releases ready after a bounded time, so a design that throttles in_ready
    // cannot deadlock the source.
    bfm_out_ready(1'b0);
    fork
      begin : bp_source
        for (bp_i = 0; bp_i < 24; bp_i = bp_i + 1)
          issue_indexed(bp_i);
        bfm_idle();
      end
      begin : bp_sink
        repeat (30) @(negedge clk);
        bfm_out_ready(1'b1);
      end
    join
    wait_empty();

    // Reset must discard an accepted operation whose result has not yet been
    // delivered.  The distinctive result also guards against later aliasing.
    bfm_out_ready(1'b1);
    bfm_issue(32'h7fc5_4321, 32'h0000_0000, 2'd0, 3'd0);
    @(negedge clk);
    in_valid_i  = 1'b0;
    out_ready_i = 1'b0;

    bfm_reset(4);
    bfm_out_ready(1'b1);
    repeat (8) @(negedge clk);

    // Post-reset traffic: functionality must resume, and the first expected
    // result is deliberately different from the discarded pre-reset result.
    run_op(32'h3f80_0000, 32'h4000_0000, 2'd2, 3'd1); // 1.0 < 2.0
    run_op(32'hff80_0000, 32'h0000_0000, 2'd3, 3'd0); // -infinity class
    run_op(32'h7fc0_0000, 32'h3f80_0000, 2'd1, 3'd0); // min(qNaN, 1.0)
    wait_empty();

    // Catch duplicate or otherwise unexpected trailing deliveries.
    repeat (4) @(negedge clk);

    if (ready_low_cycles < 20)
      fail("H3", "testbench did not hold out_ready_i low for 20 cycles");

    if (exp_q.size() != 0)
      fail("H2", "test ended with undelivered accepted operations");

    if (errors == 0)
      $display("RESULT: PASS");
    else
      $display("RESULT: FAIL");

    $finish;
  end

endmodule
