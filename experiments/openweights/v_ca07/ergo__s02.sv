`timescale 1ns/1ps
/* verilator lint_off WIDTH */

module clk_ratio_div_tb;

  localparam integer CLK_NS    = 10;
  localparam integer HS_BUDGET = 512;
  localparam integer MAX_LOG   = 65536;
  localparam integer MAX_CS    = 65536;

  logic       clk_i;
  logic       rst_ni;
  logic       en_i;
  logic       test_mode_en_i;
  logic [3:0] div_i;
  logic       div_valid_i;
  logic       div_ready_o;
  logic       clk_o;
  logic [3:0] cycl_count_o;

  integer     errors;
  logic [3:0] current_div;
  integer     d;

  clk_ratio_div dut (
    .clk_i          (clk_i),
    .rst_ni         (rst_ni),
    .en_i           (en_i),
    .test_mode_en_i (test_mode_en_i),
    .div_i          (div_i),
    .div_valid_i    (div_valid_i),
    .div_ready_o    (div_ready_o),
    .clk_o          (clk_o),
    .cycl_count_o   (cycl_count_o)
  );

  // The only delays: input-clock generation and the unconditional watchdog.
  initial begin
    clk_i = 1'b0;
    forever #5 clk_i = ~clk_i;
  end

  initial begin
    #4_000_000;
    $display("FAIL WATCHDOG: testbench did not terminate normally");
    $display("RESULT: FAIL");
    $finish;
  end

  // Edge logs.  All period and duty decisions use these timestamps, never
  // whole-cycle counts between clk_o edges.
  time    rise_log [0:MAX_LOG-1];
  time    fall_log [0:MAX_LOG-1];
  integer rise_count;
  integer fall_count;

  time    ready_rise_time;
  integer ready_rise_count;

  // cycl_count_o is sampled away from the rising edge, at falling edges.
  time         cs_time [0:MAX_CS-1];
  logic [3:0]  cs_val  [0:MAX_CS-1];
  integer      cs_count;

  initial begin
    rise_count       = 0;
    fall_count       = 0;
    ready_rise_count = 0;
    ready_rise_time  = 0;
    cs_count         = 0;
  end

  always @(posedge clk_o) begin
    if (rise_count < MAX_LOG) begin
      rise_log[rise_count] = $time;
      rise_count = rise_count + 1;
    end else begin
      $display("FAIL P1: clk_o edge-log overflow or zero-time oscillation");
      $display("RESULT: FAIL");
      $finish;
    end
  end

  always @(negedge clk_o) begin
    if (fall_count < MAX_LOG) begin
      fall_log[fall_count] = $time;
      fall_count = fall_count + 1;
    end
  end

  always @(posedge div_ready_o) begin
    ready_rise_time  = $time;
    ready_rise_count = ready_rise_count + 1;
  end

  always @(negedge clk_i) begin
    if (cs_count < MAX_CS) begin
      cs_time[cs_count] = $time;
      cs_val[cs_count]  = cycl_count_o;
      cs_count = cs_count + 1;
    end
  end

  task automatic fail(input string req, input string msg);
    begin
      errors = errors + 1;
      $display("FAIL %s @ %0t: %s", req, $time, msg);
    end
  endtask

  task automatic wait_rise_target(
    input  integer target,
    input  integer max_cycles,
    output bit     ok
  );
    integer n;
    begin
      n = 0;
      while ((rise_count < target) && (n < max_cycles)) begin
        @(posedge clk_i);
        n = n + 1;
      end
      ok = (rise_count >= target);
    end
  endtask

  task automatic find_fall_after(input time t, output integer idx);
    integer j;
    integer fc;
    begin
      idx = -1;
      fc  = fall_count;
      j   = 0;
      while ((j < fc) && (j < MAX_LOG)) begin
        if ((idx < 0) && (fall_log[j] > t))
          idx = j;
        j = j + 1;
      end
    end
  endtask

  // Check consecutive rising-edge periods and, for divisors >= 2, both
  // phases in time.  req_period/req_duty identify the clause to report.
  task automatic check_edges(
    input integer     first_idx,
    input integer     periods,
    input logic [3:0] div_value,
    input string      req_period,
    input string      req_duty
  );
    integer d_int;
    integer k;
    integer fi;
    integer rc;
    integer fc;
    time    r0;
    time    r1;
    time    f0;
    time    expected_period_t;
    time    expected_high_t;
    begin
      rc = rise_count;
      fc = fall_count;
      d_int = {28'd0, div_value};

      if (d_int <= 1)
        expected_period_t = 64'd10;
      else
        expected_period_t = 64'd10 * d_int;
      expected_high_t = 64'd5 * d_int;

      if ((periods < 1) || (first_idx < 0) ||
          ((first_idx + periods) >= rc) ||
          ((first_idx + periods) >= MAX_LOG)) begin
        fail(req_period, "not enough clk_o rising edges to measure");
      end else begin
        for (k = 0; k < periods; k = k + 1) begin
          r0 = rise_log[first_idx + k];
          r1 = rise_log[first_idx + k + 1];

          if ((r1 - r0) != expected_period_t) begin
            fail(req_period,
                 $sformatf("div=%0d period=%0t ns, expected %0t ns",
                           d_int, r1 - r0, expected_period_t));
          end

          // X2: pass-through duty is the input clock's own duty.
          if (d_int >= 2) begin
            find_fall_after(r0, fi);
            if ((fi < 0) || (fi >= MAX_LOG) || (fall_log[fi] >= r1)) begin
              fail(req_duty,
                   $sformatf("div=%0d missing or misplaced falling edge",
                             d_int));
            end else begin
              f0 = fall_log[fi];

              if ((f0 - r0) != expected_high_t) begin
                fail(req_duty,
                     $sformatf("div=%0d high phase=%0t ns, expected %0t ns",
                               d_int, f0 - r0, expected_high_t));
              end

              if ((r1 - f0) != expected_high_t) begin
                fail(req_duty,
                     $sformatf("div=%0d low phase=%0t ns, expected %0t ns",
                               d_int, r1 - f0, expected_high_t));
              end

              if (((fi + 1) < fc) && ((fi + 1) < MAX_LOG) &&
                  (fall_log[fi + 1] < r1)) begin
                fail(req_duty,
                     $sformatf("div=%0d extra falling edge within a period",
                               d_int));
              end
            end
          end
        end
      end
    end
  endtask

  // Check counter range and increment over a window known to be running.
  // Windows never include the gated interval, so L5 remains unconstrained.
  task automatic check_counter_window(
    input time        t0,
    input time        t1,
    input logic [3:0] div_value,
    input string      req
  );
    integer j;
    integer cc;
    integer d_int;
    integer cur_val;
    integer prev_val;
    integer exp_val;
    bit     have_prev;
    bit     range_reported;
    bit     step_reported;
    begin
      cc = cs_count;
      d_int = {28'd0, div_value};
      have_prev = 1'b0;
      range_reported = 1'b0;
      step_reported = 1'b0;
      prev_val = 0;
      exp_val = 0;
      cur_val = 0;

      j = 0;
      while ((j < cc) && (j < MAX_CS)) begin
        if ((cs_time[j] >= t0) && (cs_time[j] <= t1)) begin
          cur_val = {28'd0, cs_val[j]};

          if (d_int <= 1) begin
            if ((cs_val[j] !== 4'd0) && !range_reported) begin
              fail("C2",
                   $sformatf("pass-through cycl_count_o=%0d, expected 0",
                             cur_val));
              range_reported = 1'b1;
            end
          end else if (cur_val >= d_int) begin
            if (!range_reported) begin
              fail(req,
                   $sformatf("cycl_count_o=%0d outside range 0..%0d",
                             cur_val, d_int - 1));
              range_reported = 1'b1;
            end
            have_prev = 1'b0;
          end else begin
            if (have_prev) begin
              exp_val = prev_val + 1;
              if (exp_val >= d_int)
                exp_val = 0;
              if ((cur_val != exp_val) && !step_reported) begin
                fail(req,
                     $sformatf("cycl_count_o stepped %0d -> %0d at div %0d",
                               prev_val, cur_val, d_int));
                step_reported = 1'b1;
              end
            end
            prev_val = cur_val;
            have_prev = 1'b1;
          end
        end
        j = j + 1;
      end
    end
  endtask

  // Find the first edge of a sustained clock having the requested period.
  // Requiring five periods makes the search independent of L1 phase and
  // prevents an old-clock tail from being mistaken for the new clock.
  task automatic find_stable_start(
    input  time        origin,
    input  logic [3:0] div_value,
    output integer     start_idx
  );
    integer rc;
    integer d_int;
    integer lo;
    integer cand;
    integer k;
    time    expected_period_t;
    bit     ok;
    begin
      rc = rise_count;
      d_int = {28'd0, div_value};
      if (d_int <= 1)
        expected_period_t = 64'd10;
      else
        expected_period_t = 64'd10 * d_int;

      start_idx = -1;
      lo = 0;
      while ((lo < rc) && (lo < MAX_LOG) && (rise_log[lo] <= origin))
        lo = lo + 1;

      cand = lo;
      while ((cand < rc) && (cand < MAX_LOG) && (start_idx < 0)) begin
        if (((cand + 5) < rc) && ((cand + 5) < MAX_LOG)) begin
          ok = 1'b1;
          for (k = 0; k < 5; k = k + 1) begin
            if ((rise_log[cand + k + 1] - rise_log[cand + k]) !=
                expected_period_t)
              ok = 1'b0;
          end
          if (ok)
            start_idx = cand;
        end
        cand = cand + 1;
      end
    end
  endtask

  // Verify a newly configured clock.  apply_g1 checks only the upper bound;
  // no particular gating duration is required.
  task automatic verify_new_clock(
    input logic [3:0] div_value,
    input time        ready_time,
    input time        accept_time,
    input bit         apply_g1,
    input string      counter_req
  );
    integer d_int;
    integer p;
    integer g1_limit_cycles;
    integer wait_cycles;
    integer s;
    integer j;
    integer edges_after;
    time    g1_limit_t;
    time    t0;
    time    max_gap_t;
    begin
      d_int = {28'd0, div_value};
      if (d_int <= 1)
        p = 1;
      else
        p = d_int;

      g1_limit_cycles = 3 * p;
      wait_cycles = g1_limit_cycles + 6 * p + 80;

      repeat (wait_cycles) @(posedge clk_i);

      find_stable_start(accept_time, div_value, s);

      if (s < 0) begin
        edges_after = 0;
        j = 0;
        while ((j < rise_count) && (j < MAX_LOG)) begin
          if (rise_log[j] > accept_time)
            edges_after = edges_after + 1;
          j = j + 1;
        end

        if (edges_after > 0) begin
          if (d_int <= 1)
            fail("P3", "pass-through clock did not sustain a one-cycle period");
          else
            fail("P1", "output never sustained the configured period");
        end else begin
          fail("G1", "no rising edge of the new clock after the change");
        end
      end else begin
        if (apply_g1) begin
          // The extra half input cycle accommodates a ready transition or a
          // new-clock edge on the falling input edge.  A full extra clk_i
          // cycle still fails, including the 3 -> 4 cycle defect at div 0/1.
          g1_limit_t = 64'd3 * p * CLK_NS + CLK_NS / 2;
          if ((rise_log[s] - ready_time) > g1_limit_t) begin
            fail("G1",
                 $sformatf("div=%0d resume gap=%0t ns, limit=%0t ns",
                           d_int, rise_log[s] - ready_time, g1_limit_t));
          end
        end

        if (d_int <= 1)
          check_edges(s, 5, div_value, "P3", "P3");
        else
          check_edges(s, 5, div_value, "P1", "P2");

        // Ensure the clock did not stop just after the measured window.
        if (d_int <= 1)
          max_gap_t = 64'd20;
        else
          max_gap_t = 64'd20 * d_int;

        if ((rise_count > 0) && (rise_count <= MAX_LOG) &&
            (($time - rise_log[rise_count - 1]) > max_gap_t)) begin
          if (d_int <= 1)
            fail("P3", "pass-through clock stopped after resuming");
          else
            fail("P1", "configured clock stopped after resuming");
        end

        // C3 is checked from the resumed, running clock onward.  Counter
        // behavior during gating itself is deliberately ignored (L5).
        t0 = rise_log[s];
        if (d_int <= 1)
          check_counter_window(t0, $time, div_value, "C2");
        else
          check_counter_window(t0, $time, div_value, counter_req);

        // A separate stable-running window grounds the general C1 check.
        t0 = $time;
        repeat (2 * p + 4) @(posedge clk_i);
        if (d_int <= 1)
          check_counter_window(t0, $time, div_value, "C2");
        else
          check_counter_window(t0, $time, div_value, "C1");
      end
    end
  endtask

  // Offer one value and hold div_i stable until ready, as required by H2.
  task automatic offer_div(
    input  logic [3:0] value,
    output bit         accepted,
    output integer     waited,
    output time        ready_time,
    output time        accept_time
  );
    integer rr_start;
    begin
      @(negedge clk_i);
      rr_start = ready_rise_count;
      div_i = value;
      div_valid_i = 1'b1;

      accepted = 1'b0;
      waited = 0;
      ready_time = 0;
      accept_time = 0;

      while ((waited < HS_BUDGET) && !accepted) begin
        @(posedge clk_i);
        if (div_ready_o === 1'b1) begin
          accepted = 1'b1;
          accept_time = $time;
          if (ready_rise_count != rr_start)
            ready_time = ready_rise_time;
          else
            ready_time = $time;
        end else begin
          waited = waited + 1;
        end
      end

      @(negedge clk_i);
      div_valid_i = 1'b0;
    end
  endtask

  task automatic same_value_check(input logic [3:0] div_value);
    integer d_int;
    integer p;
    integer rstart;
    integer snapshot_count;
    integer max_cycles;
    integer min_new;
    integer new_rises;
    integer n;
    bit     accepted;
    integer waited;
    time    ready_time;
    time    accept_time;
    time    max_gap_t;
    begin
      d_int = {28'd0, div_value};
      if (d_int <= 1)
        p = 1;
      else
        p = d_int;

      // Include edges from before the request so any gating gap or malformed
      // pulse spanning the request remains visible.
      @(negedge clk_i);
      rstart = rise_count - 2;
      if (rstart < 0)
        rstart = 0;
      snapshot_count = rise_count;

      offer_div(div_value, accepted, waited, ready_time, accept_time);

      if (!accepted) begin
        fail("H3", "same-value request was not accepted");
      end else if (waited != 0) begin
        fail("H3",
             $sformatf("same-value grant took %0d cycles, expected same cycle",
                       waited));
      end

      max_cycles = 6 * p + 4;
      for (n = 0; n < max_cycles; n = n + 1)
        @(posedge clk_i);

      new_rises = rise_count - snapshot_count;
      min_new = max_cycles / p - 2;
      if (min_new < 1)
        min_new = 1;

      if (new_rises < min_new) begin
        fail("H3", "same-value request gated or stopped the output clock");
      end else if ((rise_count - rstart) >= 2) begin
        check_edges(rstart, rise_count - rstart - 1,
                    div_value, "H3", "H3");
      end else begin
        fail("H3", "too few output edges around same-value request");
      end

      if (d_int <= 1)
        max_gap_t = 64'd20;
      else
        max_gap_t = 64'd20 * d_int;

      if ((rise_count > 0) && (rise_count <= MAX_LOG) &&
          (($time - rise_log[rise_count - 1]) > max_gap_t))
        fail("H3", "output did not keep running after same-value request");
    end
  endtask

  task automatic change_to(input logic [3:0] div_value);
    bit     accepted;
    integer waited;
    time    ready_time;
    time    accept_time;
    begin
      if (div_value == current_div) begin
        same_value_check(div_value);
      end else begin
        offer_div(div_value, accepted, waited, ready_time, accept_time);
        if (!accepted) begin
          fail("H1",
               $sformatf("change to divisor %0d was never accepted",
                         {28'd0, div_value}));
        end else begin
          if (div_value <= 4'd1)
            verify_new_clock(div_value, ready_time, accept_time,
                             1'b1, "C2");
          else
            verify_new_clock(div_value, ready_time, accept_time,
                             1'b1, "C3");
          current_div = div_value;
        end
      end
    end
  endtask

  task automatic check_h1_idle(input integer cycles);
    integer n;
    bit     reported;
    begin
      reported = 1'b0;
      for (n = 0; n < cycles; n = n + 1) begin
        @(posedge clk_i);
        if ((div_ready_o !== 1'b0) && !reported) begin
          fail("H1", "div_ready_o high while div_valid_i is low");
          reported = 1'b1;
        end
      end
    end
  endtask

  task automatic check_pass_through_now(input string req);
    integer rc;
    bit     ok;
    time    t0;
    begin
      rc = rise_count;
      wait_rise_target(rc + 6, 30, ok);
      if (!ok) begin
        fail(req, "no free-running pass-through clock");
      end else begin
        check_edges(rc, 5, 4'd0, req, req);
      end

      t0 = $time;
      repeat (10) @(posedge clk_i);
      check_counter_window(t0, $time, 4'd0, "C2");
    end
  endtask

  // H4: present a second value immediately after the first grant, without
  // re-offering it, and allow any deferral duration (L4).
  task automatic check_h4;
    bit     accepted;
    integer waited;
    integer rr_start;
    time    ready_time;
    time    accept_time;
    begin
      // First change: 2 -> 15.
      @(negedge clk_i);
      div_i = 4'd15;
      div_valid_i = 1'b1;
      accepted = 1'b0;
      waited = 0;

      while ((waited < HS_BUDGET) && !accepted) begin
        @(posedge clk_i);
        if (div_ready_o === 1'b1)
          accepted = 1'b1;
        else
          waited = waited + 1;
      end

      if (!accepted) begin
        fail("H4", "first change of the deferral test was not accepted");
        @(negedge clk_i);
        div_valid_i = 1'b0;
      end else begin
        current_div = 4'd15;

        // The first request has been transferred, so div_i may change now.
        // Keep valid asserted: the second request is not re-offered.
        @(negedge clk_i);
        rr_start = ready_rise_count;
        div_i = 4'd7;
        div_valid_i = 1'b1;

        accepted = 1'b0;
        waited = 0;
        ready_time = 0;
        accept_time = 0;

        while ((waited < HS_BUDGET) && !accepted) begin
          @(posedge clk_i);
          if (div_ready_o === 1'b1) begin
            accepted = 1'b1;
            accept_time = $time;
            if (ready_rise_count != rr_start)
              ready_time = ready_rise_time;
            else
              ready_time = $time;
          end else begin
            waited = waited + 1;
          end
        end

        @(negedge clk_i);
        div_valid_i = 1'b0;

        if (!accepted) begin
          fail("H4", "deferred second request was refused or never accepted");
        end else begin
          current_div = 4'd7;
          // Do not impose G1 on the combined two-transition H4 scenario;
          // ordinary changes already check G1.  Only the eventual accepted
          // value and its resulting clock are checked here.
          verify_new_clock(4'd7, ready_time, accept_time, 1'b0, "C3");
        end
      end
    end
  endtask

  task automatic check_enable(input logic [3:0] div_value);
    integer d_int;
    integer p;
    integer rc;
    integer n;
    integer fi;
    bit     ok;
    bit     edge_reported;
    bit     high_reported;
    time    tr;
    time    expected_high_t;
    time    t0;
    begin
      d_int = {28'd0, div_value};
      p = d_int;
      expected_high_t = 64'd5 * d_int;

      // Wait for a fresh rising edge, then disable while its high phase is
      // still in progress.  At div 5 this always leaves margin before the
      // natural falling edge, including the half-cycle phase case.
      @(negedge clk_i);
      rc = rise_count;
      n = 0;
      while ((rise_count == rc) && (n < (p + 5))) begin
        @(posedge clk_i);
        n = n + 1;
      end

      if (rise_count == rc) begin
        fail("P1", "clock was not running before the enable test");
      end else begin
        tr = rise_log[rc];

        @(negedge clk_i);
        en_i = 1'b0;

        fi = -1;
        n = 0;
        while ((fi < 0) && (n < (p + 5))) begin
          find_fall_after(tr, fi);
          if (fi < 0) begin
            @(posedge clk_i);
            n = n + 1;
          end
        end

        if (fi < 0) begin
          fail("E3", "output never fell after en_i was lowered");
        end else if ((fall_log[fi] - tr) != expected_high_t) begin
          fail("E3",
               $sformatf("final high pulse=%0t ns, expected full half-period %0t ns",
                         fall_log[fi] - tr, expected_high_t));
        end

        // E1 counts rising edges; E3 additionally checks that the output is
        // not stuck high, which an edge count alone cannot see.
        rc = rise_count;
        edge_reported = 1'b0;
        high_reported = 1'b0;
        for (n = 0; n < 100; n = n + 1) begin
          @(posedge clk_i);
          if ((rise_count != rc) && !edge_reported) begin
            fail("E1", "rising edge occurred while en_i was low");
            edge_reported = 1'b1;
          end
          if ((clk_o !== 1'b0) && !high_reported) begin
            fail("E3", "output was not low after the final high pulse");
            high_reported = 1'b1;
          end
        end

        // E2: resume at the configured divisor.  No resume latency is fixed.
        @(negedge clk_i);
        en_i = 1'b1;
        rc = rise_count;
        wait_rise_target(rc + 6, 500, ok);
        if (!ok) begin
          fail("E2", "output did not resume after en_i returned high");
        end else begin
          check_edges(rc, 5, div_value, "E2", "E2");
        end

        t0 = $time;
        repeat (2 * p + 4) @(posedge clk_i);
        check_counter_window(t0, $time, div_value, "C1");
      end
    end
  endtask

  task automatic check_reset;
    integer rc;
    integer n;
    bit     reported;
    begin
      // Configured to divisor 4 before entry.
      @(negedge clk_i);
      rst_ni = 1'b0;
      rc = rise_count;
      reported = 1'b0;

      for (n = 0; n < 6; n = n + 1) begin
        @(posedge clk_i);
        if ((rise_count != rc) && !reported) begin
          fail("R1", "rising edge occurred while rst_ni was low");
          reported = 1'b1;
        end
      end

      @(negedge clk_i);
      rst_ni = 1'b1;
      current_div = 4'd0;

      // R2: default divisor 0, i.e. pass-through, not the previous value.
      check_pass_through_now("R2");
      check_h1_idle(5);
    end
  endtask

  initial begin : main_test
    rst_ni = 1'b0;
    en_i = 1'b1;
    test_mode_en_i = 1'b0;
    div_i = 4'd0;
    div_valid_i = 1'b0;
    current_div = 4'd0;
    errors = 0;

    repeat (4) @(posedge clk_i);
    @(negedge clk_i);
    rst_ni = 1'b1;

    // H1: ready is not free-running.
    check_h1_idle(20);

    // Default state and H3 at divisor 0.
    check_pass_through_now("P3");
    same_value_check(4'd0);

    // Both members of the degenerate pass-through pair.
    change_to(4'd1);
    same_value_check(4'd1);

    // Every non-degenerate divisor, including all seven odd divisors.
    for (d = 2; d <= 15; d = d + 1)
      change_to(d[3:0]);

    // Transitions to the two pass-through encodings exercise G1's exact
    // three-cycle limit.
    change_to(4'd0);   // 15 -> 0
    change_to(4'd8);
    change_to(4'd1);   // 8 -> 1

    // H3 at a non-degenerate divisor and the measured 4 -> 8 C3 case.
    change_to(4'd4);
    same_value_check(4'd4);
    change_to(4'd8);

    // H4 deferral, then E-clause testing at an odd divisor.
    change_to(4'd2);
    check_h4();

    change_to(4'd5);
    check_enable(4'd5);

    // Reset from a non-default configuration.
    change_to(4'd4);
    check_reset();

    if (errors == 0)
      $display("RESULT: PASS");
    else
      $display("RESULT: FAIL");
    $finish;
  end

endmodule
