`timescale 1ns/1ps

module tag_tracker_tb;

  localparam int TAG_W    = 3;
  localparam int SLOTS    = 8;
  localparam int N_MATCH  = 1;

  // A request is held stable until its grant.  This is only a simulation
  // forward-progress limit, not a check on the unconstrained grant latency.
  localparam int MAX_WAIT_CYCLES = 4096;

  typedef logic [31:0] payload_t;
  typedef logic [TAG_W-1:0] tag_t;

  logic clk;
  logic rst_n;

  tag_t     push_tag;
  payload_t push_data;
  logic     push_req;
  logic     push_gnt;

  payload_t [N_MATCH-1:0] match_data;
  payload_t [N_MATCH-1:0] match_mask;
  logic     [N_MATCH-1:0] match_req;
  logic     [N_MATCH-1:0] match_hit;
  logic     [N_MATCH-1:0] match_gnt;

  tag_t     pop_tag;
  logic     pop_en;
  logic     pop_req;
  payload_t pop_data;
  logic     pop_data_valid;
  logic     pop_gnt;

  logic full_sig;
  logic empty_sig;

  tag_tracker #(
    .TAG_W       (TAG_W),
    .SLOTS       (SLOTS),
    .FULL_RATE   (1'b0),
    .CUT_POP_PATH(1'b0),
    .N_MATCH     (N_MATCH),
    .payload_t   (logic [31:0])
  ) dut (
    .clk_i           (clk),
    .rst_ni          (rst_n),

    .push_tag_i      (push_tag),
    .push_data_i     (push_data),
    .push_req_i      (push_req),
    .push_gnt_o      (push_gnt),

    .match_data_i    (match_data),
    .match_mask_i    (match_mask),
    .match_req_i     (match_req),
    .match_hit_o     (match_hit),
    .match_gnt_o     (match_gnt),

    .pop_tag_i       (pop_tag),
    .pop_en_i        (pop_en),
    .pop_req_i       (pop_req),
    .pop_data_o      (pop_data),
    .pop_data_valid_o(pop_data_valid),
    .pop_gnt_o       (pop_gnt),

    .full_o          (full_sig),
    .empty_o         (empty_sig)
  );

  // -------------------------------------------------------------------------
  // Provided timing plumbing
  // -------------------------------------------------------------------------
  initial begin
    clk = 1'b0;
    forever #5 clk = ~clk;
  end

  initial rst_n = 1'b0;

  task automatic bfm_reset(input int cycles = 4);
    begin
      @(negedge clk);
      rst_n = 1'b0;
      repeat (cycles) @(posedge clk);
      @(negedge clk);
      rst_n = 1'b1;
    end
  endtask

  task automatic bfm_drive_point();
    begin
      @(negedge clk);
    end
  endtask

  task automatic bfm_tick();
    begin
      @(posedge clk);
    end
  endtask

  // -------------------------------------------------------------------------
  // Reference model
  //
  // The queue is in insertion order.  Removing an arbitrary element preserves
  // the relative order of all remaining elements, so the first entry with a
  // requested tag is exactly the oldest entry for that tag.  No cross-tag
  // ordering is assumed or checked.
  // -------------------------------------------------------------------------
  typedef struct packed {
    tag_t     tag_value;
    payload_t data_value;
  } model_entry_t;

  model_entry_t model_q[$];

  int error_count;
  string active_requirement;
  integer i;

  function automatic int model_oldest_tag(input tag_t tag_arg);
    int idx;
    int found;
    begin
      found = -1;
      for (idx = 0; idx < model_q.size(); idx = idx + 1) begin
        if ((found == -1) && (model_q[idx].tag_value == tag_arg))
          found = idx;
      end
      model_oldest_tag = found;
    end
  endfunction

  function automatic logic model_has_match(
    input payload_t data_arg,
    input payload_t mask_arg
  );
    int idx;
    logic hit;
    begin
      hit = 1'b0;
      for (idx = 0; idx < model_q.size(); idx = idx + 1) begin
        if ((model_q[idx].data_value & mask_arg) == (data_arg & mask_arg))
          hit = 1'b1;
      end
      model_has_match = hit;
    end
  endfunction

  task automatic record_fail(input string req_name, input string detail);
    begin
      $display("FAIL %s: %s", req_name, detail);
      error_count = error_count + 1;
    end
  endtask

  task automatic fatal_fail(input string req_name, input string detail);
    begin
      $display("FAIL %s: %s", req_name, detail);
      $display("RESULT: FAIL");
      $finish;
    end
  endtask

  // R14: status is a function of the number of stored entries.
  task automatic check_status(input string where_arg);
    int entry_count;
    logic expected_empty;
    logic expected_full;
    begin
      entry_count = model_q.size();
      expected_empty = (entry_count == 0);
      expected_full  = (entry_count == SLOTS);

      if (empty_sig !== expected_empty) begin
        record_fail("R14",
          $sformatf("%s: empty_o=%b expected=%b entries=%0d",
                    where_arg, empty_sig, expected_empty, entry_count));
      end
      if (full_sig !== expected_full) begin
        record_fail("R14",
          $sformatf("%s: full_o=%b expected=%b entries=%0d",
                    where_arg, full_sig, expected_full, entry_count));
      end
    end
  endtask

  // R15: allow the released design one full clock to settle, then check the
  // externally visible reset state.
  task automatic check_reset_status();
    begin
      @(posedge clk);
      @(negedge clk);

      if (empty_sig !== 1'b1)
        record_fail("R15",
          $sformatf("after reset release empty_o=%b expected=1", empty_sig));
      if (full_sig !== 1'b0)
        record_fail("R15",
          $sformatf("after reset release full_o=%b expected=0", full_sig));

      check_status("after reset");
    end
  endtask

  // Push request: hold tag, data, and request stable until a completing
  // posedge where push_gnt is high.
  task automatic do_push(
    input tag_t tag_arg,
    input payload_t data_arg,
    input string timeout_req_arg
  );
    int wait_count;
    logic completed;
    model_entry_t entry_local;
    begin
      active_requirement = timeout_req_arg;
      entry_local.tag_value  = tag_arg;
      entry_local.data_value = data_arg;

      bfm_drive_point();
      push_tag  = tag_arg;
      push_data = data_arg;
      push_req  = 1'b1;

      wait_count = 0;
      completed  = 1'b0;

      while ((completed == 1'b0) && (wait_count < MAX_WAIT_CYCLES)) begin
        @(posedge clk);
        if (push_gnt === 1'b1) begin
          completed = 1'b1;
          if (model_q.size() < SLOTS) begin
            model_q.push_back(entry_local);
          end else begin
            record_fail("R5",
              $sformatf("push completed while full: tag=%0d data=%h",
                        tag_arg, data_arg));
          end
        end
        wait_count = wait_count + 1;
      end

      if (completed == 1'b0) begin
        fatal_fail(timeout_req_arg,
          $sformatf("push made no forward progress: tag=%0d data=%h entries=%0d",
                    tag_arg, data_arg, model_q.size()));
      end

      @(negedge clk);
      check_status("after push");
      push_req  = 1'b0;
      push_tag  = '0;
      push_data = '0;
    end
  endtask

  // Pop request: check R8 at the completing handshake.  R2, R9, and R10
  // violations are consequently observed here as incorrect valid/data.
  task automatic do_pop(
    input tag_t tag_arg,
    input logic remove_arg
  );
    int wait_count;
    int oldest_idx;
    logic completed;
    logic expected_valid;
    payload_t expected_data;
    begin
      active_requirement = "R7";

      bfm_drive_point();
      pop_tag = tag_arg;
      pop_en  = remove_arg;
      pop_req = 1'b1;

      wait_count = 0;
      completed  = 1'b0;

      while ((completed == 1'b0) && (wait_count < MAX_WAIT_CYCLES)) begin
        @(posedge clk);
        if (pop_gnt === 1'b1) begin
          completed  = 1'b1;
          oldest_idx = model_oldest_tag(tag_arg);
          expected_valid = (oldest_idx >= 0);

          if (pop_data_valid !== expected_valid) begin
            record_fail("R8",
              $sformatf("pop tag=%0d remove=%b valid=%b expected=%b",
                        tag_arg, remove_arg, pop_data_valid, expected_valid));
          end

          if (expected_valid) begin
            expected_data = model_q[oldest_idx].data_value;
            if (pop_data !== expected_data) begin
              record_fail("R8",
                $sformatf("pop tag=%0d remove=%b data=%h expected=%h",
                          tag_arg, remove_arg, pop_data, expected_data));
            end
            if (remove_arg)
              model_q.delete(oldest_idx);
          end
        end
        wait_count = wait_count + 1;
      end

      if (completed == 1'b0) begin
        fatal_fail("R7",
          $sformatf("pop made no forward progress: tag=%0d remove=%b entries=%0d",
                    tag_arg, remove_arg, model_q.size()));
      end

      @(negedge clk);
      check_status("after pop");
      pop_req = 1'b0;
      pop_en  = 1'b0;
      pop_tag = '0;
    end
  endtask

  // Search request: R12, including the all-zero-mask case of R13.
  task automatic do_search(
    input payload_t data_arg,
    input payload_t mask_arg
  );
    int wait_count;
    logic completed;
    logic expected_hit;
    begin
      active_requirement = "R11";

      bfm_drive_point();
      match_data = data_arg;
      match_mask = mask_arg;
      match_req  = '0;
      match_req[0] = 1'b1;

      wait_count = 0;
      completed  = 1'b0;

      while ((completed == 1'b0) && (wait_count < MAX_WAIT_CYCLES)) begin
        @(posedge clk);
        if (match_gnt[0] === 1'b1) begin
          completed = 1'b1;
          expected_hit = model_has_match(data_arg, mask_arg);
          if (match_hit[0] !== expected_hit) begin
            record_fail("R12",
              $sformatf("search data=%h mask=%h hit=%b expected=%b entries=%0d",
                        data_arg, mask_arg, match_hit[0],
                        expected_hit, model_q.size()));
          end
        end
        wait_count = wait_count + 1;
      end

      if (completed == 1'b0) begin
        fatal_fail("R11",
          $sformatf("search made no forward progress: data=%h mask=%h entries=%0d",
                    data_arg, mask_arg, model_q.size()));
      end

      @(negedge clk);
      check_status("after search");
      match_req  = '0;
      match_data = '0;
      match_mask = '0;
    end
  endtask

  // R5: while the reference store is full, push_gnt_o must be low, including
  // when a push is actively requested.
  task automatic check_push_blocked_full();
    int check_count;
    begin
      active_requirement = "R5";

      bfm_drive_point();

      // Request is still low here, and R5 is independent of push_req_i.
      if (push_gnt !== 1'b0) begin
        record_fail("R5",
          $sformatf("push_gnt_o=%b with full store and push_req_i=0", push_gnt));
      end

      push_tag  = 3'd7;
      push_data = 32'hFFFF_FFFF;
      push_req  = 1'b1;

      for (check_count = 0; check_count < 3; check_count = check_count + 1) begin
        @(posedge clk);
        check_status("full push attempt");
        if (push_gnt !== 1'b0) begin
          record_fail("R5",
            $sformatf("push_gnt_o=%b while store holds %0d entries",
                      push_gnt, model_q.size()));
        end

        @(negedge clk);
        if (push_gnt !== 1'b0) begin
          record_fail("R5",
            $sformatf("push_gnt_o=%b while store holds %0d entries",
                      push_gnt, model_q.size()));
        end
      end

      check_status("after full push attempt");
      push_req  = 1'b0;
      push_tag  = '0;
      push_data = '0;
    end
  endtask

  // -------------------------------------------------------------------------
  // Independent watchdog
  // -------------------------------------------------------------------------
  initial begin
    #20_000_000;
    $display("FAIL %s: watchdog timeout (no forward progress)",
             active_requirement);
    $display("RESULT: FAIL");
    $finish;
  end

  // -------------------------------------------------------------------------
  // Directed test sequence
  // -------------------------------------------------------------------------
  initial begin : test_runner
    error_count = 0;
    active_requirement = "R15";

    push_tag   = '0;
    push_data  = '0;
    push_req   = 1'b0;
    match_data = '0;
    match_mask = '0;
    match_req  = '0;
    pop_tag    = '0;
    pop_en     = 1'b0;
    pop_req    = 1'b0;

    model_q.delete();

    bfm_reset(4);
    model_q.delete();
    check_reset_status();

    // Empty-store searches and absent-tag pops.
    do_search(32'h0000_0000, 32'h0000_0000);
    do_search(32'hFFFF_FFFF, 32'hFFFF_FFFF);
    do_pop(3'd5, 1'b0);
    do_pop(3'd5, 1'b1);

    // Interleaved tags: per-tag FIFO order, search over all payloads/tags,
    // masked matching, and peek-versus-remove behavior.
    do_push(3'd1, 32'h0000_00A1, "R4");
    do_push(3'd2, 32'h1234_5678, "R4");
    do_push(3'd1, 32'h0000_00A2, "R4");
    do_push(3'd3, 32'hFFFF_00F0, "R4");
    do_push(3'd2, 32'h1234_5678, "R4");
    do_push(3'd0, 32'h0000_0000, "R4");

    // R13 is checked through R12's if-and-only-if.
    do_search(32'hDEAD_BEEF, 32'h0000_0000);
    do_search(32'h0000_00A2, 32'hFFFF_FFFF);
    do_search(32'hDEAD_BEEF, 32'hFFFF_FFFF);
    do_search(32'h1234_0000, 32'hFFFF_0000);
    do_search(32'hFFFF_FFA2, 32'h0000_00FF);
    do_search(32'hAAAA_AAAA, 32'hFFFF_FFFF);

    // Two consecutive peeks must both return A1.
    do_pop(3'd1, 1'b0);
    do_pop(3'd1, 1'b0);
    do_pop(3'd1, 1'b1);
    do_pop(3'd1, 1'b0);
    do_pop(3'd1, 1'b1);
    do_pop(3'd1, 1'b1);

    do_pop(3'd2, 1'b0);
    do_pop(3'd2, 1'b1);
    do_pop(3'd2, 1'b1);
    do_pop(3'd2, 1'b1);

    do_pop(3'd3, 1'b1);
    do_pop(3'd0, 1'b1);
    check_status("after mixed-tag drain");

    // R1: all SLOTS entries may carry the same tag.
    for (i = 0; i < SLOTS; i = i + 1)
      do_push(3'd7, 32'hA500_0000 + i, "R1");

    check_status("same-tag capacity fill");
    do_search(32'h1234_5678, 32'h0000_0000);
    do_search(32'hA500_0000, 32'hFFFF_FFFF);
    do_search(32'hA500_0007, 32'hFFFF_FFFF);
    do_search(32'hA500_0008, 32'hFFFF_FFFF);

    check_push_blocked_full();

    // A peek at full must neither remove the entry nor change full_o.
    do_pop(3'd7, 1'b0);
    check_status("after full-store peek");

    // R2/R8: all eight same-tag entries must come out in insertion order.
    for (i = 0; i < SLOTS; i = i + 1)
      do_pop(3'd7, 1'b1);
    do_pop(3'd7, 1'b1);
    check_status("after same-tag drain");

    // R1: a different distribution also fills the shared capacity.
    do_push(3'd0, 32'h0000_0010, "R1");
    do_push(3'd0, 32'h0000_0011, "R1");
    do_push(3'd1, 32'h0000_0020, "R1");
    do_push(3'd2, 32'h0000_0030, "R1");
    do_push(3'd2, 32'h0000_0031, "R1");
    do_push(3'd2, 32'h0000_0032, "R1");
    do_push(3'd0, 32'h0000_0012, "R1");
    do_push(3'd1, 32'h0000_0021, "R1");
    check_status("mixed-distribution capacity fill");
    check_push_blocked_full();

    do_pop(3'd0, 1'b1);
    do_pop(3'd0, 1'b1);
    do_pop(3'd0, 1'b1);
    do_pop(3'd1, 1'b1);
    do_pop(3'd1, 1'b1);
    do_pop(3'd2, 1'b1);
    do_pop(3'd2, 1'b1);
    do_pop(3'd2, 1'b1);
    check_status("after mixed-distribution drain");

    // R15: reset must discard entries that were present before reset.
    do_push(3'd4, 32'hCAFE_BABE, "R4");
    do_push(3'd6, 32'h0BAD_F00D, "R4");

    active_requirement = "R15";
    bfm_reset(3);
    model_q.delete();
    check_reset_status();

    do_search(32'h0000_0000, 32'h0000_0000);
    do_pop(3'd4, 1'b1);
    do_pop(3'd6, 1'b0);

    // Confirm normal operation after reset.
    do_push(3'd6, 32'h1234_5678, "R4");
    do_pop(3'd6, 1'b1);
    check_status("final");

    if (error_count == 0)
      $display("RESULT: PASS");
    else
      $display("RESULT: FAIL");

    $finish;
  end

endmodule
