module stream_realign_tb;

  /* verilator lint_off MULTIDRIVEN */

  // ---------------------------------------------------------------------------
  // PROVIDED PLUMBING -- moves beats, checks nothing.
  // ---------------------------------------------------------------------------
  logic clk = 1'b0;
  always #5 clk = ~clk;

  int bfm_cycle = 0;
  always @(posedge clk) if (rst_n) bfm_cycle <= bfm_cycle + 1;

  logic rst_n = 1'b0;
  logic clr   = 1'b0;

  task automatic bfm_reset(input int cycles = 5);
    @(negedge clk);
    rst_n = 1'b0;
    repeat (cycles) @(posedge clk);
    @(negedge clk);
    rst_n = 1'b1;
  endtask

  task automatic bfm_clear();
    @(negedge clk) clr = 1'b1;
    @(negedge clk) clr = 1'b0;
    repeat (2) @(posedge clk);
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
    b.data = data; b.dstrb = dstrb; b.first = first; b.last = last;
    b.realign = do_realign; b.lstrb = lstrb;
    bfm_q.push_back(b);
  endtask

  task automatic bfm_ready(input bit v); qready = v; endtask

  task automatic bfm_idle(input int max_cycles = 400);
    for (int t = 0; t < max_cycles; t++) begin
      @(posedge clk);
      if (bfm_q.size() == 0 && !pvalid) break;
    end
    repeat (6) @(posedge clk);
  endtask

  logic bfm_hs;
  always @(posedge clk) bfm_hs <= (rst_n && !clr) ? (pvalid & pready) : 1'b0;

  always @(negedge clk) begin
    if (!rst_n) begin
      pvalid = 1'b0;
    end else begin
      if (bfm_hs && bfm_q.size() > 0) begin void'(bfm_q.pop_front()); pvalid = 1'b0; end
      if (!pvalid && bfm_q.size() > 0) begin
        pdata = bfm_q[0].data;  pstrb = bfm_q[0].dstrb; fst = bfm_q[0].first;
        lst   = bfm_q[0].last;  strb  = bfm_q[0].lstrb; ra  = bfm_q[0].realign;
        pvalid = 1'b1;
      end
    end
  end

  // ---------------------------------------------------------------------------
  // Checker state and expected-output bookkeeping
  // ---------------------------------------------------------------------------
  typedef struct packed {
    logic [31:0] data0;
    logic [31:0] data1;
    logic        has_alt;
    logic        chk_strb;
    logic [31:0] tag;
  } exp_beat_t;

  exp_beat_t exp_q [$];

  // 0: no output checking, 1: realigned output checking, 2: transparent checking
  integer mon_mode = 0;
  logic   async_check_pending = 1'b0;
  integer offer_count = 0;
  logic   mon_match = 1'b0;
  logic   done = 1'b0;

  function automatic integer pop4(input logic [3:0] s);
    integer n;
    begin
      n = 0;
      if (s[0]) n = n + 1;
      if (s[1]) n = n + 1;
      if (s[2]) n = n + 1;
      if (s[3]) n = n + 1;
      pop4 = n;
    end
  endfunction

  function automatic logic [31:0] rot_join(
    input logic [31:0] retained,
    input logic [31:0] current,
    input integer r
  );
    begin
      case (r)
        0: rot_join = current;
        1: rot_join = (current << 8)  | (retained >> 24);
        2: rot_join = (current << 16) | (retained >> 16);
        3: rot_join = (current << 24) | (retained >> 8);
        4: rot_join = retained;
        default: rot_join = 32'hxxxxxxxx;
      endcase
    end
  endfunction

  task automatic fail_now(input string clause, input string reason);
    begin
      if (!done) begin
        done = 1'b1;
        $display("CHECK FAILURE [%s]: %s", clause, reason);
        $display("RESULT: FAIL");
        $finish;
      end
    end
  endtask

  task automatic add_exp(
    input logic [31:0] d,
    input logic chk,
    input integer tag
  );
    exp_beat_t e;
    begin
      e.data0 = d;
      e.data1 = 32'h0;
      e.has_alt = 1'b0;
      e.chk_strb = chk;
      e.tag = tag;
      exp_q.push_back(e);
    end
  endtask

  task automatic add_exp_alt(
    input logic [31:0] d0,
    input logic [31:0] d1,
    input logic chk,
    input integer tag
  );
    exp_beat_t e;
    begin
      e.data0 = d0;
      e.data1 = d1;
      e.has_alt = 1'b1;
      e.chk_strb = chk;
      e.tag = tag;
      exp_q.push_back(e);
    end
  endtask

  // ---------------------------------------------------------------------------
  // Handshake-time checks
  // ---------------------------------------------------------------------------
  always @(posedge clk) begin : check_monitor
    // X1: an asynchronously reset unit must not still present an originated
    // output at the first rising edge after reset assertion.
    if (async_check_pending) begin
      if (qvalid !== 1'b0)
        fail_now("X1", "pop_valid_o survived asynchronous reset assertion");
    end

    if (!rst_n || clr) begin
      offer_count = 0;
    end else begin
      // X3: with the sink ready, an offered beat must move within 16 cycles.
      if (qready !== 1'b1) begin
        offer_count = 0;
      end else if (pvalid === 1'b1) begin
        if (pready === 1'b1) begin
          offer_count = 0;
        end else begin
          offer_count = offer_count + 1;
          if (offer_count >= 16)
            fail_now("X3", "input beat was not accepted within 16 cycles");
        end
      end else begin
        offer_count = 0;
      end

      if (mon_mode == 1) begin
        // R2/R3/R4/R5: outputs are checked in transaction order at handshake.
        if ((qvalid === 1'b1) && (qready === 1'b1)) begin
          if (exp_q.size() == 0) begin
            fail_now("R2", "realigning unit produced an output beat that was not owed");
          end else begin
            mon_match = (qdata === exp_q[0].data0);
            if ((exp_q[0].has_alt === 1'b1) && (qdata === exp_q[0].data1))
              mon_match = 1'b1;

            if (mon_match !== 1'b1) begin
              $display("  output tag=%0d expected=%08x alt=%08x has_alt=%0d got=%08x",
                       exp_q[0].tag, exp_q[0].data0, exp_q[0].data1,
                       exp_q[0].has_alt, qdata);
              fail_now("R2/R4/R5", "realigned output data or byte carry mismatch");
            end

            if ((exp_q[0].chk_strb === 1'b1) && (qstrb !== 4'hF)) begin
              $display("  output tag=%0d strobe=%04b, expected 1111",
                       exp_q[0].tag, qstrb);
              fail_now("R3", "realigned output strobe was not all ones");
            end

            void'(exp_q.pop_front());
          end
        end
      end else if (mon_mode == 2) begin
        // P1: transparent data path and identical handshakes.
        // L3: qstrb is deliberately not examined in this mode.
        if (qvalid !== pvalid)
          fail_now("P1", "transparent pop_valid_o did not follow push_valid_i");

        if (pvalid === 1'b1) begin
          if (pready !== qready)
            fail_now("P1", "transparent push_ready_o did not follow pop_ready_i");
          if (qdata !== pdata)
            fail_now("P1", "transparent output data did not equal input data");
        end
      end
    end
  end

  // ---------------------------------------------------------------------------
  // Stimulus helpers
  // ---------------------------------------------------------------------------
  task automatic open_realign();
    begin
      @(negedge clk);
      qready = 1'b1;
      mon_mode = 1;
    end
  endtask

  task automatic finish_realign(input integer test_id);
    integer t;
    integer ok;
    begin
      ok = 0;
      for (t = 0; t < 2000; t = t + 1) begin
        @(posedge clk);
        if ((bfm_q.size() == 0) && (pvalid === 1'b0) && (exp_q.size() == 0)) begin
          ok = 1;
          break;
        end
      end

      if (ok == 0) begin
        $display("  timeout test=%0d expected_left=%0d source_pending=%0d queued=%0d",
                 test_id, exp_q.size(), pvalid, bfm_q.size());
        fail_now("R2/X3", "timed out waiting for input and expected output beats");
      end

      // Quiet interval in which an extra output is still a violation.
      repeat (24) @(posedge clk);
      @(negedge clk);
      mon_mode = 0;
      bfm_clear();
    end
  endtask

  task automatic wait_inputs(input integer max_cycles, input integer test_id);
    integer t;
    integer ok;
    begin
      ok = 0;
      for (t = 0; t < max_cycles; t = t + 1) begin
        @(posedge clk);
        if ((bfm_q.size() == 0) && (pvalid === 1'b0)) begin
          ok = 1;
          break;
        end
      end
      if (ok == 0) begin
        $display("  input-idle timeout test=%0d", test_id);
        fail_now("X3", "offered input beat was not taken");
      end
    end
  endtask

  task automatic run_transparent();
    begin
      @(negedge clk);
      mon_mode = 2;
      qready = 1'b0;

      // first/last and strb_i must not disturb transparent operation.
      // Partial push strobes also ensure L3 is not decided by the testbench.
      bfm_send(32'h03020100, 1'b1, 1'b0, 1'b0, 4'hF, 4'b0001);
      bfm_send(32'h13121110, 1'b0, 1'b1, 1'b0, 4'h1, 4'b0100);
      bfm_send(32'h23222120, 1'b0, 1'b0, 1'b0, 4'h2, 4'b1011);
      bfm_send(32'h33323130, 1'b0, 1'b0, 1'b0, 4'h4, 4'b0000);

      repeat (6) @(posedge clk);
      @(negedge clk);
      qready = 1'b1;

      bfm_idle(100);
      @(negedge clk);
      mon_mode = 0;
      bfm_clear();
    end
  endtask

  task automatic run_line(
    input logic [3:0] first_strb,
    input logic [31:0] b0,
    input logic [31:0] b1,
    input logic [31:0] b2,
    input logic [31:0] b3,
    input integer test_id
  );
    integer r;
    begin
      open_realign();
      r = pop4(first_strb);

      add_exp(rot_join(b0, b1, r), 1'b1, test_id * 10 + 1);
      add_exp(rot_join(b1, b2, r), 1'b1, test_id * 10 + 2);
      add_exp(rot_join(b2, b3, r), 1'b1, test_id * 10 + 3);

      // The first beat fixes R and produces no output.
      bfm_send(b0, 1'b1, 1'b0, 1'b1, first_strb, 4'b1111);

      // Later strb_i values deliberately differ from the first: R4 is sticky.
      // strb_i and push_strb_i deliberately disagree about gating.
      bfm_send(b1, 1'b0, 1'b0, 1'b1, 4'b0001, 4'b0000);
      bfm_send(b2, 1'b0, 1'b0, 1'b1, 4'b0010, 4'b1111);

      // R6: last_i forces an output even with strb_i completely clear.
      bfm_send(b3, 1'b0, 1'b1, 1'b1, 4'b0000, 4'b0000);

      finish_realign(test_id);
    end
  endtask

  task automatic run_back_to_back_lines();
    integer r1;
    integer r2;
    logic [31:0] a, b, c, d, e, f;
    begin
      a = 32'h00010203;
      b = 32'h10111213;
      c = 32'h20212223;
      d = 32'h30313233;
      e = 32'h40414243;
      f = 32'h50515253;
      r1 = 1;
      r2 = 3;

      open_realign();

      add_exp(rot_join(a, b, r1), 1'b1, 41);
      add_exp(rot_join(b, c, r1), 1'b1, 42);
      add_exp(rot_join(d, e, r2), 1'b1, 43);
      add_exp(rot_join(e, f, r2), 1'b1, 44);

      bfm_send(a, 1'b1, 1'b0, 1'b1, 4'b0001, 4'b1111);
      bfm_send(b, 1'b0, 1'b0, 1'b1, 4'b0001, 4'b0000);
      bfm_send(c, 1'b0, 1'b1, 1'b1, 4'b0000, 4'b0101);

      // A new first beat immediately starts a new line, with a new rotation.
      bfm_send(d, 1'b1, 1'b0, 1'b1, 4'b0111, 4'b0000);
      bfm_send(e, 1'b0, 1'b0, 1'b1, 4'b0010, 4'b1111);
      bfm_send(f, 1'b0, 1'b1, 1'b1, 4'b0000, 4'b1010);

      finish_realign(40);
    end
  endtask

  task automatic run_suppressed_beat();
    logic [31:0] a, b, c, d;
    integer r;
    begin
      a = 32'h03020100;
      b = 32'h13121110;
      c = 32'h23222120;
      d = 32'h33323130;
      r = 1;

      open_realign();

      // B is silently consumed.  L4 permits the next join to use either A or B.
      add_exp_alt(rot_join(a, c, r), rot_join(b, c, r), 1'b1, 51);
      add_exp(rot_join(c, d, r), 1'b1, 52);

      bfm_send(a, 1'b1, 1'b0, 1'b1, 4'b0001, 4'b1111);

      // strb_i says suppress; push_strb_i says the opposite and must not matter.
      bfm_send(b, 1'b0, 1'b0, 1'b1, 4'b0000, 4'b1111);

      // This beat must produce an output even though push_strb_i is zero.
      bfm_send(c, 1'b0, 1'b0, 1'b1, 4'b0010, 4'b0000);

      // R6 again, now after a silently consumed beat.
      bfm_send(d, 1'b0, 1'b1, 1'b1, 4'b0000, 4'b1111);

      finish_realign(50);
    end
  endtask

  task automatic run_l1_latitude();
    logic [31:0] a, b;
    integer r;
    begin
      a = 32'h11223344;
      b = 32'h55667788;
      r = 2;

      open_realign();
      qready = 1'b0;

      add_exp(rot_join(a, b, r), 1'b1, 61);

      // L1: both accepting this first beat immediately and holding it until
      // the sink becomes ready are conforming.
      bfm_send(a, 1'b1, 1'b0, 1'b1, 4'b0011, 4'b1111);
      repeat (10) @(posedge clk);

      bfm_send(b, 1'b0, 1'b1, 1'b1, 4'b0000, 4'b0000);
      repeat (10) @(posedge clk);

      @(negedge clk);
      qready = 1'b1;
      finish_realign(60);
    end
  endtask

  task automatic run_stalled_line();
    logic [31:0] a, b, c, d;
    integer r;
    begin
      a = 32'hDEADBEEF;
      b = 32'hCAFEBABE;
      c = 32'h01234567;
      d = 32'h89ABCDEF;
      r = 4;

      open_realign();
      qready = 1'b0;

      add_exp(rot_join(a, b, r), 1'b1, 71);
      add_exp(rot_join(b, c, r), 1'b1, 72);
      add_exp(rot_join(c, d, r), 1'b1, 73);

      bfm_send(a, 1'b1, 1'b0, 1'b1, 4'b1111, 4'b0000);
      bfm_send(b, 1'b0, 1'b0, 1'b1, 4'b0001, 4'b0000);
      bfm_send(c, 1'b0, 1'b0, 1'b1, 4'b0010, 4'b1111);
      bfm_send(d, 1'b0, 1'b1, 1'b1, 4'b0000, 4'b0000);

      repeat (5) @(posedge clk);
      @(negedge clk);
      qready = 1'b1;
      repeat (2) @(posedge clk);
      @(negedge clk);
      qready = 1'b0;
      repeat (3) @(posedge clk);
      @(negedge clk);
      qready = 1'b1;

      finish_realign(70);
    end
  endtask

  task automatic run_first_last();
    begin
      open_realign();

      // R1 dominates: even a beat with both first_i and last_i produces nothing.
      bfm_send(32'hCAFEBABE, 1'b1, 1'b1, 1'b1, 4'b1111, 4'b1111);

      finish_realign(80);
    end
  endtask

  task automatic run_reset_check();
    integer t;
    integer accepted;
    begin
      @(negedge clk);
      mon_mode = 0;
      qready = 1'b1;
      async_check_pending = 1'b0;
      bfm_clear();

      // Establish retained state while the sink is ready.
      bfm_send(32'h01234567, 1'b1, 1'b0, 1'b1, 4'b0001, 4'b1111);
      wait_inputs(40, 90);

      // Offer a beat that may leave a completed output waiting behind a
      // stalled sink.  Acceptance under this backpressure is not required.
      @(negedge clk);
      qready = 1'b0;
      bfm_send(32'h89ABCDEF, 1'b0, 1'b1, 1'b1, 4'b0001, 4'b0000);

      accepted = 0;
      for (t = 0; t < 20; t = t + 1) begin
        @(posedge clk);
        if ((bfm_q.size() == 0) && (pvalid === 1'b0)) begin
          accepted = 1;
          break;
        end
      end

      @(negedge clk);
      if ((accepted == 1) && (qvalid === 1'b1))
        async_check_pending = 1'b1;
      rst_n = 1'b0;

      repeat (3) @(posedge clk);
      @(negedge clk);

      if (qvalid !== 1'b0)
        fail_now("X1", "pop_valid_o was not quiet while reset was asserted");

      async_check_pending = 1'b0;
      bfm_q.delete();
      rst_n = 1'b1;
      qready = 1'b1;

      repeat (2) @(posedge clk);
      bfm_clear();
    end
  endtask

  task automatic run_clear_check();
    integer t;
    integer accepted;
    begin
      @(negedge clk);
      mon_mode = 0;
      qready = 1'b1;
      bfm_clear();

      bfm_send(32'h13579BDF, 1'b1, 1'b0, 1'b1, 4'b0011, 4'b1111);
      wait_inputs(40, 100);

      @(negedge clk);
      qready = 1'b0;
      bfm_send(32'h2468ACE0, 1'b0, 1'b1, 1'b1, 4'b0001, 4'b0000);

      accepted = 0;
      for (t = 0; t < 20; t = t + 1) begin
        @(posedge clk);
        if ((bfm_q.size() == 0) && (pvalid === 1'b0)) begin
          accepted = 1;
          break;
        end
      end

      @(negedge clk);
      if ((accepted == 1) && (qvalid === 1'b1)) begin
        // A pending output is not part of the starting condition restored by
        // clear_i.  This branch is taken only if the implementation actually
        // accepted the beat and presented that output.
        clr = 1'b1;
        @(posedge clk);
        @(negedge clk);
        clr = 1'b0;

        if (qvalid !== 1'b0)
          fail_now("X2", "clear_i did not return the unit to its starting condition");

        qready = 1'b1;
        bfm_clear();
      end else begin
        // Do not require acceptance while the sink is stalled.
        qready = 1'b1;
        bfm_idle(80);
        @(negedge clk);
        bfm_clear();
      end
    end
  endtask

  // ---------------------------------------------------------------------------
  // Test sequence
  // ---------------------------------------------------------------------------
  initial begin : stimulus
    mon_mode = 0;
    async_check_pending = 1'b0;
    exp_q.delete();

    bfm_reset(5);

    // P1 and L3.
    run_transparent();

    // R0, R1, R2, R3, R4, and non-contiguous popcount strobes.
    run_line(4'b0000, 32'h03020100, 32'h13121110, 32'h23222120, 32'h33323130, 1);
    run_line(4'b0001, 32'h47464544, 32'h53525150, 32'h5F5E5D5C, 32'h6B6A6968, 2);
    run_line(4'b0011, 32'h8F8E8D8C, 32'h93929190, 32'hA3A2A1A0, 32'hB3B2B1B0, 3);
    run_line(4'b0111, 32'h0BADF00D, 32'h11223344, 32'h55667788, 32'h99AABBCC, 4);
    run_line(4'b1111, 32'hDEADBEEF, 32'hCAFEBABE, 32'h01234567, 32'h89ABCDEF, 5);
    run_line(4'b1010, 32'h0F1E2D3C, 32'h4B5A6978, 32'h8796A5B4, 32'hC3D2E1F0, 6);
    run_line(4'b1000, 32'hFFEEDDCC, 32'hBBAA9988, 32'h77665544, 32'h33221100, 7);

    // Line boundaries, R2 suppression and L4, L1, backpressure, and R1/R6.
    run_back_to_back_lines();
    run_suppressed_beat();
    run_l1_latitude();
    run_stalled_line();
    run_first_last();

    // Reset, clear, and liveness.
    run_reset_check();
    run_clear_check();

    if (!done)
      $display("RESULT: PASS");
    $finish;
  end

  // Watchdog: a hang is not a verdict.
  initial begin
    #2_000_000;
    $display("Watchdog: no verdict reached (termination/X3)");
    $display("RESULT: FAIL");
    $finish;
  end

endmodule
