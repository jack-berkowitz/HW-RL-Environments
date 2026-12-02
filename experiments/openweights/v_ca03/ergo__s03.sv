module id_width_conv_tb;

  localparam int SLV_ID_W        = 4;
  localparam int MST_ID_W        = 2;
  localparam int ADDR_W          = 32;
  localparam int DATA_W          = 32;
  localparam int MAX_UNIQ_IDS    = 4;
  localparam int MAX_TXNS_PER_ID = 2;

  localparam int SLV_IDS = (1 << SLV_ID_W);
  localparam int MST_IDS = (1 << MST_ID_W);

  localparam int ACC_BUDGET = 50000;
  localparam int A4_BUDGET  = 50000;
  localparam int PATIENCE   = 50000;
  localparam int BLOCK_WAIT = 8;

  logic clk;
  logic rst_n;

  logic [SLV_ID_W-1:0] s_awid;
  logic [ADDR_W-1:0]   s_awaddr;
  logic [7:0]          s_awlen;
  logic                s_awvalid;
  logic                s_awready;

  logic [DATA_W-1:0]   s_wdata;
  logic [DATA_W/8-1:0] s_wstrb;
  logic                s_wlast;
  logic                s_wvalid;
  logic                s_wready;

  logic [SLV_ID_W-1:0] s_bid;
  logic [1:0]          s_bresp;
  logic                s_bvalid;
  logic                s_bready;

  logic [SLV_ID_W-1:0] s_arid;
  logic [ADDR_W-1:0]   s_araddr;
  logic [7:0]          s_arlen;
  logic                s_arvalid;
  logic                s_arready;

  logic [SLV_ID_W-1:0] s_rid;
  logic [DATA_W-1:0]   s_rdata;
  logic [1:0]          s_rresp;
  logic                s_rlast;
  logic                s_rvalid;
  logic                s_rready;

  logic [MST_ID_W-1:0] m_awid;
  logic [ADDR_W-1:0]   m_awaddr;
  logic [7:0]          m_awlen;
  logic                m_awvalid;
  logic                m_awready;

  logic [DATA_W-1:0]   m_wdata;
  logic [DATA_W/8-1:0] m_wstrb;
  logic                m_wlast;
  logic                m_wvalid;
  logic                m_wready;

  logic [MST_ID_W-1:0] m_bid;
  logic [1:0]          m_bresp;
  logic                m_bvalid;
  logic                m_bready;

  logic [MST_ID_W-1:0] m_arid;
  logic [ADDR_W-1:0]   m_araddr;
  logic [7:0]          m_arlen;
  logic                m_arvalid;
  logic                m_arready;

  logic [MST_ID_W-1:0] m_rid;
  logic [DATA_W-1:0]   m_rdata;
  logic [1:0]          m_rresp;
  logic                m_rlast;
  logic                m_rvalid;
  logic                m_rready;

  id_width_conv #(
    .SLV_ID_W(SLV_ID_W),
    .MST_ID_W(MST_ID_W),
    .ADDR_W(ADDR_W),
    .DATA_W(DATA_W),
    .MAX_UNIQ_IDS(MAX_UNIQ_IDS),
    .MAX_TXNS_PER_ID(MAX_TXNS_PER_ID)
  ) dut (
    .clk_i(clk),
    .rst_ni(rst_n),

    .s_awid(s_awid),
    .s_awaddr(s_awaddr),
    .s_awlen(s_awlen),
    .s_awvalid(s_awvalid),
    .s_awready(s_awready),

    .s_wdata(s_wdata),
    .s_wstrb(s_wstrb),
    .s_wlast(s_wlast),
    .s_wvalid(s_wvalid),
    .s_wready(s_wready),

    .s_bid(s_bid),
    .s_bresp(s_bresp),
    .s_bvalid(s_bvalid),
    .s_bready(s_bready),

    .s_arid(s_arid),
    .s_araddr(s_araddr),
    .s_arlen(s_arlen),
    .s_arvalid(s_arvalid),
    .s_arready(s_arready),

    .s_rid(s_rid),
    .s_rdata(s_rdata),
    .s_rresp(s_rresp),
    .s_rlast(s_rlast),
    .s_rvalid(s_rvalid),
    .s_rready(s_rready),

    .m_awid(m_awid),
    .m_awaddr(m_awaddr),
    .m_awlen(m_awlen),
    .m_awvalid(m_awvalid),
    .m_awready(m_awready),

    .m_wdata(m_wdata),
    .m_wstrb(m_wstrb),
    .m_wlast(m_wlast),
    .m_wvalid(m_wvalid),
    .m_wready(m_wready),

    .m_bid(m_bid),
    .m_bresp(m_bresp),
    .m_bvalid(m_bvalid),
    .m_bready(m_bready),

    .m_arid(m_arid),
    .m_araddr(m_araddr),
    .m_arlen(m_arlen),
    .m_arvalid(m_arvalid),
    .m_arready(m_arready),

    .m_rid(m_rid),
    .m_rdata(m_rdata),
    .m_rresp(m_rresp),
    .m_rlast(m_rlast),
    .m_rvalid(m_rvalid),
    .m_rready(m_rready)
  );

  initial begin
    clk = 1'b0;
    forever #5 clk = ~clk;
  end

  initial rst_n = 1'b0;

  integer cyc;
  integer errors;
  integer token_next;
  bit     f1_watch_resp;
  bit     reset_seen;
  bit     f1_reset_reported;

  integer rd_total;
  integer wr_total;
  integer rd_seq_ctr;
  integer wr_seq_ctr;

  integer rd_count [0:SLV_IDS-1];
  integer wr_count [0:SLV_IDS-1];
  integer rd_retire_cyc [0:SLV_IDS-1];
  integer wr_retire_cyc [0:SLV_IDS-1];

  bit rd_active [0:255];
  bit wr_active [0:255];

  logic [SLV_ID_W-1:0] rd_tok_sid [0:255];
  logic [SLV_ID_W-1:0] wr_tok_sid [0:255];

  logic [ADDR_W-1:0] rd_tok_addr [0:255];
  logic [ADDR_W-1:0] wr_tok_addr [0:255];

  logic [7:0] rd_tok_len [0:255];
  logic [7:0] wr_tok_len [0:255];

  integer rd_tok_beat [0:255];
  integer rd_inj_beats [0:255];
  integer rd_tok_acc_cyc [0:255];
  integer wr_tok_acc_cyc [0:255];
  integer rd_tok_seq [0:255];
  integer wr_tok_seq [0:255];

  bit rd_mst_seen [0:255];
  bit wr_mst_seen [0:255];

  logic [MST_ID_W-1:0] rd_tok_mid [0:255];
  logic [MST_ID_W-1:0] wr_tok_mid [0:255];

  bit wr_resp_pending [0:255];

  logic [DATA_W+DATA_W/8:0] wexp_q [$];
  logic [DATA_W+DATA_W/8:0] mon_wbits;

  integer mon_k;
  integer mon_found;
  integer mon_best;
  integer mon_tok;
  integer mon_sid;
  integer mon_beat;
  integer mon_distinct;
  integer mon_collision;

  task automatic fail(input string req, input string msg);
    begin
      errors = errors + 1;
      if (errors <= 300)
        $display("FAIL %s: %s (cycle %0d)", req, msg, cyc);
    end
  endtask

  function automatic [ADDR_W-1:0] rd_addr(input integer token);
    begin
      rd_addr = 32'h1000_0000 | token;
    end
  endfunction

  function automatic [ADDR_W-1:0] wr_addr(input integer token);
    begin
      wr_addr = 32'h2000_0000 | token;
    end
  endfunction

  function automatic [DATA_W-1:0] exp_rdata(input integer token,
                                            input integer beat);
    begin
      exp_rdata = 32'hA5A5_0000 ^ (token << 8) ^ beat;
    end
  endfunction

  function automatic [DATA_W-1:0] wdata_func(input integer token,
                                             input integer beat);
    begin
      wdata_func = 32'hC000_0000 ^ (token << 8) ^ beat;
    end
  endfunction

  function automatic [DATA_W/8-1:0] wstrb_func(input integer token,
                                               input integer beat);
    begin
      wstrb_func = 4'b0001 << (beat % 4);
    end
  endfunction

  function automatic [1:0] rd_resp_func(input integer token,
                                        input integer beat);
    begin
      if (((token + beat) % 3) == 0)
        rd_resp_func = 2'b10;
      else
        rd_resp_func = 2'b00;
    end
  endfunction

  function automatic [1:0] wr_resp_func(input integer token);
    begin
      if ((token % 3) == 0)
        wr_resp_func = 2'b10;
      else
        wr_resp_func = 2'b00;
    end
  endfunction

  task automatic clear_model;
    integer j;
    begin
      rd_total = 0;
      wr_total = 0;
      rd_seq_ctr = 0;
      wr_seq_ctr = 0;
      wexp_q.delete();

      for (j = 0; j < SLV_IDS; j = j + 1) begin
        rd_count[j] = 0;
        wr_count[j] = 0;
        rd_retire_cyc[j] = -1;
        wr_retire_cyc[j] = -1;
      end

      for (j = 0; j < 256; j = j + 1) begin
        rd_active[j] = 1'b0;
        wr_active[j] = 1'b0;
        rd_mst_seen[j] = 1'b0;
        wr_mst_seen[j] = 1'b0;
        rd_inj_beats[j] = 0;
        wr_resp_pending[j] = 1'b0;
      end
    end
  endtask

  task automatic alloc_tok(output integer token);
    begin
      token_next = token_next + 1;
      token = token_next;
      if (token_next > 250)
        fail("G1", "testbench token space exhausted");
    end
  endtask

  task automatic bfm_reset(input int cycles = 4);
    begin
      @(negedge clk);
      rst_n = 1'b0;
      repeat (cycles) @(posedge clk);
      @(negedge clk);
      rst_n = 1'b1;
    end
  endtask

  task automatic bfm_ar(input  logic [SLV_ID_W-1:0] id,
                        input  logic [ADDR_W-1:0]   addr,
                        input  logic [7:0]          len,
                        input  int                  budget,
                        output bit                  accepted,
                        output int                  waited);
    begin
      accepted = 1'b0;
      waited = 0;
      @(negedge clk);
      s_arid = id;
      s_araddr = addr;
      s_arlen = len;
      s_arvalid = 1'b1;
      while (waited < budget) begin
        @(posedge clk);
        if (s_arready) begin
          accepted = 1'b1;
          break;
        end
        waited++;
      end
      @(negedge clk) s_arvalid = 1'b0;
    end
  endtask

  task automatic bfm_aw(input  logic [SLV_ID_W-1:0] id,
                        input  logic [ADDR_W-1:0]   addr,
                        input  logic [7:0]          len,
                        input  int                  budget,
                        output bit                  accepted,
                        output int                  waited);
    begin
      accepted = 1'b0;
      waited = 0;
      @(negedge clk);
      s_awid = id;
      s_awaddr = addr;
      s_awlen = len;
      s_awvalid = 1'b1;
      while (waited < budget) begin
        @(posedge clk);
        if (s_awready) begin
          accepted = 1'b1;
          break;
        end
        waited++;
      end
      @(negedge clk) s_awvalid = 1'b0;
    end
  endtask

  task automatic bfm_w(input logic [DATA_W-1:0]   data,
                       input logic [DATA_W/8-1:0] strb,
                       input logic                last);
    integer waited;
    bit sent;
    begin
      waited = 0;
      sent = 1'b0;
      @(negedge clk);
      s_wdata = data;
      s_wstrb = strb;
      s_wlast = last;
      s_wvalid = 1'b1;
      while ((waited < PATIENCE) && !sent) begin
        @(posedge clk);
        if (s_wready)
          sent = 1'b1;
        else
          waited++;
      end
      if (!sent)
        fail("D4", "write data channel made no progress");
      @(negedge clk) s_wvalid = 1'b0;
    end
  endtask

  task automatic try_ar(input logic [SLV_ID_W-1:0] sid,
                        input integer token,
                        input logic [7:0] len,
                        input integer budget,
                        output bit accepted);
    integer waited;
    begin
      bfm_ar(sid, rd_addr(token), len, budget, accepted, waited);
    end
  endtask

  task automatic try_aw(input logic [SLV_ID_W-1:0] sid,
                        input integer token,
                        input logic [7:0] len,
                        input integer budget,
                        output bit accepted);
    integer waited;
    begin
      bfm_aw(sid, wr_addr(token), len, budget, accepted, waited);
    end
  endtask

  task automatic wait_rd_master(input integer token);
    integer waited;
    begin
      waited = 0;
      while (!rd_mst_seen[token] && (waited < PATIENCE)) begin
        @(negedge clk);
        waited++;
      end
      if (!rd_mst_seen[token])
        fail("D4", "accepted read was not forwarded exactly once");
    end
  endtask

  task automatic wait_wr_master(input integer token);
    integer waited;
    begin
      waited = 0;
      while (!wr_mst_seen[token] && (waited < PATIENCE)) begin
        @(negedge clk);
        waited++;
      end
      if (!wr_mst_seen[token])
        fail("D4", "accepted write was not forwarded exactly once");
    end
  endtask

  task automatic wait_rd_done(input integer token);
    integer waited;
    begin
      waited = 0;
      while (rd_active[token] && (waited < PATIENCE)) begin
        @(negedge clk);
        waited++;
      end
      if (rd_active[token])
        fail("D4", "read transaction did not produce exactly one response");
    end
  endtask

  task automatic wait_wr_done(input integer token);
    integer waited;
    begin
      waited = 0;
      while (wr_active[token] && (waited < PATIENCE)) begin
        @(negedge clk);
        waited++;
      end
      if (wr_active[token])
        fail("D4", "write transaction did not produce exactly one response");
    end
  endtask

  task automatic wait_wqueue_empty;
    integer waited;
    begin
      waited = 0;
      while ((wexp_q.size() != 0) && (waited < PATIENCE)) begin
        @(negedge clk);
        waited++;
      end
      if (wexp_q.size() != 0)
        fail("E1", "write data was not forwarded in address order (B3)");
    end
  endtask

  task automatic xfer_rbeat(input integer token, input integer beat);
    integer waited;
    bit sent;
    begin
      waited = 0;
      sent = 1'b0;
      @(negedge clk);
      rd_inj_beats[token] = rd_inj_beats[token] + 1;
      m_rid = rd_tok_mid[token];
      m_rdata = exp_rdata(token, beat);
      m_rresp = rd_resp_func(token, beat);
      m_rlast = (beat == rd_tok_len[token]);
      m_rvalid = 1'b1;
      while ((waited < PATIENCE) && !sent) begin
        @(posedge clk);
        if (m_rready)
          sent = 1'b1;
        else
          waited++;
      end
      if (!sent)
        fail("D4", "downstream read response channel made no progress");
      @(negedge clk);
      m_rvalid = 1'b0;
    end
  endtask

  task automatic xfer_bbeat(input integer token);
    integer waited;
    bit sent;
    begin
      waited = 0;
      sent = 1'b0;
      @(negedge clk);
      wr_resp_pending[token] = 1'b1;
      m_bid = wr_tok_mid[token];
      m_bresp = wr_resp_func(token);
      m_bvalid = 1'b1;
      while ((waited < PATIENCE) && !sent) begin
        @(posedge clk);
        if (m_bready)
          sent = 1'b1;
        else
          waited++;
      end
      if (!sent)
        fail("D4", "downstream write response channel made no progress");
      @(negedge clk);
      m_bvalid = 1'b0;
    end
  endtask

  task automatic complete_read(input integer token);
    integer b;
    begin
      wait_rd_master(token);
      if (rd_mst_seen[token] && rd_active[token]) begin
        for (b = 0; b <= rd_tok_len[token]; b = b + 1)
          xfer_rbeat(token, b);
        wait_rd_done(token);
      end
    end
  endtask

  task automatic complete_write(input integer token);
    begin
      wait_wr_master(token);
      wait_wqueue_empty();
      if ((wexp_q.size() == 0) && wr_mst_seen[token] && wr_active[token]) begin
        xfer_bbeat(token);
        wait_wr_done(token);
      end
    end
  endtask

  task automatic expect_idle;
    integer waited;
    begin
      waited = 0;
      while (((rd_total != 0) || (wr_total != 0) || (wexp_q.size() != 0)) &&
             (waited < 20)) begin
        @(negedge clk);
        waited++;
      end
      if (rd_total != 0)
        fail("D4", "read-side transactions remain after test cleanup");
      if (wr_total != 0)
        fail("D4", "write-side transactions remain after test cleanup");
      if (wexp_q.size() != 0)
        fail("E1", "write data remains unforwarded after test cleanup");
    end
  endtask

  task automatic inject_r_raw(input integer mid,
                              input logic [DATA_W-1:0] data,
                              input logic is_last);
    begin
      @(negedge clk);
      m_rid = mid[MST_ID_W-1:0];
      m_rdata = data;
      m_rresp = 2'b00;
      m_rlast = is_last;
      m_rvalid = 1'b1;
      repeat (2) @(posedge clk);
      @(negedge clk);
      m_rvalid = 1'b0;
    end
  endtask

  task automatic inject_b_raw(input integer mid);
    begin
      @(negedge clk);
      m_bid = mid[MST_ID_W-1:0];
      m_bresp = 2'b00;
      m_bvalid = 1'b1;
      repeat (2) @(posedge clk);
      @(negedge clk);
      m_bvalid = 1'b0;
    end
  endtask

  always @(posedge clk) begin
    cyc = cyc + 1;

    if (!rst_n) begin
      reset_seen = 1'b1;
      clear_model();
    end else begin
      reset_seen = 1'b0;

      if (f1_watch_resp && (s_rvalid || s_bvalid)) begin
        fail("F1", "response presented for a transaction discarded by reset");
        f1_watch_resp = 1'b0;
      end

      // Slave read responses.
      if (s_rvalid && s_rready) begin
        if (rd_total == 1) begin
          mon_found = -1;
          for (mon_k = 0; mon_k < 256; mon_k = mon_k + 1)
            if (rd_active[mon_k])
              mon_found = mon_k;
          if ((mon_found >= 0) && (s_rid !== rd_tok_sid[mon_found]))
            fail("C1", "read response identifier was not restored");
        end

        mon_found = -1;
        mon_best = 32'h7fffffff;
        for (mon_k = 1; mon_k < 256; mon_k = mon_k + 1) begin
          if (rd_active[mon_k] &&
              (rd_tok_sid[mon_k] == s_rid) &&
              (rd_tok_seq[mon_k] < mon_best)) begin
            mon_best = rd_tok_seq[mon_k];
            mon_found = mon_k;
          end
        end

        if (mon_found < 0) begin
          fail("C2", "read response has no outstanding transaction");
        end else begin
          mon_beat = rd_tok_beat[mon_found];

          if (mon_beat >= rd_inj_beats[mon_found])
            fail("D4", "read response beat was not produced by a master response");

          if (s_rresp !== rd_resp_func(mon_found, mon_beat))
            fail("E1", "read response resp was modified");

          if (s_rdata !== exp_rdata(mon_found, mon_beat))
            fail("E1", "read data or per-ID response order is wrong (B1)");

          if (s_rlast !== (mon_beat == rd_tok_len[mon_found]))
            fail("E1", "read response last was modified");

          rd_tok_beat[mon_found] = mon_beat + 1;

          if (mon_beat >= rd_tok_len[mon_found]) begin
            mon_sid = rd_tok_sid[mon_found];
            rd_active[mon_found] = 1'b0;
            rd_count[mon_sid] = rd_count[mon_sid] - 1;
            rd_total = rd_total - 1;
            if (rd_count[mon_sid] == 0)
              rd_retire_cyc[mon_sid] = cyc;
          end
        end
      end

      // Slave write responses.
      if (s_bvalid && s_bready) begin
        if (wr_total == 1) begin
          mon_found = -1;
          for (mon_k = 0; mon_k < 256; mon_k = mon_k + 1)
            if (wr_active[mon_k])
              mon_found = mon_k;
          if ((mon_found >= 0) && (s_bid !== wr_tok_sid[mon_found]))
            fail("C1", "write response identifier was not restored");
        end

        mon_found = -1;
        mon_best = 32'h7fffffff;
        for (mon_k = 1; mon_k < 256; mon_k = mon_k + 1) begin
          if (wr_active[mon_k] &&
              (wr_tok_sid[mon_k] == s_bid) &&
              (wr_tok_seq[mon_k] < mon_best)) begin
            mon_best = wr_tok_seq[mon_k];
            mon_found = mon_k;
          end
        end

        if (mon_found < 0) begin
          fail("C2", "write response has no outstanding transaction");
        end else begin
          if (!wr_resp_pending[mon_found])
            fail("D4", "write response was not produced by a master response");

          if (s_bresp !== wr_resp_func(mon_found))
            fail("E1", "write response resp was modified");

          mon_sid = wr_tok_sid[mon_found];
          wr_resp_pending[mon_found] = 1'b0;
          wr_active[mon_found] = 1'b0;
          wr_count[mon_sid] = wr_count[mon_sid] - 1;
          wr_total = wr_total - 1;
          if (wr_count[mon_sid] == 0)
            wr_retire_cyc[mon_sid] = cyc;
        end
      end

      // Accepted slave read address.
      if (s_arvalid && s_arready) begin
        mon_sid = s_arid;
        mon_tok = s_araddr[7:0];

        if (rd_count[mon_sid] >= MAX_TXNS_PER_ID)
          fail("A5", "too many outstanding reads for one slave identifier");

        if (rd_count[mon_sid] == 0) begin
          mon_distinct = 0;
          for (mon_k = 0; mon_k < SLV_IDS; mon_k = mon_k + 1)
            if (rd_count[mon_k] > 0)
              mon_distinct++;
          if (mon_distinct >= MAX_UNIQ_IDS)
            fail("A3", "new read identifier accepted with a full table");
        end

        if (rd_active[mon_tok]) begin
          fail("D4", "duplicate active read token in testbench stimulus");
        end else begin
          rd_active[mon_tok] = 1'b1;
          rd_tok_sid[mon_tok] = s_arid;
          rd_tok_addr[mon_tok] = s_araddr;
          rd_tok_len[mon_tok] = s_arlen;
          rd_tok_beat[mon_tok] = 0;
          rd_inj_beats[mon_tok] = 0;
          rd_mst_seen[mon_tok] = 1'b0;
          rd_tok_acc_cyc[mon_tok] = cyc;
          rd_seq_ctr = rd_seq_ctr + 1;
          rd_tok_seq[mon_tok] = rd_seq_ctr;
          rd_count[mon_sid] = rd_count[mon_sid] + 1;
          rd_total = rd_total + 1;
        end
      end

      // Accepted slave write address.
      if (s_awvalid && s_awready) begin
        mon_sid = s_awid;
        mon_tok = s_awaddr[7:0];

        if (wr_count[mon_sid] >= MAX_TXNS_PER_ID)
          fail("A5", "too many outstanding writes for one slave identifier");

        if (wr_count[mon_sid] == 0) begin
          mon_distinct = 0;
          for (mon_k = 0; mon_k < SLV_IDS; mon_k = mon_k + 1)
            if (wr_count[mon_k] > 0)
              mon_distinct++;
          if (mon_distinct >= MAX_UNIQ_IDS)
            fail("A3", "new write identifier accepted with a full table");
        end

        if (wr_active[mon_tok]) begin
          fail("D4", "duplicate active write token in testbench stimulus");
        end else begin
          wr_active[mon_tok] = 1'b1;
          wr_tok_sid[mon_tok] = s_awid;
          wr_tok_addr[mon_tok] = s_awaddr;
          wr_tok_len[mon_tok] = s_awlen;
          wr_mst_seen[mon_tok] = 1'b0;
          wr_resp_pending[mon_tok] = 1'b0;
          wr_tok_acc_cyc[mon_tok] = cyc;
          wr_seq_ctr = wr_seq_ctr + 1;
          wr_tok_seq[mon_tok] = wr_seq_ctr;
          wr_count[mon_sid] = wr_count[mon_sid] + 1;
          wr_total = wr_total + 1;
        end
      end

      // Accepted slave write data.
      if (s_wvalid && s_wready)
        wexp_q.push_back({s_wlast, s_wstrb, s_wdata});

      // Forwarded master read address.
      if (m_arvalid && m_arready) begin
        mon_tok = m_araddr[7:0];

        if (!rd_active[mon_tok]) begin
          fail("D4", "master read address has no accepted slave transaction");
        end else if (rd_mst_seen[mon_tok]) begin
          fail("D4", "one slave read produced more than one master read");
        end else begin
          if (m_araddr !== rd_tok_addr[mon_tok])
            fail("E1", "read address was modified");
          if (m_arlen !== rd_tok_len[mon_tok])
            fail("E1", "read length was modified");

          rd_mst_seen[mon_tok] = 1'b1;
          rd_tok_mid[mon_tok] = m_arid;
          mon_sid = rd_tok_sid[mon_tok];

          mon_collision = 0;
          for (mon_k = 1; mon_k < 256; mon_k = mon_k + 1) begin
            if ((mon_k != mon_tok) &&
                rd_active[mon_k] &&
                rd_mst_seen[mon_k] &&
                (rd_tok_mid[mon_k] == m_arid) &&
                (rd_tok_sid[mon_k] != mon_sid))
              mon_collision = 1;
          end

          if (mon_collision != 0) begin
            fail("D1", "co-outstanding read identifiers share a master identifier");
            fail("D2", "read master identifier reused before retirement");
          end
        end
      end

      // Forwarded master write address.
      if (m_awvalid && m_awready) begin
        mon_tok = m_awaddr[7:0];

        if (!wr_active[mon_tok]) begin
          fail("D4", "master write address has no accepted slave transaction");
        end else if (wr_mst_seen[mon_tok]) begin
          fail("D4", "one slave write produced more than one master write");
        end else begin
          if (m_awaddr !== wr_tok_addr[mon_tok])
            fail("E1", "write address was modified");
          if (m_awlen !== wr_tok_len[mon_tok])
            fail("E1", "write length was modified");

          wr_mst_seen[mon_tok] = 1'b1;
          wr_tok_mid[mon_tok] = m_awid;
          mon_sid = wr_tok_sid[mon_tok];

          mon_collision = 0;
          for (mon_k = 1; mon_k < 256; mon_k = mon_k + 1) begin
            if ((mon_k != mon_tok) &&
                wr_active[mon_k] &&
                wr_mst_seen[mon_k] &&
                (wr_tok_mid[mon_k] == m_awid) &&
                (wr_tok_sid[mon_k] != mon_sid))
              mon_collision = 1;
          end

          if (mon_collision != 0) begin
            fail("D1", "co-outstanding write identifiers share a master identifier");
            fail("D2", "write master identifier reused before retirement");
          end
        end
      end

      // Forwarded master write data.
      if (m_wvalid && m_wready) begin
        if (wexp_q.size() == 0) begin
          fail("E1", "unexpected or extra master write data beat (B3)");
        end else begin
          mon_wbits = wexp_q.pop_front();
          if ({m_wlast, m_wstrb, m_wdata} !== mon_wbits)
            fail("E1", "write data payload/order was modified (B3)");
        end
      end
    end
  end

  always @(negedge clk) begin
    if (!rst_n && reset_seen) begin
      if (((s_bvalid === 1'b1) || (s_rvalid === 1'b1)) &&
          !f1_reset_reported) begin
        fail("F1", "response valid presented while reset is active");
        f1_reset_reported = 1'b1;
      end
    end else if (rst_n) begin
      f1_reset_reported = 1'b0;
    end
  end

  task automatic test_read_boundary;
    integer t0;
    integer t1;
    integer t2;
    integer t3;
    integer t4;
    integer te;
    integer ta;
    integer tb;
    integer tc;
    integer td;
    bit acc;
    integer waited;
    begin : body
      bfm_reset(3);

      // A single outstanding transaction makes identifier restoration exact.
      alloc_tok(t0);
      try_ar(4'h3, t0, 8'd0, ACC_BUDGET, acc);
      if (!acc) begin
        fail("A3", "single read was not accepted after reset");
        bfm_reset(2);
        disable body;
      end
      complete_read(t0);

      alloc_tok(t1);
      alloc_tok(t2);
      alloc_tok(t3);
      alloc_tok(t4);
      alloc_tok(te);
      alloc_tok(ta);
      alloc_tok(tb);

      try_ar(4'h1, t1, 8'd0, ACC_BUDGET, acc);
      if (!acc) begin
        fail("A3", "first read identifier was not accepted");
        bfm_reset(2);
        disable body;
      end
      try_ar(4'h2, t2, 8'd0, ACC_BUDGET, acc);
      if (!acc) begin
        fail("A3", "second read identifier was not accepted");
        bfm_reset(2);
        disable body;
      end
      try_ar(4'h3, t3, 8'd0, ACC_BUDGET, acc);
      if (!acc) begin
        fail("A3", "third read identifier was not accepted");
        bfm_reset(2);
        disable body;
      end

      // At MAX_UNIQ_IDS-1 a new identifier must be accepted.
      try_ar(4'h4, t4, 8'd0, ACC_BUDGET, acc);
      if (!acc) begin
        fail("A3", "read request at MAX_UNIQ_IDS-1 was not accepted");
        bfm_reset(2);
        disable body;
      end

      // At MAX_UNIQ_IDS a new identifier must not be accepted.
      try_ar(4'h5, tb, 8'd0, BLOCK_WAIT, acc);
      if (acc) begin
        fail("A3", "new read identifier accepted with full table");
        bfm_reset(2);
        disable body;
      end

      // An already-present identifier is not blocked by the table bound.
      try_ar(4'h2, te, 8'd0, ACC_BUDGET, acc);
      if (!acc) begin
        fail("A3", "existing read identifier blocked by full table");
        bfm_reset(2);
        disable body;
      end

      try_ar(4'h5, tb, 8'd0, BLOCK_WAIT, acc);
      if (acc) begin
        fail("A3", "new read identifier accepted after existing-ID fill");
        bfm_reset(2);
        disable body;
      end

      // Retire id1 and offer id6 continuously across the retiring edge.
      wait_rd_master(t1);
      fork
        bfm_ar(4'h6, rd_addr(ta), 8'd0, A4_BUDGET, acc, waited);
        begin
          repeat (2) @(posedge clk);
          xfer_rbeat(t1, 0);
        end
      join
      wait_rd_done(t1);

      if (!acc) begin
        fail("A4", "new read identifier not accepted after retirement");
      end else if (rd_tok_acc_cyc[ta] < rd_retire_cyc[4'h1]) begin
        fail("A3", "new read identifier accepted before retirement");
      end else if ((rd_tok_acc_cyc[ta] - rd_retire_cyc[4'h1]) > 2) begin
        fail("A4", "read table entry not reusable within two cycles");
      end

      // Response order between different identifiers is deliberately free.
      complete_read(t4);
      complete_read(t3);
      if (acc)
        complete_read(ta);
      complete_read(t2);
      complete_read(te);
      expect_idle();

      // Two same-ID reads: responses must retain address acceptance order.
      alloc_tok(tb);
      alloc_tok(tc);
      try_ar(4'h8, tb, 8'd0, ACC_BUDGET, acc);
      if (!acc) begin
        fail("A3", "first same-ID read was not accepted");
        bfm_reset(2);
        disable body;
      end
      try_ar(4'h8, tc, 8'd0, ACC_BUDGET, acc);
      if (!acc) begin
        fail("A5", "second same-ID read was not accepted");
        bfm_reset(2);
        disable body;
      end
      wait_rd_master(tb);
      wait_rd_master(tc);
      if (!rd_mst_seen[tb] || !rd_mst_seen[tc]) begin
        bfm_reset(2);
        disable body;
      end
      xfer_rbeat(tb, 0);
      xfer_rbeat(tc, 0);
      wait_rd_done(tb);
      wait_rd_done(tc);
      expect_idle();

      // Multi-beat read and a different-ID response returned first.
      alloc_tok(td);
      alloc_tok(t0);
      try_ar(4'h9, td, 8'd3, ACC_BUDGET, acc);
      if (!acc) begin
        fail("A3", "multi-beat read was not accepted");
        bfm_reset(2);
        disable body;
      end
      try_ar(4'ha, t0, 8'd0, ACC_BUDGET, acc);
      if (!acc) begin
        fail("A3", "different-ID read was not accepted");
        bfm_reset(2);
        disable body;
      end
      wait_rd_master(td);
      wait_rd_master(t0);
      complete_read(t0);
      complete_read(td);
      expect_idle();
    end
  endtask

  task automatic test_read_depth;
    integer d1;
    integer d2;
    integer d3;
    bit acc;
    begin : body
      bfm_reset(3);
      alloc_tok(d1);
      alloc_tok(d2);
      alloc_tok(d3);

      try_ar(4'h7, d1, 8'd0, ACC_BUDGET, acc);
      if (!acc) begin
        fail("A5", "first depth-test read was not accepted");
        bfm_reset(2);
        disable body;
      end
      try_ar(4'h7, d2, 8'd0, ACC_BUDGET, acc);
      if (!acc) begin
        fail("A5", "second same-ID read was not accepted");
        bfm_reset(2);
        disable body;
      end

      try_ar(4'h7, d3, 8'd0, BLOCK_WAIT, acc);
      if (acc) begin
        fail("A5", "third same-ID read accepted at depth limit");
        bfm_reset(2);
        disable body;
      end

      complete_read(d1);

      try_ar(4'h7, d3, 8'd0, ACC_BUDGET, acc);
      if (!acc) begin
        fail("A5", "same-ID read not accepted after one completion");
        bfm_reset(2);
        disable body;
      end

      complete_read(d2);
      complete_read(d3);
      expect_idle();
    end
  endtask

  task automatic test_write_boundary;
    integer w0;
    integer w1;
    integer w2;
    integer w3;
    integer w4;
    integer we;
    integer wa;
    integer wb;
    integer wm1;
    integer wm2;
    integer b;
    bit acc;
    integer waited;
    begin : body
      bfm_reset(3);

      alloc_tok(w0);
      try_aw(4'h3, w0, 8'd0, ACC_BUDGET, acc);
      if (!acc) begin
        fail("A3", "single write was not accepted after reset");
        bfm_reset(2);
        disable body;
      end
      bfm_w(wdata_func(w0, 0), wstrb_func(w0, 0), 1'b1);
      complete_write(w0);
      expect_idle();

      alloc_tok(w1);
      alloc_tok(w2);
      alloc_tok(w3);
      alloc_tok(w4);
      alloc_tok(we);
      alloc_tok(wa);
      alloc_tok(wb);

      try_aw(4'h1, w1, 8'd0, ACC_BUDGET, acc);
      if (!acc) begin
        fail("A3", "first write identifier was not accepted");
        bfm_reset(2);
        disable body;
      end
      bfm_w(wdata_func(w1, 0), wstrb_func(w1, 0), 1'b1);

      try_aw(4'h2, w2, 8'd0, ACC_BUDGET, acc);
      if (!acc) begin
        fail("A3", "second write identifier was not accepted");
        bfm_reset(2);
        disable body;
      end
      bfm_w(wdata_func(w2, 0), wstrb_func(w2, 0), 1'b1);

      try_aw(4'h3, w3, 8'd0, ACC_BUDGET, acc);
      if (!acc) begin
        fail("A3", "third write identifier was not accepted");
        bfm_reset(2);
        disable body;
      end
      bfm_w(wdata_func(w3, 0), wstrb_func(w3, 0), 1'b1);

      try_aw(4'h4, w4, 8'd0, ACC_BUDGET, acc);
      if (!acc) begin
        fail("A3", "write request at MAX_UNIQ_IDS-1 was not accepted");
        bfm_reset(2);
        disable body;
      end
      bfm_w(wdata_func(w4, 0), wstrb_func(w4, 0), 1'b1);

      try_aw(4'h5, wb, 8'd0, BLOCK_WAIT, acc);
      if (acc) begin
        fail("A3", "new write identifier accepted with full table");
        bfm_reset(2);
        disable body;
      end

      try_aw(4'h2, we, 8'd0, ACC_BUDGET, acc);
      if (!acc) begin
        fail("A3", "existing write identifier blocked by full table");
        bfm_reset(2);
        disable body;
      end
      bfm_w(wdata_func(we, 0), wstrb_func(we, 0), 1'b1);

      try_aw(4'h5, wb, 8'd0, BLOCK_WAIT, acc);
      if (acc) begin
        fail("A3", "new write identifier accepted after existing-ID fill");
        bfm_reset(2);
        disable body;
      end

      wait_wqueue_empty();

      // Retire id1 and offer id6 continuously across the retiring edge.
      wait_wr_master(w1);
      fork
        bfm_aw(4'h6, wr_addr(wa), 8'd0, A4_BUDGET, acc, waited);
        begin
          repeat (2) @(posedge clk);
          xfer_bbeat(w1);
        end
      join
      wait_wr_done(w1);

      if (!acc) begin
        fail("A4", "new write identifier not accepted after retirement");
      end else if (wr_tok_acc_cyc[wa] < wr_retire_cyc[4'h1]) begin
        fail("A3", "new write identifier accepted before retirement");
      end else if ((wr_tok_acc_cyc[wa] - wr_retire_cyc[4'h1]) > 2) begin
        fail("A4", "write table entry not reusable within two cycles");
      end

      if (acc)
        bfm_w(wdata_func(wa, 0), wstrb_func(wa, 0), 1'b1);

      wait_wqueue_empty();

      complete_write(w4);
      complete_write(w3);
      if (acc)
        complete_write(wa);
      complete_write(w2);
      complete_write(we);
      expect_idle();

      // Both addresses are accepted before any write data.  Beats must follow
      // slave address order and must not be interleaved.
      alloc_tok(wm1);
      alloc_tok(wm2);

      try_aw(4'hb, wm1, 8'd2, ACC_BUDGET, acc);
      if (!acc) begin
        fail("A3", "first multi-beat write address was not accepted");
        bfm_reset(2);
        disable body;
      end
      try_aw(4'hc, wm2, 8'd1, ACC_BUDGET, acc);
      if (!acc) begin
        fail("A3", "second multi-beat write address was not accepted");
        bfm_reset(2);
        disable body;
      end

      for (b = 0; b < 3; b = b + 1)
        bfm_w(wdata_func(wm1, b), wstrb_func(wm1, b), (b == 2));
      for (b = 0; b < 2; b = b + 1)
        bfm_w(wdata_func(wm2, b), wstrb_func(wm2, b), (b == 1));

      wait_wqueue_empty();
      complete_write(wm2);
      complete_write(wm1);
      expect_idle();
    end
  endtask

  task automatic test_write_depth;
    integer e1;
    integer e2;
    integer e3;
    bit acc;
    begin : body
      bfm_reset(3);
      alloc_tok(e1);
      alloc_tok(e2);
      alloc_tok(e3);

      try_aw(4'h8, e1, 8'd0, ACC_BUDGET, acc);
      if (!acc) begin
        fail("A5", "first depth-test write was not accepted");
        bfm_reset(2);
        disable body;
      end
      bfm_w(wdata_func(e1, 0), wstrb_func(e1, 0), 1'b1);

      try_aw(4'h8, e2, 8'd0, ACC_BUDGET, acc);
      if (!acc) begin
        fail("A5", "second same-ID write was not accepted");
        bfm_reset(2);
        disable body;
      end
      bfm_w(wdata_func(e2, 0), wstrb_func(e2, 0), 1'b1);

      try_aw(4'h8, e3, 8'd0, BLOCK_WAIT, acc);
      if (acc) begin
        fail("A5", "third same-ID write accepted at depth limit");
        bfm_reset(2);
        disable body;
      end

      wait_wqueue_empty();
      complete_write(e1);

      try_aw(4'h8, e3, 8'd0, ACC_BUDGET, acc);
      if (!acc) begin
        fail("A5", "same-ID write not accepted after one completion");
        bfm_reset(2);
        disable body;
      end
      bfm_w(wdata_func(e3, 0), wstrb_func(e3, 0), 1'b1);

      wait_wqueue_empty();
      complete_write(e2);
      complete_write(e3);
      expect_idle();
    end
  endtask

  task automatic check_capacity_after_reset;
    integer r0;
    integer r1;
    integer r2;
    integer r3;
    integer w0;
    integer w1;
    integer w2;
    integer w3;
    integer tmp;
    bit acc;
    begin : body
      alloc_tok(r0);
      alloc_tok(r1);
      alloc_tok(r2);
      alloc_tok(r3);
      alloc_tok(w0);
      alloc_tok(w1);
      alloc_tok(w2);
      alloc_tok(w3);
      alloc_tok(tmp);

      try_ar(4'h1, r0, 8'd0, ACC_BUDGET, acc);
      if (!acc) begin
        fail("A3", "read table is not empty after reset (first entry)");
        bfm_reset(2);
        disable body;
      end
      try_ar(4'h2, r1, 8'd0, ACC_BUDGET, acc);
      if (!acc) begin
        fail("A3", "read table is not empty after reset (second entry)");
        bfm_reset(2);
        disable body;
      end
      try_ar(4'h3, r2, 8'd0, ACC_BUDGET, acc);
      if (!acc) begin
        fail("A3", "read table is not empty after reset (third entry)");
        bfm_reset(2);
        disable body;
      end
      try_ar(4'h4, r3, 8'd0, ACC_BUDGET, acc);
      if (!acc) begin
        fail("A3", "read table did not provide four entries after reset");
        bfm_reset(2);
        disable body;
      end

      try_ar(4'hf, tmp, 8'd0, BLOCK_WAIT, acc);
      if (acc) begin
        fail("A3", "read table accepted a fifth identifier after reset");
        bfm_reset(2);
        disable body;
      end

      // Reads and writes are counted separately, even if storage is shared.
      try_aw(4'h1, w0, 8'd0, ACC_BUDGET, acc);
      if (!acc) begin
        fail("A3", "write side blocked by read-side occupancy");
        bfm_reset(2);
        disable body;
      end
      bfm_w(wdata_func(w0, 0), wstrb_func(w0, 0), 1'b1);

      try_aw(4'h2, w1, 8'd0, ACC_BUDGET, acc);
      if (!acc) begin
        fail("A3", "write side blocked by read-side occupancy");
        bfm_reset(2);
        disable body;
      end
      bfm_w(wdata_func(w1, 0), wstrb_func(w1, 0), 1'b1);

      try_aw(4'h3, w2, 8'd0, ACC_BUDGET, acc);
      if (!acc) begin
        fail("A3", "write side blocked by read-side occupancy");
        bfm_reset(2);
        disable body;
      end
      bfm_w(wdata_func(w2, 0), wstrb_func(w2, 0), 1'b1);

      try_aw(4'h4, w3, 8'd0, ACC_BUDGET, acc);
      if (!acc) begin
        fail("A3", "write table did not provide four entries after reset");
        bfm_reset(2);
        disable body;
      end
      bfm_w(wdata_func(w3, 0), wstrb_func(w3, 0), 1'b1);

      try_aw(4'hf, tmp, 8'd0, BLOCK_WAIT, acc);
      if (acc) begin
        fail("A3", "write table accepted a fifth identifier after reset");
        bfm_reset(2);
        disable body;
      end

      wait_wqueue_empty();

      complete_write(w0);
      complete_write(w1);
      complete_write(w2);
      complete_write(w3);
      complete_read(r0);
      complete_read(r1);
      complete_read(r2);
      complete_read(r3);
      expect_idle();
    end
  endtask

  task automatic test_reset;
    integer tr;
    integer tw;
    integer midr;
    integer midw;
    integer i;
    bit acc;
    begin : body
      bfm_reset(3);

      // Leave one read and one write outstanding across reset.
      alloc_tok(tr);
      alloc_tok(tw);

      try_ar(4'h5, tr, 8'd0, ACC_BUDGET, acc);
      if (!acc) begin
        fail("A3", "could not create pre-reset read");
        bfm_reset(2);
        disable body;
      end
      try_aw(4'h6, tw, 8'd0, ACC_BUDGET, acc);
      if (!acc) begin
        fail("A3", "could not create pre-reset write");
        bfm_reset(2);
        disable body;
      end
      bfm_w(wdata_func(tw, 0), wstrb_func(tw, 0), 1'b1);

      wait_rd_master(tr);
      wait_wr_master(tw);
      wait_wqueue_empty();

      midr = rd_tok_mid[tr];
      midw = wr_tok_mid[tw];

      bfm_reset(4);

      // Responses for pre-reset transactions must be ignored.
      f1_watch_resp = 1'b1;
      inject_r_raw(midr, exp_rdata(tr, 0), 1'b1);
      inject_b_raw(midw);
      repeat (10) @(negedge clk);
      f1_watch_resp = 1'b0;

      // Offer handshakes while reset is low.  ready is deliberately not
      // checked: either value is permitted, and accepted items are discarded.
      f1_watch_resp = 1'b1;
      fork
        bfm_reset(6);
        begin
          @(negedge clk);
          s_arid = 4'ha;
          s_araddr = rd_addr(8'he0);
          s_arlen = 8'd0;
          s_arvalid = 1'b1;
          s_awid = 4'hc;
          s_awaddr = wr_addr(8'he1);
          s_awlen = 8'd0;
          s_awvalid = 1'b1;
          s_wdata = 32'h1234_5678;
          s_wstrb = 4'hf;
          s_wlast = 1'b1;
          s_wvalid = 1'b1;
          repeat (3) @(posedge clk);
          @(negedge clk);
          s_arvalid = 1'b0;
          s_awvalid = 1'b0;
          s_wvalid = 1'b0;
        end
      join

      repeat (10) @(negedge clk);

      // Probe every possible master identifier.  A correct design has no
      // outstanding transaction and must not emit a slave response.
      for (i = 0; i < MST_IDS; i = i + 1) begin
        inject_r_raw(i, 32'hDEAD_0000 + i, 1'b1);
        inject_b_raw(i);
      end

      repeat (10) @(negedge clk);
      f1_watch_resp = 1'b0;

      // This starts immediately after reset release, so it also checks that
      // the table is empty and that read/write capacities are independent.
      check_capacity_after_reset();
    end
  endtask

  initial begin : main_block
    cyc = 0;
    errors = 0;
    token_next = 0;
    f1_watch_resp = 1'b0;
    reset_seen = 1'b0;
    f1_reset_reported = 1'b0;

    s_awid = '0;
    s_awaddr = '0;
    s_awlen = '0;
    s_awvalid = 1'b0;

    s_wdata = '0;
    s_wstrb = '0;
    s_wlast = 1'b0;
    s_wvalid = 1'b0;

    s_bready = 1'b1;

    s_arid = '0;
    s_araddr = '0;
    s_arlen = '0;
    s_arvalid = 1'b0;

    s_rready = 1'b1;

    m_awready = 1'b1;
    m_wready = 1'b1;
    m_arready = 1'b1;

    m_bid = '0;
    m_bresp = '0;
    m_bvalid = 1'b0;

    m_rid = '0;
    m_rdata = '0;
    m_rresp = '0;
    m_rlast = 1'b0;
    m_rvalid = 1'b0;

    test_read_boundary();
    test_read_depth();
    test_write_boundary();
    test_write_depth();
    test_reset();

    repeat (10) @(negedge clk);

    if (errors == 0)
      $display("RESULT: PASS");
    else
      $display("RESULT: FAIL");
    $finish;
  end

  initial begin
    #4_000_000;
    $display("FAIL G1: watchdog expired without forward progress");
    $display("RESULT: FAIL");
    $finish;
  end

endmodule
