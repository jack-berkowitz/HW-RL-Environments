module stream_realign_tb;

  // -------------------------------------------------------------------------
  // Provided plumbing: clock, reset, driver, and watchdog support.
  // -------------------------------------------------------------------------
  logic clk = 1'b0;
  always #5 clk = ~clk;

  int bfm_cycle = 0;
  always @(posedge clk) if (rst_n) bfm_cycle <= bfm_cycle + 1;

  logic rst_n = 1'b0;
  logic clr   = 1'b0;

  task automatic bfm_reset(input int cycles = 5);
    begin
      @(negedge clk);
      rst_n = 1'b0;
      repeat (cycles) @(posedge clk);
      @(negedge clk);
      rst_n = 1'b1;
    end
  endtask

  task automatic bfm_clear();
    begin
      @(negedge clk);
      clr = 1'b1;
      @(negedge clk);
      clr = 1'b0;
      repeat (2) @(posedge clk);
    end
  endtask

  logic        ra = 1'b0, fst = 1'b0, lst = 1'b0;
  logic [3:0]  strb = 4'hF;
  logic [31:0] pdata = '0;
  logic [3:0]  pstrb = 4'hF;
  logic        pvalid = 1'b0, pready;
  logic [31:0] qdata;
  logic [3:0]  qstrb;
  logic        qvalid;
  logic        qready = 1'b1;

  stream_realign dut (
    .clk_i(clk), .rst_ni(rst_n), .clear_i(clr), .realign_i(ra), .first_i(fst),
    .last_i(lst), .strb_i(strb), .push_data_i(pdata), .push_strb_i(pstrb),
    .push_valid_i(pvalid), .push_ready_o(pready), .pop_data_o(qdata),
    .pop_strb_o(qstrb), .pop_valid_o(qvalid), .pop_ready_i(qready));

  typedef struct packed {
    logic [31:0] data;
    logic [3:0]  dstrb;
    logic        first;
    logic        last;
    logic        realign;
    logic [3:0]  lstrb;
  } bfm_beat_t;

  bfm_beat_t bfm_q [$];

  task automatic bfm_send(input logic [31:0] data, input bit first, input bit last,
                          input bit do_realign, input logic [3:0] lstrb,
                          input logic [3:0] dstrb = 4'hF);
    bfm_beat_t b;
    begin
      b.data = data;
      b.dstrb = dstrb;
      b.first = first;
      b.last = last;
      b.realign = do_realign;
      b.lstrb = lstrb;
      bfm_q.push_back(b);
    end
  endtask

  task automatic bfm_ready(input bit v);
    qready = v;
  endtask

  task automatic bfm_idle(input int max_cycles = 400);
    for (int t = 0; t < max_cycles; t++) begin
      @(posedge clk);
      if (bfm_q.size() == 0 && !pvalid) break;
    end
    repeat (6) @(posedge clk);
  endtask

  logic bfm_hs;
  always @(posedge clk)
    bfm_hs <= (rst_n && !clr) ? (pvalid & pready) : 1'b0;

  always @(negedge clk) begin
    if (!rst_n) begin
      pvalid = 1'b0;
    end else begin
      if (bfm_hs && bfm_q.size() > 0) begin
        void'(bfm_q.pop_front());
        pvalid = 1'b0;
      end
      if (!pvalid && bfm_q.size() > 0) begin
        pdata = bfm_q[0].data;
        pstrb = bfm_q[0].dstrb;
        fst   = bfm_q[0].first;
        lst   = bfm_q[0].last;
        strb  = bfm_q[0].lstrb;
        ra    = bfm_q[0].realign;
        pvalid = 1'b1;
      end
    end
  end

  // -------------------------------------------------------------------------
  // Verdict handling.
  // -------------------------------------------------------------------------
  logic finished = 1'b0;
  logic probe = 1'b0;

  task automatic fail(input string reason);
    begin
      if (finished === 1'b0) begin
        finished = 1'b1;
        $display("ERROR: %s", reason);
        $display("RESULT: FAIL");
        $finish;
      end
    end
  endtask

  task automatic set_ready(input bit v);
    begin
      @(negedge clk);
      qready = v;
    end
  endtask

  // -------------------------------------------------------------------------
  // Expected-output bookkeeping.  nalt == 0 means data is don't-care;
  // otherwise data must equal one of d0..d3.  This is used for L4.
  // -------------------------------------------------------------------------
  typedef struct packed {
    logic [31:0] d0;
    logic [31:0] d1;
    logic [31:0] d2;
    logic [31:0] d3;
    logic [2:0]  nalt;
    logic        chk_strb;
    logic [3:0]  strb;
    logic        kind;       // 0: transparent, 1: realigning
    logic [7:0]  id;
  } exp_beat_t;

  exp_beat_t exp_q [$];
  exp_beat_t mon_e;
  logic      mon_ok;

  task automatic exp_exact(input logic [31:0] data,
                           input logic is_realign,
                           input logic [7:0] id);
    exp_beat_t e;
    begin
      e.d0 = data;
      e.d1 = '0;
      e.d2 = '0;
      e.d3 = '0;
      e.nalt = 3'd1;
      e.chk_strb = is_realign;
      e.strb = is_realign ? 4'hF : 4'h0;
      e.kind = is_realign;
      e.id = id;
      exp_q.push_back(e);
    end
  endtask

  task automatic exp_alts(input logic [31:0] a,
                          input logic [31:0] b,
                          input logic [31:0] c,
                          input logic [2:0] n,
                          input logic [7:0] id);
    exp_beat_t e;
    begin
      e.d0 = a;
      e.d1 = b;
      e.d2 = c;
      e.d3 = '0;
      e.nalt = n;
      e.chk_strb = 1'b1;
      e.strb = 4'hF;
      e.kind = 1'b1;
      e.id = id;
      exp_q.push_back(e);
    end
  endtask

  function automatic integer popcount4(input logic [3:0] v);
    begin
      popcount4 = (v[0] ? 1 : 0) + (v[1] ? 1 : 0) +
                  (v[2] ? 1 : 0) + (v[3] ? 1 : 0);
    end
  endfunction

  function automatic logic [31:0] join_beat(input logic [31:0] retained,
                                            input logic [31:0] current,
                                            input integer r);
    begin
      if (r <= 0)
        join_beat = current;
      else if (r >= 4)
        join_beat = retained;
      else
        join_beat = (current << (8*r)) | (retained >> (8*(4-r)));
    end
  endfunction

  function automatic logic [31:0] make_data(input logic [7:0] salt,
                                            input integer idx);
    logic [7:0] base;
    begin
      base = salt + (idx * 4);
      make_data = {base + 8'd3, base + 8'd2, base + 8'd1, base};
    end
  endfunction

  // Output transfer checker.
  always @(posedge clk) begin
    if (rst_n && !clr) begin
      if ((qvalid !== 1'b0) && (qvalid !== 1'b1)) begin
        fail("X1: pop_valid_o is unknown after reset");
      end else if ((qvalid === 1'b1) && (qready === 1'b1)) begin
        if (exp_q.size() == 0) begin
          fail($sformatf("R1/R2/P1: unexpected output beat data=0x%08x strb=0x%x",
                         qdata, qstrb));
        end else begin
          mon_e = exp_q.pop_front();

          if (mon_e.nalt != 3'd0) begin
            mon_ok = 1'b0;
            if (qdata === mon_e.d0)
              mon_ok = 1'b1;
            if ((mon_e.nalt > 3'd1) && (qdata === mon_e.d1))
              mon_ok = 1'b1;
            if ((mon_e.nalt > 3'd2) && (qdata === mon_e.d2))
              mon_ok = 1'b1;
            if ((mon_e.nalt > 3'd3) && (qdata === mon_e.d3))
              mon_ok = 1'b1;

            if (!mon_ok) begin
              if (mon_e.kind)
                fail($sformatf("R2/R4/R5: output id %0d data=0x%08x, expected 0x%08x",
                               mon_e.id, qdata, mon_e.d0));
              else
                fail($sformatf("P1: transparent output id %0d data=0x%08x, expected 0x%08x",
                               mon_e.id, qdata, mon_e.d0));
            end
          end

          if (mon_e.chk_strb && (qstrb !== mon_e.strb))
            fail($sformatf("R3: output id %0d strobe=0x%x, expected 0x%x",
                           mon_e.id, qstrb, mon_e.strb));
        end
      end
    end
  end

  // X3 liveness monitor.  The source presents each beat at a falling edge.
  integer live_count = 0;
  always @(posedge clk) begin
    if (!rst_n || clr || !qready || !pvalid) begin
      live_count = 0;
    end else if (pready === 1'b1) begin
      live_count = 0;
    end else begin
      if (live_count >= 15)
        fail("X3: offered beat was not accepted within 16 cycles with pop_ready_i high");
      live_count = live_count + 1;
    end
  end

  // Wait for all offered input and all owed output to drain.
  task automatic drain_checks(input integer max_cycles);
    integer t;
    bit done;
    begin
      done = 1'b0;
      for (t = 0; t < max_cycles; t = t + 1) begin
        @(negedge clk);
        if ((exp_q.size() == 0) && (bfm_q.size() == 0) &&
            (pvalid === 1'b0)) begin
          done = 1'b1;
          t = max_cycles;
        end
      end

      if (!done) begin
        fail($sformatf("P1/R2/R6: timed out waiting for owed output (expected=%0d input=%0d pvalid=%b)",
                       exp_q.size(), bfm_q.size(), pvalid));
      end else begin
        repeat (4) @(negedge clk);

        if (exp_q.size() != 0)
          fail($sformatf("P1/R2/R6: %0d expected output beat(s) never arrived",
                         exp_q.size()));

        if (qready === 1'b1) begin
          if (qvalid === 1'b1)
            fail($sformatf("R1/R2/P1: output valid with no beat owed, data=0x%08x",
                           qdata));
          else if (qvalid !== 1'b0)
            fail("X1: pop_valid_o is unknown at the end of a phase");
        end
      end
    end
  endtask

  // -------------------------------------------------------------------------
  // Directed stimulus.
  // -------------------------------------------------------------------------

  task automatic test_transparent_handshake();
    integer t;
    logic [31:0] d;
    begin
      d = 32'hc001d00d;

      set_ready(1'b0);
      @(negedge clk);

      // H3 makes push_ready_o unimportant while pvalid is low, but P1 still
      // requires pop_valid_o to follow push_valid_i.
      if (qvalid !== 1'b0)
        fail("P1: pop_valid_o did not follow push_valid_i low");

      exp_exact(d, 1'b0, 8'h07);
      bfm_send(d, 1'b0, 1'b0, 1'b0, 4'h0, 4'h1);

      t = 0;
      while ((pvalid !== 1'b1) && (t < 10)) begin
        @(negedge clk);
        t = t + 1;
      end

      if (pvalid !== 1'b1) begin
        fail("P1: source failed to offer the transparent beat");
      end else begin
        if (pready !== 1'b0)
          fail("P1: push_ready_o did not follow pop_ready_i low");
        if (qvalid !== 1'b1)
          fail("P1: pop_valid_o did not follow push_valid_i high");
        if (qdata !== d)
          fail($sformatf("P1: transparent data=0x%08x, expected 0x%08x", qdata, d));
      end

      set_ready(1'b1);
      drain_checks(2000);
    end
  endtask

  task automatic queue_realign_line(input logic [3:0] first_s,
                                    input logic [7:0] salt,
                                    input logic [7:0] id_base);
    logic [31:0] d0, d1, d2, d3, d4;
    integer r;
    begin
      d0 = make_data(salt, 0);
      d1 = make_data(salt, 1);
      d2 = make_data(salt, 2);
      d3 = make_data(salt, 3);
      d4 = make_data(salt, 4);
      r = popcount4(first_s);

      // R1: the first beat is retained and produces no output.
      bfm_send(d0, 1'b1, 1'b0, 1'b1, first_s, ~first_s);

      // Nonzero strb_i values after the first deliberately differ from the
      // first strobe: R4 requires the rotation to remain fixed.
      exp_exact(join_beat(d0, d1, r), 1'b1, id_base + 8'd0);
      bfm_send(d1, 1'b0, 1'b0, 1'b1, 4'b0001, 4'b0000);

      exp_exact(join_beat(d1, d2, r), 1'b1, id_base + 8'd1);
      bfm_send(d2, 1'b0, 1'b0, 1'b1, 4'b0010, 4'b1111);

      exp_exact(join_beat(d2, d3, r), 1'b1, id_base + 8'd2);
      bfm_send(d3, 1'b0, 1'b0, 1'b1, 4'b0100, 4'b0101);

      // R6: last_i forces an output even with strb_i and push_strb_i clear.
      exp_exact(join_beat(d3, d4, r), 1'b1, id_base + 8'd3);
      bfm_send(d4, 1'b0, 1'b1, 1'b1, 4'b0000, 4'b0000);
    end
  endtask

  task automatic queue_suppressed_tests();
    logic [31:0] d0, d1, d2, d3, d4, d5;
    logic [31:0] e0, e1, e2, e3;
    integer r;
    begin
      // Two silently consumed beats.  L4 permits the retained value for the
      // next output to be d1, d2, or d3.
      d0 = make_data(8'h13, 0);
      d1 = make_data(8'h13, 1);
      d2 = make_data(8'h13, 2);
      d3 = make_data(8'h13, 3);
      d4 = make_data(8'h13, 4);
      d5 = make_data(8'h13, 5);
      r = popcount4(4'b0011);

      bfm_send(d0, 1'b1, 1'b0, 1'b1, 4'b0011, 4'b1100);

      exp_exact(join_beat(d0, d1, r), 1'b1, 8'h78);
      bfm_send(d1, 1'b0, 1'b0, 1'b1, 4'b0001, 4'b0000);

      // No output is owed for either of these beats, despite push_strb_i=F.
      bfm_send(d2, 1'b0, 1'b0, 1'b1, 4'b0000, 4'b1111);
      bfm_send(d3, 1'b0, 1'b0, 1'b1, 4'b0000, 4'b1111);

      exp_alts(join_beat(d1, d4, r),
               join_beat(d2, d4, r),
               join_beat(d3, d4, r),
               3'd3, 8'h79);
      bfm_send(d4, 1'b0, 1'b0, 1'b1, 4'b1000, 4'b0000);

      exp_exact(join_beat(d4, d5, r), 1'b1, 8'h7a);
      bfm_send(d5, 1'b0, 1'b1, 1'b1, 4'b0000, 4'b0000);

      // A suppressed beat immediately after the first: L4 again permits
      // either the first beat or the suppressed beat to be retained.
      e0 = make_data(8'h53, 0);
      e1 = make_data(8'h53, 1);
      e2 = make_data(8'h53, 2);
      e3 = make_data(8'h53, 3);
      r = popcount4(4'b0100);

      bfm_send(e0, 1'b1, 1'b0, 1'b1, 4'b0100, 4'b1011);
      bfm_send(e1, 1'b0, 1'b0, 1'b1, 4'b0000, 4'b1111);

      exp_alts(join_beat(e0, e2, r),
               join_beat(e1, e2, r),
               32'd0, 3'd2, 8'h7b);
      bfm_send(e2, 1'b0, 1'b0, 1'b1, 4'b0010, 4'b0000);

      exp_exact(join_beat(e2, e3, r), 1'b1, 8'h7c);
      bfm_send(e3, 1'b0, 1'b1, 1'b1, 4'b0000, 4'b0000);
    end
  endtask

  task automatic test_first_with_sink_not_ready();
    integer t;
    logic [31:0] d0, d1, d2, d3;
    begin
      d0 = make_data(8'hd0, 0);
      d1 = make_data(8'hd0, 1);
      d2 = make_data(8'hd0, 2);
      d3 = make_data(8'hd0, 3);

      set_ready(1'b0);
      bfm_send(d0, 1'b1, 1'b0, 1'b1, 4'b1111, 4'b0000);

      // L1 permits either accepting or holding the first beat here.  R1
      // forbids an output in either case.
      for (t = 0; t < 5; t = t + 1) begin
        @(negedge clk);
        if (qvalid !== 1'b0)
          fail("R1: first beat produced an output while the sink was not ready");
      end

      // R = 4, so these outputs are simply the retained input beats.
      exp_exact(d0, 1'b1, 8'h7d);
      bfm_send(d1, 1'b0, 1'b0, 1'b1, 4'b0001, 4'b0000);

      exp_exact(d1, 1'b1, 8'h7e);
      bfm_send(d2, 1'b0, 1'b0, 1'b1, 4'b0010, 4'b1111);

      exp_exact(d2, 1'b1, 8'h7f);
      bfm_send(d3, 1'b0, 1'b1, 1'b1, 4'b0000, 4'b0000);

      set_ready(1'b1);
      drain_checks(2000);
    end
  endtask

  // Create a registered, not-yet-transferred output beat if the design can
  // accept a producing beat while the sink is stopped.  This is used only to
  // observe reset/clear; designs that cannot do so are not penalized.
  task automatic make_pending(input logic [31:0] d0,
                              input logic [31:0] d1,
                              input logic [3:0] first_s,
                              input logic [7:0] id,
                              output bit pending);
    integer t;
    integer r;
    bit seen;
    begin
      pending = 1'b0;
      r = popcount4(first_s);

      set_ready(1'b1);
      bfm_send(d0, 1'b1, 1'b0, 1'b1, first_s, 4'h0);
      bfm_idle(100);

      set_ready(1'b0);
      exp_exact(join_beat(d0, d1, r), 1'b1, id);
      bfm_send(d1, 1'b0, 1'b0, 1'b1, 4'b0001, 4'h0);

      seen = 1'b0;
      for (t = 0; t < 12; t = t + 1) begin
        @(negedge clk);
        if ((qvalid === 1'b1) && (pvalid === 1'b0) &&
            (bfm_q.size() == 0)) begin
          pending = 1'b1;
          seen = 1'b1;
          t = 12;
        end
      end

      if (!seen) begin
        set_ready(1'b1);
        drain_checks(2000);
      end
    end
  endtask

  task automatic test_clear();
    bit pending;
    logic [31:0] d0, d1;
    begin
      d0 = make_data(8'h21, 0);
      d1 = make_data(8'h21, 1);
      make_pending(d0, d1, 4'b0001, 8'h81, pending);

      if (pending) begin
        // clear_i is synchronous: the already-valid output must still be
        // present until the active clock edge.
        clr = 1'b1;
        probe <= ~probe;
        @(probe);
        if (qvalid !== 1'b1)
          fail("X2: clear_i acted asynchronously instead of synchronously");

        @(negedge clk);
        clr = 1'b0;

        if (qvalid !== 1'b0) begin
          fail("X2: clear_i did not return the unit to its starting condition");
        end else begin
          if (exp_q.size() == 1)
            void'(exp_q.pop_front());
          else
            fail("X2: internal expected-output bookkeeping error after clear");

          repeat (2) begin
            @(negedge clk);
            if (qvalid !== 1'b0)
              fail("X2: output valid returned after clear_i");
          end
          set_ready(1'b1);
        end
      end else begin
        bfm_clear();
        @(negedge clk);
      end

      queue_realign_line(4'b0110, 8'hb0, 8'h90);
      drain_checks(2000);
    end
  endtask

  task automatic test_reset_async();
    bit pending;
    logic [31:0] d0, d1;
    begin
      d0 = make_data(8'h31, 0);
      d1 = make_data(8'h31, 1);
      make_pending(d0, d1, 4'b0001, 8'h82, pending);

      if (pending) begin
        // The probe resumes after NBA updates in this same falling-edge time
        // slot, well before the next rising edge.  Only an asynchronous reset
        // can have removed qvalid by then.
        rst_n = 1'b0;
        probe <= ~probe;
        @(probe);

        if (qvalid !== 1'b0) begin
          fail("X1: rst_ni is not asynchronous and active low");
        end else begin
          if (exp_q.size() == 1)
            void'(exp_q.pop_front());
          else
            fail("X1: internal expected-output bookkeeping error after reset");

          repeat (3) begin
            @(negedge clk);
            if (qvalid !== 1'b0)
              fail("X1: unit completed/retained a beat while reset was asserted");
          end

          rst_n = 1'b1;
          qready = 1'b1;
        end
      end else begin
        bfm_reset(3);
        qready = 1'b1;
      end

      @(negedge clk);
      if (qvalid !== 1'b0)
        fail("X1: pop_valid_o was not low after reset with inputs quiet");

      queue_realign_line(4'b1001, 8'he0, 8'ha0);
      drain_checks(2000);
    end
  endtask

  // -------------------------------------------------------------------------
  // Main sequence.
  // -------------------------------------------------------------------------
  initial begin : main_sequence
    bfm_reset(5);

    @(negedge clk);
    if (qvalid !== 1'b0)
      fail("X1: pop_valid_o not low after the initial reset");

    // P1/P2/L3: transparent data and handshake, with arbitrary input strobes.
    // pop_strb_o is deliberately not checked in this mode.
    exp_exact(32'h11223344, 1'b0, 8'h01);
    bfm_send(32'h11223344, 1'b0, 1'b0, 1'b0, 4'h0, 4'h0);

    exp_exact(32'h55667788, 1'b0, 8'h02);
    bfm_send(32'h55667788, 1'b1, 1'b0, 1'b0, 4'hF, 4'h1);

    exp_exact(32'h99aabbcc, 1'b0, 8'h03);
    bfm_send(32'h99aabbcc, 1'b0, 1'b1, 1'b0, 4'h0, 4'h2);

    exp_exact(32'hdeadbeef, 1'b0, 8'h04);
    bfm_send(32'hdeadbeef, 1'b1, 1'b1, 1'b0, 4'h5, 4'hA);

    exp_exact(32'h01234567, 1'b0, 8'h05);
    bfm_send(32'h01234567, 1'b0, 1'b0, 1'b0, 4'hA, 4'hF);

    exp_exact(32'h89abcdef, 1'b0, 8'h06);
    bfm_send(32'h89abcdef, 1'b0, 1'b0, 1'b0, 4'hF, 4'h5);

    drain_checks(2000);
    test_transparent_handshake();

    // R = 0,1,1,2,3,4.  The non-obvious first strobes check popcount rather
    // than binary value, and R=4 checks that it is not reduced modulo four.
    queue_realign_line(4'b0000, 8'h00, 8'h10);
    queue_realign_line(4'b0001, 8'h20, 8'h20);
    queue_realign_line(4'b1000, 8'h40, 8'h30);
    queue_realign_line(4'b0101, 8'h60, 8'h40);
    queue_realign_line(4'b1011, 8'h80, 8'h50);
    queue_realign_line(4'b1111, 8'ha0, 8'h60);
    drain_checks(2000);

    // R1 takes priority even when first_i and last_i arrive together.
    bfm_send(32'hffffffff, 1'b1, 1'b1, 1'b1, 4'b0111, 4'h0);
    queue_realign_line(4'b0010, 8'hc0, 8'h70);
    drain_checks(2000);

    // R2/R6 suppression count and L4 retained-beat latitude.
    queue_suppressed_tests();
    drain_checks(2000);

    // L1: both choices for first-beat acceptance under backpressure pass.
    test_first_with_sink_not_ready();

    // X2 and X1.
    test_clear();
    test_reset_async();

    drain_checks(50);

    if (exp_q.size() != 0)
      fail("P1/R2/R6: expected-output queue not empty at end of test");

    if (finished === 1'b0) begin
      finished = 1'b1;
      $display("RESULT: PASS");
      $finish;
    end
  end

  // -------------------------------------------------------------------------
  // Watchdog: a design that never accepts a beat must still produce a verdict.
  // -------------------------------------------------------------------------
  initial begin : watchdog
    #2_000_000;
    fail("X3/watchdog: no verdict reached");
  end

endmodule
