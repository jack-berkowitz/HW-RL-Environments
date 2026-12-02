module atop_filter_tb;

  // ---------------------------------------------------------------------------
  // PROVIDED PLUMBING -- clock, reset, DUT connection, and basic AXI drivers.
  // The downstream response model is extended with programmable resp/user and
  // with a manual response injector for reset pass-through testing.
  // ---------------------------------------------------------------------------

  logic clk = 1'b0;
  always #5 clk = ~clk;

  int bfm_cycle = 0;
  always @(posedge clk) if (rst_n) bfm_cycle <= bfm_cycle + 1;

  logic rst_n = 1'b0;

  task automatic bfm_reset(input int cycles = 5);
    @(negedge clk);
    rst_n = 1'b0;
    repeat (cycles) @(posedge clk);
    @(negedge clk);
    rst_n = 1'b1;
  endtask

  logic [3:0]  s_awid;
  logic [31:0] s_awaddr;
  logic [7:0]  s_awlen;
  logic [2:0]  s_awsize;
  logic [1:0]  s_awburst;
  logic        s_awlock;
  logic [3:0]  s_awcache;
  logic [2:0]  s_awprot;
  logic [3:0]  s_awqos;
  logic [3:0]  s_awregion;
  logic [5:0]  s_awatop;
  logic        s_awuser;
  logic        s_awvalid;
  logic        s_awready;
  logic [31:0] s_wdata;
  logic [3:0]  s_wstrb;
  logic        s_wlast;
  logic        s_wuser;
  logic        s_wvalid;
  logic        s_wready;
  logic [3:0]  s_bid;
  logic [1:0]  s_bresp;
  logic        s_buser;
  logic        s_bvalid;
  logic        s_bready;
  logic [3:0]  s_arid;
  logic [31:0] s_araddr;
  logic [7:0]  s_arlen;
  logic [2:0]  s_arsize;
  logic [1:0]  s_arburst;
  logic        s_arlock;
  logic [3:0]  s_arcache;
  logic [2:0]  s_arprot;
  logic [3:0]  s_arqos;
  logic [3:0]  s_arregion;
  logic        s_aruser;
  logic        s_arvalid;
  logic        s_arready;
  logic [3:0]  s_rid;
  logic [31:0] s_rdata;
  logic [1:0]  s_rresp;
  logic        s_rlast;
  logic        s_ruser;
  logic        s_rvalid;
  logic        s_rready;
  logic [3:0]  m_awid;
  logic [31:0] m_awaddr;
  logic [7:0]  m_awlen;
  logic [2:0]  m_awsize;
  logic [1:0]  m_awburst;
  logic        m_awlock;
  logic [3:0]  m_awcache;
  logic [2:0]  m_awprot;
  logic [3:0]  m_awqos;
  logic [3:0]  m_awregion;
  logic [5:0]  m_awatop;
  logic        m_awuser;
  logic        m_awvalid;
  logic        m_awready;
  logic [31:0] m_wdata;
  logic [3:0]  m_wstrb;
  logic        m_wlast;
  logic        m_wuser;
  logic        m_wvalid;
  logic        m_wready;
  logic [3:0]  m_bid;
  logic [1:0]  m_bresp;
  logic        m_buser;
  logic        m_bvalid;
  logic        m_bready;
  logic [3:0]  m_arid;
  logic [31:0] m_araddr;
  logic [7:0]  m_arlen;
  logic [2:0]  m_arsize;
  logic [1:0]  m_arburst;
  logic        m_arlock;
  logic [3:0]  m_arcache;
  logic [2:0]  m_arprot;
  logic [3:0]  m_arqos;
  logic [3:0]  m_arregion;
  logic        m_aruser;
  logic        m_arvalid;
  logic        m_arready;
  logic [3:0]  m_rid;
  logic [31:0] m_rdata;
  logic [1:0]  m_rresp;
  logic        m_rlast;
  logic        m_ruser;
  logic        m_rvalid;
  logic        m_rready;

  atop_filter #(.ID_W(4), .ADDR_W(32), .DATA_W(32), .USER_W(1)) dut (
    .clk_i(clk),
    .rst_ni(rst_n),
    .s_awid_i(s_awid),
    .s_awaddr_i(s_awaddr),
    .s_awlen_i(s_awlen),
    .s_awsize_i(s_awsize),
    .s_awburst_i(s_awburst),
    .s_awlock_i(s_awlock),
    .s_awcache_i(s_awcache),
    .s_awprot_i(s_awprot),
    .s_awqos_i(s_awqos),
    .s_awregion_i(s_awregion),
    .s_awatop_i(s_awatop),
    .s_awuser_i(s_awuser),
    .s_awvalid_i(s_awvalid),
    .s_awready_o(s_awready),
    .s_wdata_i(s_wdata),
    .s_wstrb_i(s_wstrb),
    .s_wlast_i(s_wlast),
    .s_wuser_i(s_wuser),
    .s_wvalid_i(s_wvalid),
    .s_wready_o(s_wready),
    .s_bid_o(s_bid),
    .s_bresp_o(s_bresp),
    .s_buser_o(s_buser),
    .s_bvalid_o(s_bvalid),
    .s_bready_i(s_bready),
    .s_arid_i(s_arid),
    .s_araddr_i(s_araddr),
    .s_arlen_i(s_arlen),
    .s_arsize_i(s_arsize),
    .s_arburst_i(s_arburst),
    .s_arlock_i(s_arlock),
    .s_arcache_i(s_arcache),
    .s_arprot_i(s_arprot),
    .s_arqos_i(s_arqos),
    .s_arregion_i(s_arregion),
    .s_aruser_i(s_aruser),
    .s_arvalid_i(s_arvalid),
    .s_arready_o(s_arready),
    .s_rid_o(s_rid),
    .s_rdata_o(s_rdata),
    .s_rresp_o(s_rresp),
    .s_rlast_o(s_rlast),
    .s_ruser_o(s_ruser),
    .s_rvalid_o(s_rvalid),
    .s_rready_i(s_rready),
    .m_awid_o(m_awid),
    .m_awaddr_o(m_awaddr),
    .m_awlen_o(m_awlen),
    .m_awsize_o(m_awsize),
    .m_awburst_o(m_awburst),
    .m_awlock_o(m_awlock),
    .m_awcache_o(m_awcache),
    .m_awprot_o(m_awprot),
    .m_awqos_o(m_awqos),
    .m_awregion_o(m_awregion),
    .m_awatop_o(m_awatop),
    .m_awuser_o(m_awuser),
    .m_awvalid_o(m_awvalid),
    .m_awready_i(m_awready),
    .m_wdata_o(m_wdata),
    .m_wstrb_o(m_wstrb),
    .m_wlast_o(m_wlast),
    .m_wuser_o(m_wuser),
    .m_wvalid_o(m_wvalid),
    .m_wready_i(m_wready),
    .m_bid_i(m_bid),
    .m_bresp_i(m_bresp),
    .m_buser_i(m_buser),
    .m_bvalid_i(m_bvalid),
    .m_bready_o(m_bready),
    .m_arid_o(m_arid),
    .m_araddr_o(m_araddr),
    .m_arlen_o(m_arlen),
    .m_arsize_o(m_arsize),
    .m_arburst_o(m_arburst),
    .m_arlock_o(m_arlock),
    .m_arcache_o(m_arcache),
    .m_arprot_o(m_arprot),
    .m_arqos_o(m_arqos),
    .m_arregion_o(m_arregion),
    .m_aruser_o(m_aruser),
    .m_arvalid_o(m_arvalid),
    .m_arready_i(m_arready),
    .m_rid_i(m_rid),
    .m_rdata_i(m_rdata),
    .m_rresp_i(m_rresp),
    .m_rlast_i(m_rlast),
    .m_ruser_i(m_ruser),
    .m_rvalid_i(m_rvalid),
    .m_rready_o(m_rready)
  );

  // ---- upstream drivers -----------------------------------------------------

  task automatic bfm_aw(input logic [3:0] id, input logic [31:0] addr,
                        input logic [7:0] len, input logic [5:0] atop,
                        input int timeout, output bit accepted);
    int t;
    begin
      @(negedge clk);
      s_awid = id; s_awaddr = addr; s_awlen = len; s_awatop = atop;
      s_awsize = 3'd2; s_awburst = 2'd1; s_awlock = 1'b0; s_awcache = 4'd0;
      s_awprot = 3'd0; s_awqos = 4'd0; s_awregion = 4'd0; s_awuser = 1'b0;
      s_awvalid = 1'b1;
      accepted = 1'b0;
      for (t = 0; t < timeout; t++) begin
        @(posedge clk);
        if (s_awready) begin accepted = 1'b1; break; end
      end
      @(negedge clk) s_awvalid = 1'b0;
    end
  endtask

  task automatic bfm_aw_full(
      input logic [3:0] id, input logic [31:0] addr, input logic [7:0] len,
      input logic [2:0] size, input logic [1:0] burst, input logic lock,
      input logic [3:0] cache, input logic [2:0] prot, input logic [3:0] qos,
      input logic [3:0] region, input logic [5:0] atop, input logic user,
      input int timeout, output bit accepted);
    int t;
    begin
      @(negedge clk);
      s_awid = id; s_awaddr = addr; s_awlen = len; s_awsize = size;
      s_awburst = burst; s_awlock = lock; s_awcache = cache; s_awprot = prot;
      s_awqos = qos; s_awregion = region; s_awatop = atop; s_awuser = user;
      s_awvalid = 1'b1;
      accepted = 1'b0;
      for (t = 0; t < timeout; t++) begin
        @(posedge clk);
        if (s_awready) begin accepted = 1'b1; break; end
      end
      @(negedge clk) s_awvalid = 1'b0;
    end
  endtask

  task automatic bfm_w(input logic [31:0] data, input logic [3:0] strb,
                       input bit last, input int timeout, output bit accepted);
    int t;
    begin
      @(negedge clk);
      s_wdata = data; s_wstrb = strb; s_wlast = last; s_wuser = 1'b0;
      s_wvalid = 1'b1;
      accepted = 1'b0;
      for (t = 0; t < timeout; t++) begin
        @(posedge clk);
        if (s_wready) begin accepted = 1'b1; break; end
      end
      @(negedge clk) s_wvalid = 1'b0;
    end
  endtask

  // Offers beats on consecutive cycles whenever ready permits.
  task automatic bfm_w_burst(input int beats, input logic [31:0] base_data,
                             input logic [3:0] base_strb, input int timeout,
                             output bit accepted);
    integer i;
    integer t;
    bit beat_ok;
    begin
      @(negedge clk);
      s_wvalid = 1'b1;
      accepted = 1'b0;
      i = 0;
      beat_ok = 1'b1;
      while ((i < beats) && beat_ok) begin
        s_wdata = base_data + i;
        s_wstrb = base_strb ^ i[3:0];
        s_wlast = (i == beats-1);
        s_wuser = i[0];
        beat_ok = 1'b0;
        for (t = 0; t < timeout; t++) begin
          @(posedge clk);
          if (s_wready) begin beat_ok = 1'b1; break; end
        end
        if (beat_ok) begin
          i = i + 1;
          if (i < beats) @(negedge clk);
        end
      end
      if (i == beats) accepted = 1'b1;
      @(negedge clk);
      s_wvalid = 1'b0;
      s_wlast = 1'b0;
    end
  endtask

  task automatic bfm_ar(input logic [3:0] id, input logic [31:0] addr,
                        input logic [7:0] len, input int timeout,
                        output bit accepted);
    int t;
    begin
      @(negedge clk);
      s_arid = id; s_araddr = addr; s_arlen = len;
      s_arsize = 3'd2; s_arburst = 2'd1; s_arlock = 1'b0; s_arcache = 4'd0;
      s_arprot = 3'd0; s_arqos = 4'd0; s_arregion = 4'd0; s_aruser = 1'b0;
      s_arvalid = 1'b1;
      accepted = 1'b0;
      for (t = 0; t < timeout; t++) begin
        @(posedge clk);
        if (s_arready) begin accepted = 1'b1; break; end
      end
      @(negedge clk) s_arvalid = 1'b0;
    end
  endtask

  task automatic bfm_ar_full(
      input logic [3:0] id, input logic [31:0] addr, input logic [7:0] len,
      input logic [2:0] size, input logic [1:0] burst, input logic lock,
      input logic [3:0] cache, input logic [2:0] prot, input logic [3:0] qos,
      input logic [3:0] region, input logic user,
      input int timeout, output bit accepted);
    int t;
    begin
      @(negedge clk);
      s_arid = id; s_araddr = addr; s_arlen = len; s_arsize = size;
      s_arburst = burst; s_arlock = lock; s_arcache = cache; s_arprot = prot;
      s_arqos = qos; s_arregion = region; s_aruser = user;
      s_arvalid = 1'b1;
      accepted = 1'b0;
      for (t = 0; t < timeout; t++) begin
        @(posedge clk);
        if (s_arready) begin accepted = 1'b1; break; end
      end
      @(negedge clk) s_arvalid = 1'b0;
    end
  endtask

  task automatic bfm_b_ready(input bit v);
    @(negedge clk); s_bready = v;
  endtask

  task automatic bfm_r_ready(input bit v);
    @(negedge clk); s_rready = v;
  endtask

  // ---- downstream subordinate model ----------------------------------------

  int bfm_b_lag = 0;
  task automatic bfm_dn_b_lag(input int cycles);
    bfm_b_lag = cycles;
  endtask

  logic bfm_dn_awready = 1'b1;
  logic bfm_dn_wready  = 1'b1;
  assign m_awready = bfm_dn_awready;
  assign m_wready  = bfm_dn_wready;
  assign m_arready = 1'b1;

  logic [1:0] bfm_bresp_cfg = 2'b00;
  logic       bfm_buser_cfg = 1'b0;
  logic [1:0] bfm_rresp_cfg = 2'b00;
  logic       bfm_ruser_cfg = 1'b0;

  logic        bfm_resp_inj_en = 1'b0;
  logic        bfm_inj_bvalid = 1'b0;
  logic [3:0]  bfm_inj_bid = 4'd0;
  logic [1:0]  bfm_inj_bresp = 2'd0;
  logic        bfm_inj_buser = 1'b0;
  logic        bfm_inj_rvalid = 1'b0;
  logic [3:0]  bfm_inj_rid = 4'd0;
  logic [31:0] bfm_inj_rdata = 32'd0;
  logic [1:0]  bfm_inj_rresp = 2'd0;
  logic        bfm_inj_rlast = 1'b0;
  logic        bfm_inj_ruser = 1'b0;

  int bfm_bq_id [$], bfm_bq_t [$], bfm_rq_id [$], bfm_rq_n [$];

  always @(posedge clk) begin
    if (!rst_n) begin
      bfm_bq_id.delete(); bfm_bq_t.delete(); bfm_rq_id.delete(); bfm_rq_n.delete();
    end else begin
      if (m_awvalid && m_awready) begin
        bfm_bq_id.push_back(int'(m_awid));
        bfm_bq_t.push_back(bfm_cycle + bfm_b_lag);
      end
      if (m_arvalid && m_arready) begin
        bfm_rq_id.push_back(int'(m_arid));
        bfm_rq_n.push_back(int'(m_arlen) + 1);
      end
      if (m_bvalid && m_bready) begin
        void'(bfm_bq_id.pop_front());
        void'(bfm_bq_t.pop_front());
      end
      if (m_rvalid && m_rready) begin
        if (bfm_rq_n[0] <= 1) begin
          void'(bfm_rq_id.pop_front());
          void'(bfm_rq_n.pop_front());
        end else begin
          bfm_rq_n[0] = bfm_rq_n[0] - 1;
        end
      end
    end
  end

  always_comb begin
    if (bfm_resp_inj_en) begin
      m_bvalid = bfm_inj_bvalid;
      m_bid    = bfm_inj_bid;
      m_bresp  = bfm_inj_bresp;
      m_buser  = bfm_inj_buser;
      m_rvalid = bfm_inj_rvalid;
      m_rid    = bfm_inj_rid;
      m_rdata  = bfm_inj_rdata;
      m_rresp  = bfm_inj_rresp;
      m_rlast  = bfm_inj_rlast;
      m_ruser  = bfm_inj_ruser;
    end else begin
      m_bvalid = (bfm_bq_id.size() > 0) && (bfm_cycle >= bfm_bq_t[0]);
      m_bid    = 4'(bfm_bq_id.size() ? bfm_bq_id[0] : 0);
      m_bresp  = bfm_bresp_cfg;
      m_buser  = bfm_buser_cfg;
      m_rvalid = (bfm_rq_id.size() > 0);
      m_rid    = 4'(bfm_rq_id.size() ? bfm_rq_id[0] : 0);
      m_rdata  = 32'hFEED_0000 + 32'(bfm_rq_n.size() ? bfm_rq_n[0] : 0);
      m_rresp  = bfm_rresp_cfg;
      m_ruser  = bfm_ruser_cfg;
      m_rlast  = (bfm_rq_id.size() > 0) && (bfm_rq_n[0] <= 1);
    end
  end

  initial begin
    s_awvalid = 1'b0; s_wvalid = 1'b0; s_arvalid = 1'b0;
    s_bready  = 1'b1; s_rready = 1'b1;
    s_awid = '0; s_awaddr = '0; s_awlen = '0; s_awsize = 3'd2;
    s_awburst = 2'd1; s_awlock = 1'b0; s_awcache = '0; s_awprot = '0;
    s_awqos = '0; s_awregion = '0; s_awatop = '0; s_awuser = 1'b0;
    s_wdata = '0; s_wstrb = 4'hF; s_wlast = 1'b0; s_wuser = 1'b0;
    s_arid = '0; s_araddr = '0; s_arlen = '0; s_arsize = 3'd2;
    s_arburst = 2'd1; s_arlock = 1'b0; s_arcache = '0; s_arprot = '0;
    s_arqos = '0; s_arregion = '0; s_aruser = 1'b0;
  end

  // ---------------------------------------------------------------------------
  // Scoreboard and checking
  // ---------------------------------------------------------------------------

  typedef struct packed {
    logic [3:0]  id;
    logic [31:0] addr;
    logic [7:0]  len;
    logic [2:0]  size;
    logic [1:0]  burst;
    logic        lock;
    logic [3:0]  cache;
    logic [2:0]  prot;
    logic [3:0]  qos;
    logic [3:0]  region;
    logic [5:0]  atop;
    logic        user;
  } aw_t;

  typedef struct packed {
    logic [31:0] data;
    logic [3:0]  strb;
    logic        last;
    logic        user;
  } w_t;

  typedef struct packed {
    logic [3:0]  id;
    logic [31:0] addr;
    logic [7:0]  len;
    logic [2:0]  size;
    logic [1:0]  burst;
    logic        lock;
    logic [3:0]  cache;
    logic [2:0]  prot;
    logic [3:0]  qos;
    logic [3:0]  region;
    logic        user;
  } ar_t;

  typedef struct packed {
    logic [3:0] id;
    logic [7:0] len;
    logic       c2;
    logic       wlast_seen;
    integer     wlast_cycle;
    integer     b_count;
    integer     r_count;
    integer     done_cycle;
  } filt_t;

  typedef struct packed {
    logic   is_atomic;
    integer filt_idx;
  } route_t;

  aw_t    exp_aw_q [$];
  w_t     exp_w_q  [$];
  ar_t    exp_ar_q [$];
  filt_t  filt_q   [$];
  route_t route_q  [$];

  logic failed = 1'b0;
  integer fail_count = 0;

  logic mon_enable = 1'b0;
  logic mon_direct_b = 1'b0;
  logic mon_direct_r = 1'b0;
  logic mon_manuf = 1'b0;
  logic mon_quiet_b = 1'b0;
  logic mon_quiet_r = 1'b0;
  logic mon_forbid_fwd = 1'b0;

  integer debt = 0;
  integer aw_fwd_count = 0;
  integer w_fwd_count = 0;
  integer ar_fwd_count = 0;
  integer direct_b_count = 0;
  integer direct_r_count = 0;

  task automatic fail(input string clause, input string msg);
    begin
      if (fail_count < 60)
        $display("FAIL [%s] cycle %0d: %s", clause, bfm_cycle, msg);
      fail_count = fail_count + 1;
      failed = 1'b1;
    end
  endtask

  function automatic integer find_b_idx(input logic [3:0] id);
    integer j;
    begin
      find_b_idx = -1;
      for (j = 0; j < filt_q.size(); j = j + 1) begin
        if ((find_b_idx < 0) && (filt_q[j].id == id) &&
            (filt_q[j].b_count < 1))
          find_b_idx = j;
      end
    end
  endfunction

  function automatic integer find_r_idx(input logic [3:0] id);
    integer j;
    begin
      find_r_idx = -1;
      for (j = 0; j < filt_q.size(); j = j + 1) begin
        if ((find_r_idx < 0) && filt_q[j].c2 &&
            (filt_q[j].id == id) &&
            (filt_q[j].r_count <= filt_q[j].len))
          find_r_idx = j;
      end
    end
  endfunction

  aw_t    aw_tmp;
  aw_t    aw_cmp;
  w_t     w_tmp;
  w_t     w_cmp;
  ar_t    ar_tmp;
  ar_t    ar_cmp;
  filt_t  f_mon;
  route_t route_tmp;
  route_t route_cur;
  integer bi;
  integer ri;
  logic   exp_last_tmp;

  logic        prev_aw_stall = 1'b0;
  logic        prev_w_stall = 1'b0;
  logic        prev_ar_stall = 1'b0;
  logic        prev_b_stall = 1'b0;
  logic        prev_r_stall = 1'b0;
  logic [71:0] prev_aw_payload = '0;
  logic [37:0] prev_w_payload = '0;
  logic [65:0] prev_ar_payload = '0;
  logic [6:0]  prev_b_payload = '0;
  logic [39:0] prev_r_payload = '0;

  always @(posedge clk) begin
    if (!rst_n) begin
      exp_aw_q.delete();
      exp_w_q.delete();
      exp_ar_q.delete();
      filt_q.delete();
      route_q.delete();
      debt = 0;
      aw_fwd_count = 0;
      w_fwd_count = 0;
      ar_fwd_count = 0;
      direct_b_count = 0;
      direct_r_count = 0;
      prev_aw_stall = 1'b0;
      prev_w_stall = 1'b0;
      prev_ar_stall = 1'b0;
      prev_b_stall = 1'b0;
      prev_r_stall = 1'b0;
    end else if (mon_enable) begin

      // X3: valid must remain asserted with stable payload until ready.
      if (prev_aw_stall) begin
        if (m_awvalid !== 1'b1)
          fail("X3", "m_awvalid dropped before m_awready");
        else if ({m_awid, m_awaddr, m_awlen, m_awsize, m_awburst, m_awlock,
                  m_awcache, m_awprot, m_awqos, m_awregion, m_awatop, m_awuser}
                 !== prev_aw_payload)
          fail("X3", "m_aw payload changed while stalled");
      end
      if (prev_w_stall) begin
        if (m_wvalid !== 1'b1)
          fail("X3", "m_wvalid dropped before m_wready");
        else if ({m_wdata, m_wstrb, m_wlast, m_wuser} !== prev_w_payload)
          fail("X3", "m_w payload changed while stalled");
      end
      if (prev_ar_stall) begin
        if (m_arvalid !== 1'b1)
          fail("X3", "m_arvalid dropped before m_arready");
        else if ({m_arid, m_araddr, m_arlen, m_arsize, m_arburst, m_arlock,
                  m_arcache, m_arprot, m_arqos, m_arregion, m_aruser}
                 !== prev_ar_payload)
          fail("X3", "m_ar payload changed while stalled");
      end
      if (prev_b_stall) begin
        if (s_bvalid !== 1'b1)
          fail("X3", "s_bvalid dropped before s_bready");
        else if ({s_bid, s_bresp, s_buser} !== prev_b_payload)
          fail("X3", "s_b payload changed while stalled");
      end
      if (prev_r_stall) begin
        if (s_rvalid !== 1'b1)
          fail("X3", "s_rvalid dropped before s_rready");
        else if ({s_rid, s_rdata, s_rresp, s_rlast, s_ruser} !== prev_r_payload)
          fail("X3", "s_r payload changed while stalled");
      end

      // F1: an atomic AW never appears downstream, and awatop is always zero
      // on a valid downstream AW.
      if ((m_awvalid === 1'b1) && (m_awatop !== 6'b000000))
        fail("F1", "m_awatop nonzero while m_awvalid is asserted");

      if (mon_forbid_fwd) begin
        if (m_awvalid === 1'b1)
          fail("F1", "an AW was forwarded during an atomic-only test");
        if (m_wvalid === 1'b1)
          fail("F2", "a W beat was forwarded during an atomic-only test");
      end

      // Upstream AW: build the non-atomic pass-through expectation and the
      // filtered-write response expectation.
      if ((s_awvalid === 1'b1) && (s_awready === 1'b1)) begin
        if (s_awatop[5:4] == 2'b00) begin
          aw_tmp.id = s_awid;
          aw_tmp.addr = s_awaddr;
          aw_tmp.len = s_awlen;
          aw_tmp.size = s_awsize;
          aw_tmp.burst = s_awburst;
          aw_tmp.lock = s_awlock;
          aw_tmp.cache = s_awcache;
          aw_tmp.prot = s_awprot;
          aw_tmp.qos = s_awqos;
          aw_tmp.region = s_awregion;
          aw_tmp.atop = s_awatop;
          aw_tmp.user = s_awuser;
          exp_aw_q.push_back(aw_tmp);
          route_tmp.is_atomic = 1'b0;
          route_tmp.filt_idx = -1;
          route_q.push_back(route_tmp);
        end else begin
          f_mon.id = s_awid;
          f_mon.len = s_awlen;
          f_mon.c2 = s_awatop[5];
          f_mon.wlast_seen = 1'b0;
          f_mon.wlast_cycle = 0;
          f_mon.b_count = 0;
          f_mon.r_count = 0;
          f_mon.done_cycle = -1;
          filt_q.push_back(f_mon);
          route_tmp.is_atomic = 1'b1;
          route_tmp.filt_idx = filt_q.size() - 1;
          route_q.push_back(route_tmp);
        end
      end

      // Upstream W: route beats according to the oldest AW not yet completed.
      if ((s_wvalid === 1'b1) && (s_wready === 1'b1)) begin
        if (route_q.size() == 0) begin
          fail("P2/F2", "W handshake with no corresponding AW");
        end else begin
          route_cur = route_q[0];
          if (route_cur.is_atomic) begin
            if (s_wlast === 1'b1) begin
              if ((route_cur.filt_idx >= 0) &&
                  (route_cur.filt_idx < filt_q.size())) begin
                f_mon = filt_q[route_cur.filt_idx];
                f_mon.wlast_seen = 1'b1;
                f_mon.wlast_cycle = bfm_cycle;
                filt_q[route_cur.filt_idx] = f_mon;
              end
              void'(route_q.pop_front());
            end
          end else begin
            w_tmp.data = s_wdata;
            w_tmp.strb = s_wstrb;
            w_tmp.last = s_wlast;
            w_tmp.user = s_wuser;
            exp_w_q.push_back(w_tmp);
            if (s_wlast === 1'b1)
              void'(route_q.pop_front());
          end
        end
      end

      // Upstream AR expectation.
      if ((s_arvalid === 1'b1) && (s_arready === 1'b1)) begin
        ar_tmp.id = s_arid;
        ar_tmp.addr = s_araddr;
        ar_tmp.len = s_arlen;
        ar_tmp.size = s_arsize;
        ar_tmp.burst = s_arburst;
        ar_tmp.lock = s_arlock;
        ar_tmp.cache = s_arcache;
        ar_tmp.prot = s_arprot;
        ar_tmp.qos = s_arqos;
        ar_tmp.region = s_arregion;
        ar_tmp.user = s_aruser;
        exp_ar_q.push_back(ar_tmp);
      end

      // Downstream AW pass-through.
      if ((m_awvalid === 1'b1) && (m_awready === 1'b1)) begin
        aw_fwd_count = aw_fwd_count + 1;
        if (exp_aw_q.size() == 0) begin
          fail("P1/F1", "unexpected downstream AW handshake");
        end else begin
          aw_cmp = exp_aw_q[0];
          if ({m_awid, m_awaddr, m_awlen, m_awsize, m_awburst, m_awlock,
               m_awcache, m_awprot, m_awqos, m_awregion, m_awuser} !==
              {aw_cmp.id, aw_cmp.addr, aw_cmp.len, aw_cmp.size, aw_cmp.burst,
               aw_cmp.lock, aw_cmp.cache, aw_cmp.prot, aw_cmp.qos,
               aw_cmp.region, aw_cmp.user})
            fail("P1", "non-atomic AW field modified");
          void'(exp_aw_q.pop_front());
        end
      end

      // Downstream W pass-through.
      if ((m_wvalid === 1'b1) && (m_wready === 1'b1)) begin
        if (m_wlast === 1'b1)
          w_fwd_count = w_fwd_count + 1;
        if (exp_w_q.size() == 0) begin
          fail("P2/F2", "unexpected downstream W handshake");
        end else begin
          w_cmp = exp_w_q[0];
          if ({m_wdata, m_wstrb, m_wlast, m_wuser} !==
              {w_cmp.data, w_cmp.strb, w_cmp.last, w_cmp.user})
            fail("P2", "forwarded W beat modified or reordered");
          void'(exp_w_q.pop_front());
        end
      end

      // Downstream AR pass-through.
      if ((m_arvalid === 1'b1) && (m_arready === 1'b1)) begin
        ar_fwd_count = ar_fwd_count + 1;
        if (exp_ar_q.size() == 0) begin
          fail("P3", "unexpected downstream AR handshake");
        end else begin
          ar_cmp = exp_ar_q[0];
          if ({m_arid, m_araddr, m_arlen, m_arsize, m_arburst, m_arlock,
               m_arcache, m_arprot, m_arqos, m_arregion, m_aruser} !==
              {ar_cmp.id, ar_cmp.addr, ar_cmp.len, ar_cmp.size, ar_cmp.burst,
               ar_cmp.lock, ar_cmp.cache, ar_cmp.prot, ar_cmp.qos,
               ar_cmp.region, ar_cmp.user})
            fail("P3", "AR field modified");
          void'(exp_ar_q.pop_front());
        end
      end

      // W1/W2: downstream write debt.
      case ({(m_awvalid === 1'b1) && (m_awready === 1'b1),
             (m_wvalid === 1'b1) && (m_wready === 1'b1) && (m_wlast === 1'b1)})
        2'b10: debt = debt + 1;
        2'b01: debt = debt - 1;
        default: debt = debt;
      endcase
      if (debt > 4)
        fail("W2", "downstream write debt exceeded MAX_WRITE_TXNS");

      // B response path.
      if (mon_direct_b) begin
        if (s_bvalid !== m_bvalid) begin
          fail("P4/X1", "s_bvalid does not follow m_bvalid");
        end else if ((m_bvalid === 1'b1) &&
                     ({s_bid, s_bresp, s_buser} !== {m_bid, m_bresp, m_buser})) begin
          fail("P4", "downstream B response modified");
        end
        if ((s_bvalid === 1'b1) && (s_bready === 1'b1))
          direct_b_count = direct_b_count + 1;
      end else if (mon_manuf) begin
        if (s_bvalid === 1'b1) begin
          bi = find_b_idx(s_bid);
          if (bi < 0) begin
            fail("F3", "unexpected manufactured B response or wrong s_bid");
          end else begin
            if (s_bresp !== 2'b10)
              fail("F3", "manufactured B response is not SLVERR");
            if (s_bready === 1'b1) begin
              f_mon = filt_q[bi];
              f_mon.b_count = f_mon.b_count + 1;
              if ((f_mon.done_cycle < 0) && (f_mon.b_count == 1) &&
                  (((!f_mon.c2) && (f_mon.r_count == 0)) ||
                   (f_mon.c2 && (f_mon.r_count == f_mon.len + 1))))
                f_mon.done_cycle = bfm_cycle;
              filt_q[bi] = f_mon;
            end
          end
        end
      end else if (mon_quiet_b && (s_bvalid === 1'b1)) begin
        fail("P4/F3", "unexpected B response");
      end

      // R response path.
      if (mon_direct_r) begin
        if (s_rvalid !== m_rvalid) begin
          fail("P3/X1", "s_rvalid does not follow m_rvalid");
        end else if ((m_rvalid === 1'b1) &&
                     ({s_rid, s_rdata, s_rresp, s_rlast, s_ruser} !==
                      {m_rid, m_rdata, m_rresp, m_rlast, m_ruser})) begin
          fail("P3", "downstream R beat modified");
        end
        if ((s_rvalid === 1'b1) && (s_rready === 1'b1))
          direct_r_count = direct_r_count + 1;
      end else if (mon_manuf) begin
        if (s_rvalid === 1'b1) begin
          ri = find_r_idx(s_rid);
          if (ri < 0) begin
            fail("F4/F5", "unexpected manufactured R beat or wrong s_rid");
          end else begin
            f_mon = filt_q[ri];
            if (s_rresp !== 2'b10)
              fail("F4", "manufactured R beat is not SLVERR");
            exp_last_tmp = (f_mon.r_count == f_mon.len);
            if (s_rlast !== exp_last_tmp)
              fail("F4", "s_rlast asserted on wrong manufactured beat");
            if (s_rready === 1'b1) begin
              f_mon.r_count = f_mon.r_count + 1;
              if ((f_mon.done_cycle < 0) && (f_mon.b_count == 1) &&
                  f_mon.c2 && (f_mon.r_count == f_mon.len + 1))
                f_mon.done_cycle = bfm_cycle;
              filt_q[ri] = f_mon;
            end
          end
        end
      end else if (mon_quiet_r && (s_rvalid === 1'b1)) begin
        fail("P3/F4/F5", "unexpected R response");
      end

      // Remember stalled payloads for X3.
      prev_aw_stall = (m_awvalid === 1'b1) && (m_awready !== 1'b1);
      if (m_awvalid === 1'b1)
        prev_aw_payload = {m_awid, m_awaddr, m_awlen, m_awsize, m_awburst,
                           m_awlock, m_awcache, m_awprot, m_awqos, m_awregion,
                           m_awatop, m_awuser};

      prev_w_stall = (m_wvalid === 1'b1) && (m_wready !== 1'b1);
      if (m_wvalid === 1'b1)
        prev_w_payload = {m_wdata, m_wstrb, m_wlast, m_wuser};

      prev_ar_stall = (m_arvalid === 1'b1) && (m_arready !== 1'b1);
      if (m_arvalid === 1'b1)
        prev_ar_payload = {m_arid, m_araddr, m_arlen, m_arsize, m_arburst,
                           m_arlock, m_arcache, m_arprot, m_arqos, m_arregion,
                           m_aruser};

      prev_b_stall = (s_bvalid === 1'b1) && (s_bready !== 1'b1);
      if (s_bvalid === 1'b1)
        prev_b_payload = {s_bid, s_bresp, s_buser};

      prev_r_stall = (s_rvalid === 1'b1) && (s_rready !== 1'b1);
      if (s_rvalid === 1'b1)
        prev_r_payload = {s_rid, s_rdata, s_rresp, s_rlast, s_ruser};
    end
  end

  // ---- bounded wait helpers -------------------------------------------------

  task automatic wait_direct_b_count(input int target, input int max_cycles,
                                     output bit ok);
    integer t;
    begin
      ok = 1'b0;
      for (t = 0; t < max_cycles; t++) begin
        if (direct_b_count >= target) begin ok = 1'b1; break; end
        @(negedge clk);
      end
      if (direct_b_count >= target) ok = 1'b1;
    end
  endtask

  task automatic wait_direct_r_count(input int target, input int max_cycles,
                                     output bit ok);
    integer t;
    begin
      ok = 1'b0;
      for (t = 0; t < max_cycles; t++) begin
        if (direct_r_count >= target) begin ok = 1'b1; break; end
        @(negedge clk);
      end
      if (direct_r_count >= target) ok = 1'b1;
    end
  endtask

  task automatic wait_ar_fwd_count(input int target, input int max_cycles,
                                   output bit ok);
    integer t;
    begin
      ok = 1'b0;
      for (t = 0; t < max_cycles; t++) begin
        if (ar_fwd_count >= target) begin ok = 1'b1; break; end
        @(negedge clk);
      end
      if (ar_fwd_count >= target) ok = 1'b1;
    end
  endtask

  task automatic wait_aw_fwd_count(input int target, input int max_cycles,
                                   output bit ok);
    integer t;
    begin
      ok = 1'b0;
      for (t = 0; t < max_cycles; t++) begin
        if (aw_fwd_count >= target) begin ok = 1'b1; break; end
        @(negedge clk);
      end
      if (aw_fwd_count >= target) ok = 1'b1;
    end
  endtask

  task automatic wait_debt_value(input int target, input int max_cycles,
                                 output bit ok);
    integer t;
    begin
      ok = 1'b0;
      for (t = 0; t < max_cycles; t++) begin
        if (debt == target) begin ok = 1'b1; break; end
        @(negedge clk);
      end
      if (debt == target) ok = 1'b1;
    end
  endtask

  task automatic wait_b_path_empty(input int max_cycles, output bit ok);
    integer t;
    begin
      ok = 1'b0;
      for (t = 0; t < max_cycles; t++) begin
        if ((bfm_bq_id.size() == 0) && (m_bvalid === 1'b0) &&
            (s_bvalid === 1'b0)) begin
          ok = 1'b1;
          break;
        end
        @(negedge clk);
      end
      if ((bfm_bq_id.size() == 0) && (m_bvalid === 1'b0) &&
          (s_bvalid === 1'b0))
        ok = 1'b1;
    end
  endtask

  task automatic wait_filt_done(input int idx, input bit check_latency,
                                input int max_cycles, output bit ok);
    filt_t f;
    integer t;
    begin
      ok = 1'b0;
      f = '0;
      if ((idx < 0) || (idx >= filt_q.size())) begin
        fail("F3/F4", "filtered write was never accepted");
      end else begin
        for (t = 0; t < max_cycles; t++) begin
          f = filt_q[idx];
          if (f.wlast_seen && (f.done_cycle >= 0)) begin
            ok = 1'b1;
            break;
          end
          if (check_latency && f.wlast_seen &&
              (bfm_cycle > f.wlast_cycle + 64)) begin
            ok = 1'b0;
            break;
          end
          @(negedge clk);
        end
        f = filt_q[idx];
        if (f.wlast_seen && (f.done_cycle >= 0))
          ok = 1'b1;
        if (!ok) begin
          fail("X4", $sformatf(
              "filtered id 0x%0h did not complete its responses", f.id));
        end else if (check_latency && f.wlast_seen &&
                     (f.done_cycle > f.wlast_cycle + 64)) begin
          fail("X4", $sformatf(
              "filtered id 0x%0h completed after the 64-cycle bound", f.id));
          ok = 1'b0;
        end
      end
    end
  endtask

  task automatic run_final_checks;
    integer j;
    filt_t f;
    begin
      if (exp_aw_q.size() != 0)
        fail("P1", "non-atomic AW accepted upstream but not forwarded");
      if (exp_w_q.size() != 0)
        fail("P2", "forwarded W beats remain unforwarded");
      if (exp_ar_q.size() != 0)
        fail("P3", "AR accepted upstream but not forwarded");
      if (route_q.size() != 0)
        fail("P2/F2", "write burst did not reach its WLAST");

      for (j = 0; j < filt_q.size(); j = j + 1) begin
        f = filt_q[j];
        if (!f.wlast_seen)
          fail("F2/X4", $sformatf("filtered id 0x%0h W burst not consumed",
                                  f.id));
        if (f.b_count != 1)
          fail("F3", $sformatf(
              "filtered id 0x%0h produced %0d B responses", f.id, f.b_count));
        if (f.c2) begin
          if (f.r_count != f.len + 1)
            fail("F4", $sformatf(
                "filtered id 0x%0h produced %0d of %0d R beats",
                f.id, f.r_count, f.len + 1));
        end else begin
          if (f.r_count != 0)
            fail("F5", $sformatf(
                "non-read atomic id 0x%0h produced R beats", f.id));
        end
        if (f.done_cycle < 0)
          fail("F3/F4/X4", $sformatf(
              "filtered id 0x%0h response set incomplete", f.id));
        else if (f.wlast_seen && (f.done_cycle > f.wlast_cycle + 64))
          fail("X4", $sformatf(
              "filtered id 0x%0h response set completed late", f.id));
      end
    end
  endtask

  // ---------------------------------------------------------------------------
  // Stimulus
  // ---------------------------------------------------------------------------

  integer test_i;
  integer test_idx;
  integer test_idx2;
  integer aw_before_fifth;
  bit acc;
  bit acc_w;
  bit test_ok;
  bit test_ok2;
  bit fifth_accepted;

  initial begin : tb_main

    // ---- X1: after clock edges with reset low, originated outputs are low.
    repeat (2) @(negedge clk);
    if ((m_awvalid !== 1'b0) || (m_wvalid !== 1'b0) ||
        (s_bvalid !== 1'b0) || (s_rvalid !== 1'b0))
      fail("X1", "unit originated traffic while reset was low");

    // ---- X1: B/R pass-through is not gated by reset.
    bfm_resp_inj_en = 1'b1;
    bfm_inj_bvalid = 1'b1;
    bfm_inj_bid = 4'h5;
    bfm_inj_bresp = 2'b01;
    bfm_inj_buser = 1'b1;
    bfm_inj_rvalid = 1'b1;
    bfm_inj_rid = 4'h6;
    bfm_inj_rdata = 32'hDEAD_BEEF;
    bfm_inj_rresp = 2'b11;
    bfm_inj_rlast = 1'b1;
    bfm_inj_ruser = 1'b1;
    @(negedge clk);
    if (s_bvalid !== 1'b1)
      fail("X1", "master B response was gated by reset");
    else if ({s_bid, s_bresp, s_buser} !== {4'h5, 2'b01, 1'b1})
      fail("P4/X1", "master B response modified during reset");
    if (s_rvalid !== 1'b1)
      fail("X1", "master R response was gated by reset");
    else if ({s_rid, s_rdata, s_rresp, s_rlast, s_ruser} !==
             {4'h6, 32'hDEAD_BEEF, 2'b11, 1'b1, 1'b1})
      fail("P3/X1", "master R response modified during reset");
    bfm_resp_inj_en = 1'b0;
    bfm_inj_bvalid = 1'b0;
    bfm_inj_rvalid = 1'b0;

    // Present requests while reset is low; X2 says they must be forgotten.
    s_awvalid = 1'b1;
    s_awid = 4'hF;
    s_awaddr = 32'hFFFF_FFFF;
    s_awlen = 8'd0;
    s_awatop = 6'b11_1111;
    s_wvalid = 1'b1;
    s_wdata = 32'hBAD0_BAD0;
    s_wstrb = 4'hF;
    s_wlast = 1'b1;
    repeat (2) @(negedge clk);
    if ((m_awvalid !== 1'b0) || (m_wvalid !== 1'b0))
      fail("X1", "request presented during reset reached master port");
    s_awvalid = 1'b0;
    s_wvalid = 1'b0;
    s_wlast = 1'b0;

    @(negedge clk);
    rst_n = 1'b1;

    // X2: nothing presented during reset may survive release.
    repeat (4) begin
      @(negedge clk);
      if ((m_awvalid !== 1'b0) || (m_wvalid !== 1'b0) ||
          (m_arvalid !== 1'b0) || (s_bvalid !== 1'b0) ||
          (s_rvalid !== 1'b0))
        fail("X2", "unit retained a transaction presented during reset");
    end

    mon_enable = 1'b1;
    mon_direct_b = 1'b0;
    mon_direct_r = 1'b0;
    mon_manuf = 1'b0;
    mon_quiet_b = 1'b1;
    mon_quiet_r = 1'b1;
    mon_forbid_fwd = 1'b0;

    // ---- P1/P2/P4: full non-atomic write, multi-beat W, nonzero resp/user.
    mon_direct_b = 1'b1;
    mon_quiet_b = 1'b0;
    mon_quiet_r = 1'b1;
    direct_b_count = 0;
    bfm_b_lag = 20;
    bfm_bresp_cfg = 2'b01;
    bfm_buser_cfg = 1'b1;

    bfm_dn_awready = 1'b0;
    fork
      bfm_aw_full(4'h3, 32'h1234_5678, 8'd2, 3'd2, 2'd1, 1'b1,
                  4'b1010, 3'b101, 4'b0110, 4'b1001, 6'b00_1111,
                  1'b1, 64, acc);
      begin
        repeat (5) @(negedge clk);
        bfm_dn_awready = 1'b1;
      end
    join
    if (!acc)
      fail("P1/X4", "non-atomic AW was not accepted");

    bfm_dn_wready = 1'b0;
    fork
      bfm_w_burst(3, 32'h1000_0000, 4'b0101, 64, acc_w);
      begin
        repeat (5) @(negedge clk);
        bfm_dn_wready = 1'b1;
      end
    join
    if (!acc_w)
      fail("P2/X4", "non-atomic W burst was not accepted");

    wait_direct_b_count(1, 100, test_ok);
    if (!test_ok)
      fail("P4/X4", "non-atomic B response did not return");
    repeat (3) @(negedge clk);
    bfm_bresp_cfg = 2'b00;
    bfm_buser_cfg = 1'b0;
    bfm_b_lag = 0;

    // ---- P3: full AR and multi-beat R pass-through with nonzero resp/user.
    mon_direct_b = 1'b0;
    mon_quiet_b = 1'b1;
    mon_direct_r = 1'b1;
    mon_quiet_r = 1'b0;
    direct_r_count = 0;
    ar_fwd_count = 0;
    bfm_rresp_cfg = 2'b10;
    bfm_ruser_cfg = 1'b1;

    bfm_ar_full(4'h5, 32'hFFFF_FFFF, 8'd2, 3'd2, 2'd1, 1'b1,
                4'b0111, 3'b011, 4'b1011, 4'b0101, 1'b1, 64, acc);
    if (!acc)
      fail("P3/X4", "AR was not accepted");
    wait_ar_fwd_count(1, 100, test_ok);
    if (!test_ok)
      fail("P3", "AR was not forwarded");
    wait_direct_r_count(3, 100, test_ok2);
    if (!test_ok2)
      fail("P3/X4", "not all R beats returned");
    repeat (3) @(negedge clk);
    bfm_rresp_cfg = 2'b00;
    bfm_ruser_cfg = 1'b0;

    // ---- F/C: atomic writes.
    mon_direct_b = 1'b0;
    mon_direct_r = 1'b0;
    mon_quiet_b = 1'b0;
    mon_quiet_r = 1'b0;
    mon_manuf = 1'b1;
    mon_forbid_fwd = 1'b1;

    // C2 false, single beat.
    test_idx = filt_q.size();
    bfm_aw(4'h8, 32'h0000_0000, 8'd0, 6'b01_0000, 64, acc);
    if (!acc)
      fail("X4", "atomic-without-read AW was not accepted");
    bfm_w(32'h8800_0000, 4'hF, 1'b1, 64, acc_w);
    if (!acc_w)
      fail("F2/X4", "atomic-without-read W beat was not consumed");
    wait_filt_done(test_idx, 1'b1, 80, test_ok);
    repeat (4) @(negedge clk);

    // C2 false, nonzero low opcode bits, three-beat W burst.
    test_idx = filt_q.size();
    bfm_aw(4'h9, 32'hFFFF_FFFF, 8'd2, 6'b01_1111, 64, acc);
    if (!acc)
      fail("X4", "multi-beat atomic-without-read AW was not accepted");
    bfm_w_burst(3, 32'h9900_0000, 4'b0011, 64, acc_w);
    if (!acc_w)
      fail("F2/X4", "multi-beat atomic-without-read W burst not consumed");
    wait_filt_done(test_idx, 1'b1, 80, test_ok);
    repeat (4) @(negedge clk);

    // Two read-owing atomic writes, with different IDs and lengths.  The
    // second follows the first without waiting for the first to drain.
    test_idx = filt_q.size();
    bfm_aw(4'hA, 32'h0000_0000, 8'd0, 6'b10_0000, 64, acc);
    if (!acc)
      fail("X4", "first read-owing atomic AW was not accepted");
    bfm_w(32'hAA00_0000, 4'hF, 1'b1, 64, acc_w);
    if (!acc_w)
      fail("F2/X4", "first read-owing atomic W beat not consumed");

    test_idx2 = filt_q.size();
    bfm_aw(4'hB, 32'hFFFF_FFFF, 8'd3, 6'b11_1111, 64, acc);
    if (!acc)
      fail("X4/L4", "second atomic AW was not accepted within the bound");
    bfm_w_burst(4, 32'hBB00_0000, 4'b1100, 64, acc_w);
    if (!acc_w)
      fail("F2/X4", "second read-owing atomic W burst not consumed");

    wait_filt_done(test_idx, 1'b1, 80, test_ok);
    wait_filt_done(test_idx2, 1'b1, 80, test_ok2);
    repeat (4) @(negedge clk);

    // L1/L2/X3: hold both response channels back, then release them.  No
    // ordering or data value is required; any asserted valid must be stable.
    bfm_b_ready(1'b0);
    bfm_r_ready(1'b0);
    test_idx = filt_q.size();
    bfm_aw(4'hC, 32'h1234_5678, 8'd1, 6'b10_0001, 64, acc);
    if (!acc)
      fail("X4", "backpressured atomic AW was not accepted");
    bfm_w_burst(2, 32'hCC00_0000, 4'b0110, 64, acc_w);
    if (!acc_w)
      fail("F2/X4", "backpressured atomic W burst not consumed");
    repeat (12) @(negedge clk);
    bfm_b_ready(1'b1);
    bfm_r_ready(1'b1);
    wait_filt_done(test_idx, 1'b0, 120, test_ok);
    repeat (4) @(negedge clk);

    mon_manuf = 1'b0;
    mon_forbid_fwd = 1'b0;

    // ---- W: build debt to four with no WLAST downstream, prove B does not
    // reduce it, then prove a completed W burst does.
    mon_direct_b = 1'b1;
    mon_quiet_b = 1'b0;
    mon_direct_r = 1'b0;
    mon_quiet_r = 1'b1;
    direct_b_count = 0;
    aw_fwd_count = 0;
    w_fwd_count = 0;
    bfm_b_lag = 0;
    bfm_bresp_cfg = 2'b00;
    bfm_buser_cfg = 1'b0;
    bfm_dn_awready = 1'b1;
    bfm_dn_wready = 1'b0;

    if (debt != 0)
      fail("W5", "filtered writes changed downstream write debt");

    for (test_i = 0; test_i < 4; test_i = test_i + 1) begin
      bfm_aw(4'h1 + test_i,
             (test_i == 0) ? 32'h0000_0000 : (32'h2000_0000 + test_i * 32'h1000),
             8'd0, 6'b00_0000, 64, acc);
      if (!acc)
        fail("W3/X4", "non-atomic AW stalled while debt was below four");
      wait_debt_value(test_i + 1, 80, test_ok);
      if (!test_ok)
        fail("W3/P1", "accepted non-atomic AW was not forwarded");
    end

    wait_b_path_empty(100, test_ok);
    if (!test_ok)
      fail("P4/X4", "B responses did not pass while W was held back");
    if (direct_b_count != 4)
      fail("P4", "not all four early B responses were returned");

    aw_before_fifth = aw_fwd_count;
    bfm_aw(4'h5, 32'h5555_0000, 8'd0, 6'b00_0000, 10, fifth_accepted);
    repeat (2) @(negedge clk);
    if (aw_fwd_count != aw_before_fifth)
      fail("W2/W4", "fifth AW forwarded while debt was four after B responses");
    if (debt != 4)
      fail("W2/W4", "B responses reduced the externally defined write debt");

    bfm_dn_wready = 1'b1;
    bfm_w(32'h5700_0000, 4'hF, 1'b1, 64, acc_w);
    if (!acc_w)
      fail("X4/P2", "WLAST completing the debt was not accepted");

    if (fifth_accepted) begin
      // A compliant implementation may have buffered the fifth AW.  It may
      // become visible on the very edge that retires the first WLAST.
      wait_aw_fwd_count(5, 100, test_ok);
      if (!test_ok)
        fail("W3/W4", "buffered fifth AW did not advance after WLAST");
      wait_debt_value(4, 80, test_ok2);
      if (!test_ok2)
        fail("W2/W4", "debt did not advance correctly after WLAST");
    end else begin
      wait_debt_value(3, 80, test_ok);
      if (!test_ok)
        fail("W4", "completed W burst did not reduce debt");
      bfm_aw(4'h5, 32'h5555_0000, 8'd0, 6'b00_0000, 64, acc);
      if (!acc)
        fail("W3/X4", "fifth AW not accepted after debt fell below four");
      wait_aw_fwd_count(5, 100, test_ok);
      if (!test_ok)
        fail("W3/P1", "fifth AW not forwarded after debt fell below four");
      wait_debt_value(4, 80, test_ok2);
      if (!test_ok2)
        fail("W2", "debt incorrect after forwarding fifth AW");
    end
    repeat (2) @(negedge clk);

    // ---- X1/X2: asynchronous reset in the middle of outstanding writes.
    mon_enable = 1'b0;
    @(negedge clk);
    rst_n = 1'b0;
    s_awvalid = 1'b0;
    s_wvalid = 1'b0;
    s_arvalid = 1'b0;
    bfm_dn_awready = 1'b1;
    bfm_dn_wready = 1'b1;
    repeat (2) @(negedge clk);
    if ((m_awvalid !== 1'b0) || (m_wvalid !== 1'b0) ||
        (s_bvalid !== 1'b0) || (s_rvalid !== 1'b0))
      fail("X1", "outputs did not go quiet after asynchronous reset");
    @(negedge clk);
    rst_n = 1'b1;
    repeat (4) begin
      @(negedge clk);
      if ((m_awvalid !== 1'b0) || (m_wvalid !== 1'b0) ||
          (m_arvalid !== 1'b0) || (s_bvalid !== 1'b0) ||
          (s_rvalid !== 1'b0))
        fail("X2", "state survived reset release");
    end

    // A final post-reset filtered write verifies that the unit recovers and
    // that no pre-reset response bookkeeping remains.
    mon_enable = 1'b1;
    mon_direct_b = 1'b0;
    mon_direct_r = 1'b0;
    mon_quiet_b = 1'b0;
    mon_quiet_r = 1'b0;
    mon_manuf = 1'b1;
    mon_forbid_fwd = 1'b1;

    test_idx = filt_q.size();
    bfm_aw(4'hE, 32'h1234_5678, 8'd1, 6'b11_0000, 64, acc);
    if (!acc)
      fail("X2/X4", "post-reset atomic AW was not accepted");
    bfm_w_burst(2, 32'hEE00_0000, 4'b1001, 64, acc_w);
    if (!acc_w)
      fail("X2/F2/X4", "post-reset atomic W burst was not consumed");
    wait_filt_done(test_idx, 1'b1, 80, test_ok);
    repeat (5) @(negedge clk);
    mon_forbid_fwd = 1'b0;

    run_final_checks();
    repeat (2) @(negedge clk);

    if (failed)
      $display("RESULT: FAIL");
    else
      $display("RESULT: PASS");
    $finish;
  end

  // Watchdog: always produces a verdict even if a design makes no progress.
  initial begin
    #4_000_000;
    $display("WATCHDOG: X4 no forward progress");
    $display("RESULT: FAIL");
    $finish;
  end

endmodule
