`timescale 1ns/1ps

module tag_tracker_tb;

  localparam int TAG_W   = 3;
  localparam int SLOTS   = 8;
  localparam int N_MATCH = 1;

  typedef logic [31:0] payload_t;
  typedef logic [TAG_W-1:0] tag_t;

  logic clk;
  logic rst_n;

  tag_t     push_tag_i;
  payload_t push_data_i;
  logic     push_req_i;
  logic     push_gnt_o;

  payload_t [N_MATCH-1:0] match_data_i;
  payload_t [N_MATCH-1:0] match_mask_i;
  logic     [N_MATCH-1:0] match_req_i;
  logic     [N_MATCH-1:0] match_hit_o;
  logic     [N_MATCH-1:0] match_gnt_o;

  tag_t     pop_tag_i;
  logic     pop_en_i;
  logic     pop_req_i;
  payload_t pop_data_o;
  logic     pop_data_valid_o;
  logic     pop_gnt_o;

  logic full_o;
  logic empty_o;

  tag_tracker #(
    .TAG_W       (TAG_W),
    .SLOTS       (SLOTS),
    .FULL_RATE   (1'b0),
    .CUT_POP_PATH(1'b0),
    .N_MATCH     (N_MATCH),
    .payload_t   (payload_t)
  ) dut (
    .clk_i           (clk),
    .rst_ni          (rst_n),
    .push_tag_i      (push_tag_i),
    .push_data_i     (push_data_i),
    .push_req_i      (push_req_i),
    .push_gnt_o      (push_gnt_o),
    .match_data_i    (match_data_i),
    .match_mask_i    (match_mask_i),
    .match_req_i     (match_req_i),
    .match_hit_o     (match_hit_o),
    .match_gnt_o     (match_gnt_o),
    .pop_tag_i       (pop_tag_i),
    .pop_en_i        (pop_en_i),
    .pop_req_i       (pop_req_i),
    .pop_data_o      (pop_data_o),
    .pop_data_valid_o(pop_data_valid_o),
    .pop_gnt_o       (pop_gnt_o),
    .full_o          (full_o),
    .empty_o         (empty_o)
  );

  // -------------------------------------------------------------------------
  // Reference model
  // -------------------------------------------------------------------------
  typedef struct packed {
    tag_t     tag;
    payload_t data;
  } model_entry_t;

  model_entry_t model_q[$];

  integer error_count;
  integer i;
  bit finished;
  string active_rule;

  // -------------------------------------------------------------------------
  // Provided plumbing: clock, reset, and timing helpers
  // -------------------------------------------------------------------------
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

  task automatic bfm_drive_point();
    @(negedge clk);
  endtask

  task automatic bfm_tick();
    @(posedge clk);
  endtask

  // -------------------------------------------------------------------------
  // Diagnostics
  // -------------------------------------------------------------------------
  task automatic record_fail(input string rule, input string detail);
    begin
      if (finished !== 1'b1) begin
        error_count = error_count + 1;
        $display("%s: FAIL: %s", rule, detail);
        if (error_count >= 100) begin
          finished = 1'b1;
          $display("RESULT: FAIL");
          $finish;
        end
      end
    end
  endtask

  task automatic check_status(input string where);
    integer count_now;
    begin
      count_now = model_q.size();

      if (count_now == 0) begin
        if (empty_o !== 1'b1) begin
          record_fail("R14",
            $sformatf("%s: empty_o=%b with empty model (full_o=%b)",
                      where, empty_o, full_o));
        end
        if (full_o !== 1'b0) begin
          record_fail("R14",
            $sformatf("%s: full_o=%b with empty model (empty_o=%b)",
                      where, full_o, empty_o));
        end
      end else if (count_now == SLOTS) begin
        if (empty_o !== 1'b0) begin
          record_fail("R14",
            $sformatf("%s: empty_o=%b with full model (full_o=%b)",
                      where, empty_o, full_o));
        end
        if (full_o !== 1'b1) begin
          record_fail("R14",
            $sformatf("%s: full_o=%b with model_count=%0d",
                      where, full_o, count_now));
        end
      end else begin
        if (empty_o !== 1'b0) begin
          record_fail("R14",
            $sformatf("%s: empty_o=%b with model_count=%0d",
                      where, empty_o, count_now));
        end
        if (full_o !== 1'b0) begin
          record_fail("R14",
            $sformatf("%s: full_o=%b with model_count=%0d",
                      where, full_o, count_now));
        end
      end
    end
  endtask

  task automatic check_reset_status(input string where);
    begin
      if (empty_o !== 1'b1) begin
        record_fail("R15",
          $sformatf("%s: empty_o=%b after reset release", where, empty_o));
      end
      if (full_o !== 1'b0) begin
        record_fail("R15",
          $sformatf("%s: full_o=%b after reset release", where, full_o));
      end
    end
  endtask

  // -------------------------------------------------------------------------
  // Request/grant transactors.  Requests and their payloads remain stable
  // until the corresponding grant is observed at a rising edge.
  // -------------------------------------------------------------------------
  task automatic do_push(
    input tag_t tag_arg,
    input payload_t data_arg,
    input string where
  );
    model_entry_t new_entry;
    bit completed;
    begin
      active_rule = "R1/R4";
      bfm_drive_point();

      push_tag_i  = tag_arg;
      push_data_i = data_arg;
      push_req_i  = 1'b1;
      completed   = 1'b0;

      while (completed == 1'b0) begin
        bfm_tick();

        if (push_gnt_o === 1'b1) begin
          if (model_q.size() >= SLOTS) begin
            record_fail("R5",
              $sformatf("%s: push completed while model holds %0d entries",
                        where, model_q.size()));
          end else begin
            new_entry.tag  = tag_arg;
            new_entry.data = data_arg;
            model_q.push_back(new_entry);
          end
          completed = 1'b1;
        end else if (push_gnt_o !== 1'b0) begin
          record_fail("R4",
            $sformatf("%s: push_gnt_o=%b while request is active",
                      where, push_gnt_o));
        end
      end

      bfm_drive_point();
      push_req_i = 1'b0;
      check_status(where);
    end
  endtask

  task automatic do_pop(
    input tag_t tag_arg,
    input logic remove_arg,
    input string where
  );
    integer idx;
    integer found_idx;
    logic expected_valid;
    payload_t expected_data;
    bit completed;
    begin
      active_rule = "R7/R8";
      bfm_drive_point();

      pop_tag_i = tag_arg;
      pop_en_i  = remove_arg;
      pop_req_i = 1'b1;
      completed = 1'b0;

      while (completed == 1'b0) begin
        bfm_tick();

        if (pop_gnt_o === 1'b1) begin
          found_idx = -1;
          for (idx = 0; idx < model_q.size(); idx = idx + 1) begin
            if ((found_idx < 0) && (model_q[idx].tag == tag_arg)) begin
              found_idx = idx;
            end
          end

          expected_valid = (found_idx >= 0);

          if (pop_data_valid_o !== expected_valid) begin
            record_fail("R8",
              $sformatf("%s: tag=%0d expected valid=%0b, got valid=%0b (pop_en=%0b)",
                        where, tag_arg, expected_valid,
                        pop_data_valid_o, remove_arg));
          end

          if (expected_valid) begin
            expected_data = model_q[found_idx].data;

            if ((pop_data_valid_o === 1'b1) &&
                (pop_data_o !== expected_data)) begin
              record_fail("R8",
                $sformatf("%s: tag=%0d expected oldest data=%08x, got %08x",
                          where, tag_arg, expected_data, pop_data_o));
            end

            if (remove_arg) begin
              model_q.delete(found_idx);
            end
          end

          completed = 1'b1;
        end else if (pop_gnt_o !== 1'b0) begin
          record_fail("R7",
            $sformatf("%s: pop_gnt_o=%b while request is active",
                      where, pop_gnt_o));
        end
      end

      bfm_drive_point();
      pop_req_i = 1'b0;
      pop_en_i  = 1'b0;
      check_status(where);
    end
  endtask

  task automatic do_search(
    input payload_t data_arg,
    input payload_t mask_arg,
    input string where
  );
    integer idx;
    logic expected_hit;
    bit completed;
    begin
      active_rule = "R11/R12";
      bfm_drive_point();

      match_data_i[0] = data_arg;
      match_mask_i[0] = mask_arg;
      match_req_i[0]  = 1'b1;
      completed       = 1'b0;

      while (completed == 1'b0) begin
        bfm_tick();

        if (match_gnt_o[0] === 1'b1) begin
          expected_hit = 1'b0;
          for (idx = 0; idx < model_q.size(); idx = idx + 1) begin
            if ((model_q[idx].data & mask_arg) == (data_arg & mask_arg)) begin
              expected_hit = 1'b1;
            end
          end

          if (match_hit_o[0] !== expected_hit) begin
            record_fail("R12",
              $sformatf("%s: data=%08x mask=%08x expected hit=%0b, got %0b",
                        where, data_arg, mask_arg,
                        expected_hit, match_hit_o[0]));
          end

          completed = 1'b1;
        end else if (match_gnt_o[0] !== 1'b0) begin
          record_fail("R11",
            $sformatf("%s: match_gnt_o[0]=%b while request is active",
                      where, match_gnt_o[0]));
        end
      end

      bfm_drive_point();
      match_req_i[0] = 1'b0;
    end
  endtask

  task automatic check_push_blocked_when_full(
    input tag_t tag_arg,
    input payload_t data_arg,
    input string where
  );
    integer cycle_idx;
    begin
      active_rule = "R5";
      bfm_drive_point();

      push_tag_i  = tag_arg;
      push_data_i = data_arg;
      push_req_i  = 1'b1;

      for (cycle_idx = 0; cycle_idx < 4; cycle_idx = cycle_idx + 1) begin
        bfm_tick();
        if (push_gnt_o !== 1'b0) begin
          record_fail("R5",
            $sformatf("%s: push_gnt_o=%b while store is full",
                      where, push_gnt_o));
        end
        bfm_drive_point();
      end

      push_req_i = 1'b0;
      check_status(where);
    end
  endtask

  // -------------------------------------------------------------------------
  // Watchdog
  // -------------------------------------------------------------------------
  initial begin
    #20_000_000;
    if (finished !== 1'b1) begin
      $display("%s: FAIL: watchdog expired without forward progress",
               active_rule);
      finished = 1'b1;
      $display("RESULT: FAIL");
      $finish;
    end
  end

  // -------------------------------------------------------------------------
  // Stimulus
  // -------------------------------------------------------------------------
  initial begin : stimulus
    push_tag_i   = '0;
    push_data_i  = '0;
    push_req_i   = 1'b0;
    match_data_i = '0;
    match_mask_i = '0;
    match_req_i  = '0;
    pop_tag_i    = '0;
    pop_en_i     = 1'b0;
    pop_req_i    = 1'b0;

    error_count = 0;
    finished    = 1'b0;
    active_rule = "R15";
    model_q.delete();

    // Initial reset.
    bfm_reset(4);
    model_q.delete();
    bfm_drive_point();
    check_reset_status("initial reset");

    // Empty-store behavior, including the all-zero search mask.
    do_search(32'h0000_0000, 32'h0000_0000, "empty zero-mask search");
    do_search(32'hFFFF_FFFF, 32'hFFFF_FFFF, "empty exact search");
    do_pop(3'd2, 1'b0, "empty-tag peek");
    do_pop(3'd2, 1'b1, "empty-tag pop");
    check_status("after empty accesses");

    // A zero payload is still a stored entry.
    do_push(3'd2, 32'h0000_0000, "zero payload push");
    do_search(32'h0000_0000, 32'hFFFF_FFFF, "zero payload exact search");
    do_search(32'h0000_0000, 32'h0000_0000, "zero payload zero-mask search");
    do_pop(3'd2, 1'b0, "zero payload peek");
    do_pop(3'd2, 1'b1, "zero payload pop");
    do_pop(3'd2, 1'b1, "zero payload absent pop");

    // Single-entry push, search masks, peeks, and removal.
    do_push(3'd1, 32'hA5A5_F00D, "single entry push");
    do_search(32'h0000_0000, 32'h0000_0000, "single entry zero-mask search");
    do_search(32'hA5A5_F00D, 32'hFFFF_FFFF, "single entry exact hit");
    do_search(32'h5A5A_0FF2, 32'hFFFF_FFFF, "single entry exact miss");
    do_search(32'hA5A5_F0FF, 32'hFFFF_FF00, "masked search hit");
    do_search(32'hA5A5_F10D, 32'hFFFF_FF00, "masked search miss");
    do_search(32'h0000_0000, 32'h0000_00FF, "low-byte search miss");
    do_pop(3'd1, 1'b0, "single entry first peek");
    do_pop(3'd1, 1'b0, "single entry second peek");
    do_pop(3'd2, 1'b1, "absent tag while another tag is present");
    do_pop(3'd1, 1'b1, "single entry pop");
    do_pop(3'd1, 1'b1, "single entry pop after removal");

    // Interleaved tags: only per-tag FIFO order is required.
    do_push(3'd0, 32'h1000_0000, "mixed push tag0 first");
    do_push(3'd1, 32'h2000_0000, "mixed push tag1 first");
    do_push(3'd0, 32'h1000_0001, "mixed push tag0 second");
    do_push(3'd2, 32'h3000_0000, "mixed push tag2 first");
    do_push(3'd1, 32'h2000_0001, "mixed push tag1 second");
    do_push(3'd0, 32'h1000_0002, "mixed push tag0 third");

    do_search(32'h3000_0000, 32'hFFFF_FFFF, "cross-tag payload search tag2");
    do_search(32'h2000_0001, 32'hFFFF_FFFF, "cross-tag payload search tag1");
    do_search(32'h0000_0000, 32'h0000_0000, "nonempty zero-mask search");
    do_search(32'h1000_0000, 32'hFFFF_FFFE, "multi-entry masked search");
    do_search(32'hDEAD_BEEF, 32'hFFFF_FFFF, "mixed-store exact miss");

    do_pop(3'd0, 1'b0, "tag0 peek oldest");
    do_pop(3'd0, 1'b1, "tag0 pop oldest");
    do_pop(3'd0, 1'b1, "tag0 pop second");
    do_pop(3'd0, 1'b0, "tag0 peek last");
    do_pop(3'd0, 1'b1, "tag0 pop last");
    do_pop(3'd0, 1'b1, "tag0 absent after three removals");

    do_pop(3'd1, 1'b1, "tag1 pop oldest");
    do_pop(3'd1, 1'b0, "tag1 peek remaining");
    do_pop(3'd1, 1'b0, "tag1 repeated peek");
    do_pop(3'd1, 1'b1, "tag1 pop remaining");

    do_pop(3'd2, 1'b1, "tag2 pop only entry");
    check_status("after interleaved-tag drain");

    // R1: all SLOTS entries may carry the same tag.
    for (i = 0; i < SLOTS; i = i + 1) begin
      do_push(3'd5, 32'hA500_0000 + i,
              $sformatf("same-tag capacity push %0d", i));
    end
    check_status("same-tag capacity full");

    check_push_blocked_when_full(3'd5, 32'hBAD0_0000,
                                 "push request while full");

    do_search(32'h0000_0000, 32'h0000_0000, "full-store zero-mask search");
    do_search(32'hA500_0003, 32'hFFFF_FFFF, "full-store middle-entry search");
    do_search(32'hA500_0008, 32'hFFFF_FFFF, "full-store absent-data search");

    // R2/R8/R9: eight same-tag entries must come out oldest first, and
    // every peek must leave the entry in place.
    for (i = 0; i < SLOTS; i = i + 1) begin
      do_pop(3'd5, 1'b0, $sformatf("same-tag peek %0d", i));
      do_pop(3'd5, 1'b1, $sformatf("same-tag pop %0d", i));
    end
    do_pop(3'd5, 1'b1, "same-tag absent pop after drain");
    check_status("after same-tag drain");

    // A full store with a mixed distribution of tags.
    for (i = 0; i < SLOTS; i = i + 1) begin
      case (i)
        0, 1, 7: do_push(3'd0, 32'hB000_0000 + i,
                         $sformatf("mixed-full push %0d tag0", i));
        2, 4:    do_push(3'd1, 32'hB000_0000 + i,
                         $sformatf("mixed-full push %0d tag1", i));
        3, 6:    do_push(3'd2, 32'hB000_0000 + i,
                         $sformatf("mixed-full push %0d tag2", i));
        default: do_push(3'd3, 32'hB000_0000 + i,
                         $sformatf("mixed-full push %0d tag3", i));
      endcase
    end
    check_status("mixed distribution full");

    do_search(32'hB000_0000, 32'hFFFF_FFFF, "mixed-full search entry0");
    do_search(32'hB000_0005, 32'hFFFF_FFFF, "mixed-full search entry5");
    do_search(32'hB000_0007, 32'hFFFF_FFFF, "mixed-full search entry7");
    do_search(32'hB000_0008, 32'hFFFF_FFFF, "mixed-full absent-data search");
    do_search(32'h0000_0000, 32'h0000_0000, "mixed-full zero-mask search");

    // Reset from the full state must clear both status outputs and contents.
    bfm_reset(3);
    model_q.delete();
    bfm_drive_point();
    check_reset_status("reset from full");
    do_search(32'h0000_0000, 32'h0000_0000, "zero-mask search after full reset");
    do_pop(3'd0, 1'b0, "tag0 absent after full reset");
    do_pop(3'd3, 1'b1, "tag3 absent after full reset");
    check_status("after reset from full");

    // Exercise every tag encoding and remove tags in a non-insertion order.
    for (i = 0; i < SLOTS; i = i + 1) begin
      do_push(i[2:0], 32'hC000_0000 + i,
              $sformatf("all-tag push tag%0d", i));
    end
    check_status("all tags full");

    for (i = 0; i < SLOTS; i = i + 1) begin
      do_search(32'hC000_0000 + i, 32'hFFFF_FFFF,
                $sformatf("all-tag search data%0d", i));
    end

    for (i = SLOTS-1; i >= 0; i = i - 1) begin
      do_pop(i[2:0], 1'b0, $sformatf("all-tag peek tag%0d", i));
      do_pop(i[2:0], 1'b1, $sformatf("all-tag pop tag%0d", i));
    end
    check_status("after all-tag drain");

    // Reset with several entries present, then verify normal reuse.
    do_push(3'd7, 32'hDEAD_0001, "pre-reset tag7 first");
    do_push(3'd7, 32'hDEAD_0002, "pre-reset tag7 second");
    do_push(3'd3, 32'hDEAD_0003, "pre-reset tag3");

    bfm_reset(3);
    model_q.delete();
    bfm_drive_point();
    check_reset_status("nonempty reset");

    do_search(32'h0000_0000, 32'h0000_0000, "search after nonempty reset");
    do_pop(3'd7, 1'b0, "tag7 cleared by reset");
    do_pop(3'd3, 1'b1, "tag3 cleared by reset");
    check_status("after nonempty reset checks");

    do_push(3'd7, 32'h1234_5678, "post-reset reuse push");
    do_pop(3'd7, 1'b0, "post-reset reuse peek");
    do_pop(3'd7, 1'b1, "post-reset reuse pop");
    check_status("final status");

    if (error_count == 0) begin
      finished = 1'b1;
      $display("RESULT: PASS");
    end else begin
      finished = 1'b1;
      $display("RESULT: FAIL");
    end
    $finish;
  end

endmodule
