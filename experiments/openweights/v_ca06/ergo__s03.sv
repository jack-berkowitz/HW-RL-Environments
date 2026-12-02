`timescale 1ns/1ps

// The closing "id_width_conv" configuration in the prompt does not match the
// supplied port map.  This testbench therefore targets dw_downsizer in its
// pinned 64-bit -> 16-bit configuration, and uses the requested top name.
module id_width_conv_tb;

  localparam int unsigned ADDR_W     = 32;
  localparam int unsigned ID_W       = 4;
  localparam int unsigned SLV_DATA_W = 64;
  localparam int unsigned MST_DATA_W = 16;
  localparam int unsigned MAX_READS  = 4;

  localparam logic [1:0] BURST_FIXED = 2'b00;
  localparam logic [1:0] BURST_INCR  = 2'b01;
  localparam logic [1:0] BURST_WRAP  = 2'b10;

  localparam logic [1:0] RESP_OKAY   = 2'b00;
  localparam logic [1:0] RESP_SLVERR = 2'b10;
  localparam logic [1:0] RESP_DECERR = 2'b11;

  localparam int MAX_WAIT     = 2000;
  localparam int DRAIN_CYCLES = 30;
  localparam int NO_DN_CYCLES = 100;

  logic clk;
  logic rst_n;

  logic [ID_W-1:0]          s_awid;
  logic [ADDR_W-1:0]        s_awaddr;
  logic [7:0]               s_awlen;
  logic [2:0]               s_awsize;
  logic [1:0]               s_awburst;
  logic                     s_awvalid;
  logic                     s_awready;
  logic [SLV_DATA_W-1:0]    s_wdata;
  logic [SLV_DATA_W/8-1:0]  s_wstrb;
  logic                     s_wlast;
  logic                     s_wvalid;
  logic                     s_wready;
  logic [ID_W-1:0]          s_bid;
  logic [1:0]               s_bresp;
  logic                     s_bvalid;
  logic                     s_bready;
  logic [ID_W-1:0]          s_arid;
  logic [ADDR_W-1:0]        s_araddr;
  logic [7:0]               s_arlen;
  logic [2:0]               s_arsize;
  logic [1:0]               s_arburst;
  logic                     s_arvalid;
  logic                     s_arready;
  logic [ID_W-1:0]          s_rid;
  logic [SLV_DATA_W-1:0]    s_rdata;
  logic [1:0]               s_rresp;
  logic                     s_rlast;
  logic                     s_rvalid;
  logic                     s_rready;

  logic [ID_W-1:0]          m_awid;
  logic [ADDR_W-1:0]        m_awaddr;
  logic [7:0]               m_awlen;
  logic [2:0]               m_awsize;
  logic [1:0]               m_awburst;
  logic                     m_awvalid;
  logic                     m_awready;
  logic [MST_DATA_W-1:0]    m_wdata;
  logic [MST_DATA_W/8-1:0]  m_wstrb;
  logic                     m_wlast;
  logic                     m_wvalid;
  logic                     m_wready;
  logic [ID_W-1:0]          m_bid;
  logic [1:0]               m_bresp;
  logic                     m_bvalid;
  logic                     m_bready;
  logic [ID_W-1:0]          m_arid;
  logic [ADDR_W-1:0]        m_araddr;
  logic [7:0]               m_arlen;
  logic [2:0]               m_arsize;
  logic [1:0]               m_arburst;
  logic                     m_arvalid;
  logic                     m_arready;
  logic [ID_W-1:0]          m_rid;
  logic [MST_DATA_W-1:0]    m_rdata;
  logic [1:0]               m_rresp;
  logic                     m_rlast;
  logic                     m_rvalid;
  logic                     m_rready;

  int errors;
  bit finished;
  int reset_low_edges;
  bit f1_reported;

  // Downstream address observation: {id, addr, len, size, burst} = 49 bits.
  logic [48:0] dn_aw_q[$];
  logic [48:0] dn_ar_q[$];

  // Downstream write data observation: {data, strb, last} = 19 bits.
  logic [18:0] dn_w_q[$];

  // Upstream response observations.
  logic [5:0]  up_b_q[$];  // {id, resp}
  logic [70:0] up_r_q[$];  // {id, data, resp, last}

  logic [7:0]  wstrb_plan   [0:255];
  logic [63:0] up_wdata_exp [0:255];
  logic [7:0]  up_wstrb_exp [0:255];

  dw_downsizer #(
    .ADDR_W     (ADDR_W),
    .ID_W       (ID_W),
    .SLV_DATA_W (SLV_DATA_W),
    .MST_DATA_W (MST_DATA_W),
    .MAX_READS  (MAX_READS)
  ) dut (
    .clk_i      (clk),
    .rst_ni     (rst_n),

    .s_awid     (s_awid),
    .s_awaddr   (s_awaddr),
    .s_awlen    (s_awlen),
    .s_awsize   (s_awsize),
    .s_awburst  (s_awburst),
    .s_awvalid  (s_awvalid),
    .s_awready  (s_awready),
    .s_wdata    (s_wdata),
    .s_wstrb    (s_wstrb),
    .s_wlast    (s_wlast),
    .s_wvalid   (s_wvalid),
    .s_wready   (s_wready),
    .s_bid      (s_bid),
    .s_bresp    (s_bresp),
    .s_bvalid   (s_bvalid),
    .s_bready   (s_bready),
    .s_arid     (s_arid),
    .s_araddr   (s_araddr),
    .s_arlen    (s_arlen),
    .s_arsize   (s_arsize),
    .s_arburst  (s_arburst),
    .s_arvalid  (s_arvalid),
    .s_arready  (s_arready),
    .s_rid      (s_rid),
    .s_rdata    (s_rdata),
    .s_rresp    (s_rresp),
    .s_rlast    (s_rlast),
    .s_rvalid   (s_rvalid),
    .s_rready   (s_rready),

    .m_awid     (m_awid),
    .m_awaddr   (m_awaddr),
    .m_awlen    (m_awlen),
    .m_awsize   (m_awsize),
    .m_awburst  (m_awburst),
    .m_awvalid  (m_awvalid),
    .m_awready  (m_awready),
    .m_wdata    (m_wdata),
    .m_wstrb    (m_wstrb),
    .m_wlast    (m_wlast),
    .m_wvalid   (m_wvalid),
    .m_wready   (m_wready),
    .m_bid      (m_bid),
    .m_bresp    (m_bresp),
    .m_bvalid   (m_bvalid),
    .m_bready   (m_bready),
    .m_arid     (m_arid),
    .m_araddr   (m_araddr),
    .m_arlen    (m_arlen),
    .m_arsize   (m_arsize),
    .m_arburst  (m_arburst),
    .m_arvalid  (m_arvalid),
    .m_arready  (m_arready),
    .m_rid      (m_rid),
    .m_rdata    (m_rdata),
    .m_rresp    (m_rresp),
    .m_rlast    (m_rlast),
    .m_rvalid   (m_rvalid),
    .m_rready   (m_rready)
  );

  initial begin
    clk = 1'b0;
    forever #5 clk = ~clk;
  end

  initial begin
    #4_000_000;
    if (!finished) begin
      $display("FAIL A1: watchdog expired without forward progress");
      $display("RESULT: FAIL");
      finished = 1'b1;
    end
    $finish;
  end

  // -------------------------------------------------------------------------
  // Reference calculations
  // -------------------------------------------------------------------------

  function automatic logic [ADDR_W-1:0] aligned_addr(
    input logic [ADDR_W-1:0] addr,
    input logic [2:0]        size
  );
    logic [ADDR_W-1:0] mask;
    begin
      mask = (32'h0000_0001 << size) - 1;
      aligned_addr = addr & ~mask;
    end
  endfunction

  function automatic int total_bytes_f(
    input logic [ADDR_W-1:0] addr,
    input logic [2:0]        size,
    input logic [7:0]        len
  );
    int beat_bytes;
    int offset;
    begin
      beat_bytes = 1 << size;
      offset = addr & (beat_bytes - 1);
      total_bytes_f = (len + 1) * beat_bytes - offset;
    end
  endfunction

  function automatic logic [2:0] dsize_f(input logic [2:0] size);
    begin
      if (size > 1)
        dsize_f = 3'd1;
      else
        dsize_f = size;
    end
  endfunction

  function automatic int dlen_f(
    input logic [ADDR_W-1:0] addr,
    input logic [2:0]        size,
    input logic [7:0]        len
  );
    logic [2:0]        ds;
    logic [ADDR_W-1:0] last_addr;
    int                db;
    int                first_block;
    int                last_block;
    begin
      ds = dsize_f(size);
      db = 1 << ds;
      last_addr = addr + total_bytes_f(addr, size, len) - 1;
      first_block = aligned_addr(addr, ds);
      last_block  = aligned_addr(last_addr, ds);
      dlen_f = (last_block - first_block) / db;
    end
  endfunction

  function automatic logic [7:0] up_lane_mask_f(
    input logic [ADDR_W-1:0] addr,
    input logic [2:0]        size,
    input logic [7:0]        len,
    input int                beat_idx
  );
    int        bb;
    int        base;
    int        start_addr;
    int        end_addr;
    int        last_addr;
    int        a;
    logic [7:0] mask;
    begin
      bb = 1 << size;
      base = aligned_addr(addr, size) + beat_idx * bb;
      start_addr = base;
      if (addr > start_addr)
        start_addr = addr;
      end_addr = base + bb - 1;
      last_addr = addr + total_bytes_f(addr, size, len) - 1;
      if (end_addr > last_addr)
        end_addr = last_addr;

      mask = 8'h00;
      if (end_addr >= start_addr) begin
        for (a = start_addr; a <= end_addr; a = a + 1)
          mask[a % 8] = 1'b1;
      end
      up_lane_mask_f = mask;
    end
  endfunction

  function automatic int beat_lane_addr_f(
    input logic [ADDR_W-1:0] addr,
    input logic [2:0]        size,
    input int                beat_idx,
    input int                lane
  );
    int bb;
    int base;
    begin
      bb = 1 << size;
      base = aligned_addr(addr, size) + beat_idx * bb;
      beat_lane_addr_f = (base & 32'hffff_fff8) + lane;
    end
  endfunction

  function automatic logic [7:0] pattern_byte(
    input logic [ADDR_W-1:0] addr,
    input int                salt
  );
    logic [31:0] x;
    begin
      x = addr * 32'h0000_001d + salt * 32'h0000_0011 + 32'h0000_005a;
      pattern_byte = x[7:0] ^ x[15:8] ^ x[23:16] ^ x[31:24];
    end
  endfunction

  function automatic logic [3:0] aobs_id(input logic [48:0] o);
    aobs_id = o[48:45];
  endfunction

  function automatic logic [31:0] aobs_addr(input logic [48:0] o);
    aobs_addr = o[44:13];
  endfunction

  function automatic logic [7:0] aobs_len(input logic [48:0] o);
    aobs_len = o[12:5];
  endfunction

  function automatic logic [2:0] aobs_size(input logic [48:0] o);
    aobs_size = o[4:2];
  endfunction

  function automatic logic [1:0] aobs_burst(input logic [48:0] o);
    aobs_burst = o[1:0];
  endfunction

  function automatic logic [15:0] wobs_data(input logic [18:0] o);
    wobs_data = o[18:3];
  endfunction

  function automatic logic [1:0] wobs_strb(input logic [18:0] o);
    wobs_strb = o[2:1];
  endfunction

  function automatic logic wobs_last(input logic [18:0] o);
    wobs_last = o[0];
  endfunction

  function automatic logic [3:0] bobs_id(input logic [5:0] o);
    bobs_id = o[5:2];
  endfunction

  function automatic logic [1:0] bobs_resp(input logic [5:0] o);
    bobs_resp = o[1:0];
  endfunction

  function automatic logic [3:0] robs_id(input logic [70:0] o);
    robs_id = o[70:67];
  endfunction

  function automatic logic [63:0] robs_data(input logic [70:0] o);
    robs_data = o[66:3];
  endfunction

  function automatic logic [1:0] robs_resp(input logic [70:0] o);
    robs_resp = o[2:1];
  endfunction

  function automatic logic robs_last(input logic [70:0] o);
    robs_last = o[0];
  endfunction

  // -------------------------------------------------------------------------
  // Diagnostics and observation helpers
  // -------------------------------------------------------------------------

  task automatic note_fail(input string req, input string msg);
    begin
      errors = errors + 1;
      $display("FAIL %s: %s", req, msg);
    end
  endtask

  task automatic fatal(input string req, input string msg);
    begin
      if (!finished) begin
        $display("FAIL %s: %s", req, msg);
        $display("RESULT: FAIL");
        finished = 1'b1;
      end
      $finish;
    end
  endtask

  task automatic clear_obs;
    begin
      dn_aw_q.delete();
      dn_ar_q.delete();
      dn_w_q.delete();
      up_b_q.delete();
      up_r_q.delete();
    end
  endtask

  task automatic drain_cycles(input int cycles);
    begin
      repeat (cycles) @(negedge clk);
    end
  endtask

  task automatic check_empty_obs(
    input string dn_req,
    input string up_req,
    input string where_s
  );
    begin
      if (dn_aw_q.size() != 0)
        note_fail(dn_req, $sformatf("%s: unexpected downstream AW", where_s));
      if (dn_ar_q.size() != 0)
        note_fail(dn_req, $sformatf("%s: unexpected downstream AR", where_s));
      if (dn_w_q.size() != 0)
        note_fail(dn_req, $sformatf("%s: unexpected downstream W data", where_s));
      if (up_b_q.size() != 0)
        note_fail(up_req, $sformatf("%s: unexpected upstream B response", where_s));
      if (up_r_q.size() != 0)
        note_fail(up_req, $sformatf("%s: unexpected upstream R response", where_s));
    end
  endtask

  // -------------------------------------------------------------------------
  // Bus functional models.  All stimulus changes are made on falling edges.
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

  task automatic bfm_ar(
    input  logic [ID_W-1:0]   id,
    input  logic [ADDR_W-1:0] addr,
    input  logic [7:0]        len,
    input  logic [2:0]        size,
    input  logic [1:0]        burst,
    input  int                budget,
    output bit                accepted,
    output int                waited
  );
    begin
      accepted = 1'b0;
      waited = 0;
      @(negedge clk);
      s_arid = id;
      s_araddr = addr;
      s_arlen = len;
      s_arsize = size;
      s_arburst = burst;
      s_arvalid = 1'b1;
      while (waited < budget) begin
        @(posedge clk);
        if (s_arready === 1'b1) begin
          accepted = 1'b1;
          break;
        end
        waited = waited + 1;
      end
      @(negedge clk);
      s_arvalid = 1'b0;
    end
  endtask

  task automatic bfm_aw(
    input  logic [ID_W-1:0]   id,
    input  logic [ADDR_W-1:0] addr,
    input  logic [7:0]        len,
    input  logic [2:0]        size,
    input  logic [1:0]        burst,
    input  int                budget,
    output bit                accepted,
    output int                waited
  );
    begin
      accepted = 1'b0;
      waited = 0;
      @(negedge clk);
      s_awid = id;
      s_awaddr = addr;
      s_awlen = len;
      s_awsize = size;
      s_awburst = burst;
      s_awvalid = 1'b1;
      while (waited < budget) begin
        @(posedge clk);
        if (s_awready === 1'b1) begin
          accepted = 1'b1;
          break;
        end
        waited = waited + 1;
      end
      @(negedge clk);
      s_awvalid = 1'b0;
    end
  endtask

  task automatic bfm_w(
    input  logic [63:0] data,
    input  logic [7:0]  strb,
    input  logic        last,
    input  int          budget,
    output bit          accepted
  );
    int waited;
    begin
      accepted = 1'b0;
      waited = 0;
      @(negedge clk);
      s_wdata = data;
      s_wstrb = strb;
      s_wlast = last;
      s_wvalid = 1'b1;
      while (waited < budget) begin
        @(posedge clk);
        if (s_wready === 1'b1) begin
          accepted = 1'b1;
          break;
        end
        waited = waited + 1;
      end
      @(negedge clk);
      s_wvalid = 1'b0;
    end
  endtask

  task automatic send_dn_r(
    input logic [ID_W-1:0] id,
    input logic [15:0]     data,
    input logic [1:0]      resp,
    input logic            last
  );
    int waited;
    bit sent;
    begin
      sent = 1'b0;
      waited = 0;
      @(negedge clk);
      m_rid = id;
      m_rdata = data;
      m_rresp = resp;
      m_rlast = last;
      m_rvalid = 1'b1;
      while (waited < MAX_WAIT) begin
        @(posedge clk);
        if (m_rready === 1'b1) begin
          sent = 1'b1;
          break;
        end
        waited = waited + 1;
      end
      @(negedge clk);
      m_rvalid = 1'b0;
      if (!sent)
        fatal("D1", "downstream read response was not accepted");
    end
  endtask

  task automatic send_dn_b(
    input logic [ID_W-1:0] id,
    input logic [1:0]      resp
  );
    int waited;
    bit sent;
    begin
      sent = 1'b0;
      waited = 0;
      @(negedge clk);
      m_bid = id;
      m_bresp = resp;
      m_bvalid = 1'b1;
      while (waited < MAX_WAIT) begin
        @(posedge clk);
        if (m_bready === 1'b1) begin
          sent = 1'b1;
          break;
        end
        waited = waited + 1;
      end
      @(negedge clk);
      m_bvalid = 1'b0;
      if (!sent)
        fatal("E5", "downstream write response was not accepted");
    end
  endtask

  task automatic wait_dn_aw_one(input string req);
    int waited;
    begin
      waited = 0;
      while ((dn_aw_q.size() == 0) && (waited < MAX_WAIT)) begin
        @(negedge clk);
        waited = waited + 1;
      end
      if (dn_aw_q.size() == 0)
        fatal(req, "timeout waiting for downstream AW");
    end
  endtask

  task automatic wait_dn_ar_one(input string req);
    int waited;
    begin
      waited = 0;
      while ((dn_ar_q.size() == 0) && (waited < MAX_WAIT)) begin
        @(negedge clk);
        waited = waited + 1;
      end
      if (dn_ar_q.size() == 0)
        fatal(req, "timeout waiting for downstream AR");
    end
  endtask

  task automatic wait_dn_w_count(input int count, input string req);
    int waited;
    begin
      waited = 0;
      while ((dn_w_q.size() < count) && (waited < MAX_WAIT)) begin
        @(negedge clk);
        waited = waited + 1;
      end
      if (dn_w_q.size() < count)
        fatal(req, $sformatf("timeout waiting for %0d downstream W beats", count));
    end
  endtask

  task automatic wait_up_b_one(input string req);
    int waited;
    begin
      waited = 0;
      while ((up_b_q.size() == 0) && (waited < MAX_WAIT)) begin
        @(negedge clk);
        waited = waited + 1;
      end
      if (up_b_q.size() == 0)
        fatal(req, "timeout waiting for upstream B response");
    end
  endtask

  task automatic wait_up_r_one(input string req);
    int waited;
    begin
      waited = 0;
      while ((up_r_q.size() == 0) && (waited < MAX_WAIT)) begin
        @(negedge clk);
        waited = waited + 1;
      end
      if (up_r_q.size() == 0)
        fatal(req, "timeout waiting for upstream R response");
    end
  endtask

  // -------------------------------------------------------------------------
  // Reference beat construction and checking
  // -------------------------------------------------------------------------

  task automatic build_up_beat(
    input  logic [ADDR_W-1:0] addr,
    input  logic [2:0]        size,
    input  logic [7:0]        len,
    input  int                beat_idx,
    input  int                salt,
    output logic [63:0]       data,
    output logic [7:0]        mask
  );
    int lane;
    int a;
    begin
      data = 64'd0;
      mask = up_lane_mask_f(addr, size, len, beat_idx);
      for (lane = 0; lane < 8; lane = lane + 1) begin
        if (mask[lane]) begin
          a = beat_lane_addr_f(addr, size, beat_idx, lane);
          data[lane*8 +: 8] = pattern_byte(a, salt);
        end
      end
    end
  endtask

  task automatic build_dn_beat(
    input  logic [ADDR_W-1:0] addr,
    input  logic [2:0]        size,
    input  logic [7:0]        len,
    input  int                beat_idx,
    input  int                salt,
    output logic [15:0]       data
  );
    logic [2:0] ds;
    int         db;
    int         base;
    int         start_addr;
    int         end_addr;
    int         last_addr;
    int         a;
    int         lane;
    begin
      data = 16'd0;
      ds = dsize_f(size);
      db = 1 << ds;
      base = aligned_addr(addr, ds) + beat_idx * db;
      start_addr = base;
      if (addr > start_addr)
        start_addr = addr;
      end_addr = base + db - 1;
      last_addr = addr + total_bytes_f(addr, size, len) - 1;
      if (end_addr > last_addr)
        end_addr = last_addr;

      if (end_addr >= start_addr) begin
        for (a = start_addr; a <= end_addr; a = a + 1) begin
          lane = a % db;
          data[lane*8 +: 8] = pattern_byte(a, salt);
        end
      end
    end
  endtask

  task automatic build_write_plan(
    input logic [ADDR_W-1:0] addr,
    input logic [2:0]        size,
    input logic [7:0]        len,
    input int                salt
  );
    int         i;
    int         lane;
    int         a;
    logic [7:0] mask;
    logic [7:0] strb;
    logic [63:0] data;
    begin
      for (i = 0; i <= len; i = i + 1) begin
        mask = up_lane_mask_f(addr, size, len, i);
        strb = wstrb_plan[i] & mask;
        data = 64'd0;
        for (lane = 0; lane < 8; lane = lane + 1) begin
          if (mask[lane]) begin
            a = beat_lane_addr_f(addr, size, i, lane);
            data[lane*8 +: 8] = pattern_byte(a, salt);
          end
        end
        up_wstrb_exp[i] = strb;
        up_wdata_exp[i] = data;
      end
    end
  endtask

  task automatic check_addr_obs(
    input logic [48:0]       o,
    input logic [ID_W-1:0]   id,
    input logic [ADDR_W-1:0] addr,
    input logic [7:0]        len,
    input logic [2:0]        size,
    input string             ch
  );
    logic [2:0] ds;
    logic [7:0] exp_len;
    int         dl;
    begin
      ds = dsize_f(size);
      dl = dlen_f(addr, size, len);
      exp_len = dl[7:0];

      if (aobs_id(o) !== id)
        note_fail("A2", $sformatf("%s: id got %0h expected %0h",
                                  ch, aobs_id(o), id));
      if (aobs_addr(o) !== addr)
        note_fail("B3", $sformatf("%s: addr got %08h expected %08h",
                                  ch, aobs_addr(o), addr));
      if (aobs_size(o) !== ds)
        note_fail("B1", $sformatf("%s: size got %0d expected %0d",
                                  ch, aobs_size(o), ds));
      if (aobs_len(o) !== exp_len)
        note_fail("B2", $sformatf("%s: len got %0d expected %0d",
                                  ch, aobs_len(o), dl));
      if ((dl > 0) && (aobs_burst(o) !== BURST_INCR))
        note_fail("B4", $sformatf("%s: multi-beat burst got %0b expected INCR",
                                  ch, aobs_burst(o)));
    end
  endtask

  task automatic do_upstream_ar(
    input logic [ID_W-1:0]   id,
    input logic [ADDR_W-1:0] addr,
    input logic [7:0]        len,
    input logic [2:0]        size,
    input logic [1:0]        burst,
    input string             req
  );
    bit accepted;
    int waited;
    begin
      bfm_ar(id, addr, len, size, burst, MAX_WAIT, accepted, waited);
      if (!accepted)
        fatal(req, $sformatf("upstream read address id=%0h was not accepted", id));
    end
  endtask

  task automatic do_upstream_aw(
    input logic [ID_W-1:0]   id,
    input logic [ADDR_W-1:0] addr,
    input logic [7:0]        len,
    input logic [2:0]        size,
    input logic [1:0]        burst,
    input string             req
  );
    bit accepted;
    int waited;
    begin
      bfm_aw(id, addr, len, size, burst, MAX_WAIT, accepted, waited);
      if (!accepted)
        fatal(req, $sformatf("upstream write address id=%0h was not accepted", id));
    end
  endtask

  task automatic do_upstream_w_burst(
    input logic [7:0] len,
    input string      req
  );
    int   i;
    bit   accepted;
    logic is_last;
    begin
      for (i = 0; i <= len; i = i + 1) begin
        is_last = (i == len);
        bfm_w(up_wdata_exp[i], up_wstrb_exp[i], is_last, MAX_WAIT, accepted);
        if (!accepted)
          fatal(req, $sformatf("upstream W beat %0d was not accepted", i));
      end
    end
  endtask

  task automatic do_downstream_read(
    input logic [ID_W-1:0]   id,
    input logic [ADDR_W-1:0] addr,
    input logic [7:0]        len,
    input logic [2:0]        size,
    input logic [1:0]        burst,
    input int                salt,
    input int                err_beat,
    input logic [1:0]        err_resp
  );
    logic [48:0] o;
    logic [15:0] data;
    logic [1:0]  resp;
    logic        is_last;
    int          dl;
    int          j;
    begin
      wait_dn_ar_one("A2");
      o = dn_ar_q.pop_front();
      check_addr_obs(o, id, addr, len, size, "read");

      dl = dlen_f(addr, size, len);
      for (j = 0; j <= dl; j = j + 1) begin
        build_dn_beat(addr, size, len, j, salt, data);
        resp = RESP_OKAY;
        if (j == err_beat)
          resp = err_resp;
        is_last = (j == dl);
        send_dn_r(id, data, resp, is_last);
      end
    end
  endtask

  task automatic do_upstream_r_check(
    input logic [ID_W-1:0]   id,
    input logic [ADDR_W-1:0] addr,
    input logic [7:0]        len,
    input logic [2:0]        size,
    input int                salt,
    input int                err_beat,
    input logic [1:0]        err_resp,
    input int                first_err_up
  );
    logic [70:0] o;
    logic [63:0] exp_data;
    logic [63:0] got_data;
    logic [63:0] mask64;
    logic [7:0]  mask;
    logic [1:0]  exp_resp;
    logic        exp_last;
    int          i;
    int          lane;
    begin
      for (i = 0; i <= len; i = i + 1) begin
        wait_up_r_one("A3");
        o = up_r_q.pop_front();

        if (robs_id(o) !== id)
          note_fail("D3", $sformatf("R beat %0d: id got %0h expected %0h",
                                    i, robs_id(o), id));

        exp_last = (i == len);
        if (robs_last(o) !== exp_last)
          note_fail("D4", $sformatf("R beat %0d: rlast got %0b expected %0b",
                                    i, robs_last(o), exp_last));

        if (err_beat < 0)
          exp_resp = RESP_OKAY;
        else if (i >= first_err_up)
          exp_resp = err_resp;
        else
          exp_resp = RESP_OKAY;

        if (robs_resp(o) !== exp_resp) begin
          if (err_beat < 0)
            note_fail("D5", $sformatf("R beat %0d: resp got %0b expected OKAY",
                                      i, robs_resp(o)));
          else if ((exp_resp === RESP_OKAY) || (robs_resp(o) === RESP_OKAY))
            note_fail("D6", $sformatf("R beat %0d: sticky error resp got %0b expected %0b",
                                      i, robs_resp(o), exp_resp));
          else
            note_fail("D7", $sformatf("R beat %0d: error code got %0b expected %0b",
                                      i, robs_resp(o), exp_resp));
        end

        if (err_beat < 0) begin
          build_up_beat(addr, size, len, i, salt, exp_data, mask);
          got_data = robs_data(o);
          mask64 = 64'd0;
          for (lane = 0; lane < 8; lane = lane + 1) begin
            if (mask[lane])
              mask64[lane*8 +: 8] = 8'hff;
          end
          if ((got_data & mask64) !== (exp_data & mask64))
            note_fail("D1/D2",
                      $sformatf("R beat %0d: data got %016h expected %016h mask %016h",
                                i, got_data, exp_data, mask64));
        end
      end
    end
  endtask

  task automatic do_downstream_write(
    input logic [ID_W-1:0]   id,
    input logic [ADDR_W-1:0] addr,
    input logic [7:0]        len,
    input logic [2:0]        size,
    input logic [1:0]        burst,
    input int                salt,
    input logic [1:0]        dn_bresp
  );
    logic [48:0] oa;
    logic [18:0] ow;
    logic [15:0] got_data;
    logic [15:0] exp_data;
    logic [7:0]  exp_strb;
    logic        exp_last;
    logic [2:0]  ds;
    int          dl;
    int          db;
    int          bb;
    int          first_end;
    int          last_addr;
    int          base;
    int          a;
    int          ui;
    int          ul;
    int          j;
    int          l;
    begin
      wait_dn_aw_one("A2");
      oa = dn_aw_q.pop_front();
      check_addr_obs(oa, id, addr, len, size, "write");

      dl = dlen_f(addr, size, len);
      wait_dn_w_count(dl + 1, "E3");

      ds = dsize_f(size);
      db = 1 << ds;
      bb = 1 << size;
      first_end = aligned_addr(addr, size) + bb - 1;
      last_addr = addr + total_bytes_f(addr, size, len) - 1;

      for (j = 0; j <= dl; j = j + 1) begin
        ow = dn_w_q.pop_front();
        got_data = wobs_data(ow);
        exp_strb = 8'h00;
        exp_data = 16'h0000;
        base = aligned_addr(addr, ds) + j * db;

        for (l = 0; l < db; l = l + 1) begin
          a = base + l;
          if ((a >= addr) && (a <= last_addr)) begin
            if (a <= first_end)
              ui = 0;
            else
              ui = 1 + (a - first_end - 1) / bb;
            ul = a % 8;
            exp_strb[l] = up_wstrb_exp[ui][ul];
            if (exp_strb[l])
              exp_data[l*8 +: 8] = pattern_byte(a, salt);
          end
        end

        if (wobs_strb(ow) !== exp_strb[1:0])
          note_fail("E2", $sformatf("W beat %0d: strb got %02b expected %02b",
                                    j, wobs_strb(ow), exp_strb[1:0]));

        for (l = 0; l < db; l = l + 1) begin
          if (exp_strb[l] &&
              (got_data[l*8 +: 8] !== exp_data[l*8 +: 8]))
            note_fail("E1", $sformatf("W beat %0d lane %0d: data got %02h expected %02h",
                                      j, l, got_data[l*8 +: 8],
                                      exp_data[l*8 +: 8]));
        end

        exp_last = (j == dl);
        if (wobs_last(ow) !== exp_last)
          note_fail("E4", $sformatf("W beat %0d: wlast got %0b expected %0b",
                                    j, wobs_last(ow), exp_last));
      end

      send_dn_b(id, dn_bresp);
    end
  endtask

  task automatic do_upstream_b_check(
    input logic [ID_W-1:0] id,
    input logic [1:0]      exp_resp
  );
    logic [5:0] o;
    begin
      wait_up_b_one("A3");
      o = up_b_q.pop_front();
      if (bobs_id(o) !== id)
        note_fail("E5", $sformatf("B: id got %0h expected %0h",
                                  bobs_id(o), id));
      if (bobs_resp(o) !== exp_resp)
        note_fail("E6", $sformatf("B: resp got %0b expected %0b",
                                  bobs_resp(o), exp_resp));
    end
  endtask

  // -------------------------------------------------------------------------
  // Complete transaction tests
  // -------------------------------------------------------------------------

  task automatic run_read_test(
    input logic [ID_W-1:0]   id,
    input logic [ADDR_W-1:0] addr,
    input logic [7:0]        len,
    input logic [2:0]        size,
    input logic [1:0]        burst,
    input int                salt,
    input int                err_beat,
    input logic [1:0]        err_resp,
    input int                first_err_up
  );
    string req;
    begin
      @(negedge clk);
      clear_obs();

      if ((burst == BURST_FIXED) && (len == 0))
        req = "C3";
      else
        req = "A1";

      fork
        do_upstream_ar(id, addr, len, size, burst, req);
        do_downstream_read(id, addr, len, size, burst, salt,
                           err_beat, err_resp);
        do_upstream_r_check(id, addr, len, size, salt,
                            err_beat, err_resp, first_err_up);
      join

      drain_cycles(DRAIN_CYCLES);
      check_empty_obs("A2", "A3", "normal read");
    end
  endtask

  task automatic run_write_test(
    input logic [ID_W-1:0]   id,
    input logic [ADDR_W-1:0] addr,
    input logic [7:0]        len,
    input logic [2:0]        size,
    input logic [1:0]        burst,
    input logic [1:0]        dn_bresp,
    input int                salt
  );
    string req;
    begin
      @(negedge clk);
      clear_obs();
      build_write_plan(addr, size, len, salt);

      if ((burst == BURST_FIXED) && (len == 0))
        req = "C3";
      else
        req = "A1";

      fork
        do_upstream_aw(id, addr, len, size, burst, req);
        do_upstream_w_burst(len, req);
        do_downstream_write(id, addr, len, size, burst, salt, dn_bresp);
        do_upstream_b_check(id, dn_bresp);
      join

      drain_cycles(DRAIN_CYCLES);
      check_empty_obs("A2", "A3", "normal write");
    end
  endtask

  task automatic do_refused_r_check(
    input logic [ID_W-1:0] id,
    input logic [7:0]      len
  );
    logic [70:0] o;
    logic        exp_last;
    int          i;
    begin
      for (i = 0; i <= len; i = i + 1) begin
        wait_up_r_one("C4");
        o = up_r_q.pop_front();

        if (robs_id(o) !== id)
          note_fail("C4", $sformatf("refused R beat %0d: id got %0h expected %0h",
                                    i, robs_id(o), id));
        if (robs_resp(o) !== RESP_SLVERR)
          note_fail("C4", $sformatf("refused R beat %0d: resp got %0b expected SLVERR",
                                    i, robs_resp(o)));
        exp_last = (i == len);
        if (robs_last(o) !== exp_last)
          note_fail("C4", $sformatf("refused R beat %0d: rlast got %0b expected %0b",
                                    i, robs_last(o), exp_last));
      end
    end
  endtask

  task automatic do_refused_b_check(input logic [ID_W-1:0] id);
    logic [5:0] o;
    begin
      wait_up_b_one("C4");
      o = up_b_q.pop_front();
      if (bobs_id(o) !== id)
        note_fail("C4", $sformatf("refused B: id got %0h expected %0h",
                                  bobs_id(o), id));
      if (bobs_resp(o) !== RESP_SLVERR)
        note_fail("C4", $sformatf("refused B: resp got %0b expected SLVERR",
                                  bobs_resp(o)));
    end
  endtask

  task automatic run_refused_read(
    input logic [ID_W-1:0]   id,
    input logic [ADDR_W-1:0] addr,
    input logic [7:0]        len,
    input logic [2:0]        size,
    input logic [1:0]        burst
  );
    begin
      @(negedge clk);
      clear_obs();

      do_upstream_ar(id, addr, len, size, burst, "C4");
      do_refused_r_check(id, len);

      drain_cycles(NO_DN_CYCLES);
      check_empty_obs("C4", "C4", "refused read");
    end
  endtask

  task automatic run_refused_write(
    input logic [ID_W-1:0]   id,
    input logic [ADDR_W-1:0] addr,
    input logic [7:0]        len,
    input logic [2:0]        size,
    input logic [1:0]        burst,
    input int                salt
  );
    begin
      @(negedge clk);
      clear_obs();
      build_write_plan(addr, size, len, salt);

      fork
        do_upstream_aw(id, addr, len, size, burst, "C4");
        do_upstream_w_burst(len, "C4");
        do_refused_b_check(id);
      join

      drain_cycles(NO_DN_CYCLES);
      check_empty_obs("C4", "C4", "refused write");
    end
  endtask

  // -------------------------------------------------------------------------
  // Reset tests
  // -------------------------------------------------------------------------

  task automatic run_reset_read_test(
    input logic [ID_W-1:0]   id,
    input logic [ADDR_W-1:0] addr
  );
    bit          accepted;
    int          waited;
    logic [48:0] o;
    begin
      @(negedge clk);
      clear_obs();

      bfm_ar(id, addr, 8'd1, 3'd3, BURST_INCR, MAX_WAIT, accepted, waited);
      if (!accepted)
        fatal("A1", "reset-test read address was not accepted");

      wait_dn_ar_one("A2");
      o = dn_ar_q.pop_front();
      check_addr_obs(o, id, addr, 8'd1, 3'd3, "reset read");

      // Leave the read outstanding and only partly served.
      send_dn_r(id, 16'h0000, RESP_OKAY, 1'b0);
      send_dn_r(id, 16'h0000, RESP_OKAY, 1'b0);

      bfm_reset(4);
      clear_obs();
      drain_cycles(NO_DN_CYCLES);
      check_empty_obs("F3", "F3", "read reset");
    end
  endtask

  task automatic run_reset_write_test(
    input logic [ID_W-1:0]   id,
    input logic [ADDR_W-1:0] addr,
    input int                salt
  );
    logic [48:0] oa;
    logic [18:0] ow;
    int          dl;
    int          j;
    begin
      @(negedge clk);
      clear_obs();
      build_write_plan(addr, 3'd3, 8'd0, salt);

      fork
        do_upstream_aw(id, addr, 8'd0, 3'd3, BURST_INCR, "A1");
        do_upstream_w_burst(8'd0, "A1");
      join

      wait_dn_aw_one("A2");
      oa = dn_aw_q.pop_front();
      check_addr_obs(oa, id, addr, 8'd0, 3'd3, "reset write");

      dl = dlen_f(addr, 3'd3, 8'd0);
      wait_dn_w_count(dl + 1, "E3");
      for (j = 0; j <= dl; j = j + 1)
        ow = dn_w_q.pop_front();

      // No downstream B is supplied: the write remains outstanding.
      bfm_reset(4);
      clear_obs();
      drain_cycles(NO_DN_CYCLES);
      check_empty_obs("F3", "F3", "write reset");
    end
  endtask

  // -------------------------------------------------------------------------
  // Outstanding-read test.  It adapts to implementations that serialize
  // downstream reads, while still checking the MAX_READS upper bound whenever
  // four reads have actually been accepted.
  // -------------------------------------------------------------------------

  task automatic run_outstanding_test;
    logic [3:0]  plan_ids   [0:3];
    logic [31:0] plan_addrs [0:3];
    logic [3:0]  cap_ids    [0:3];
    logic [31:0] cap_addrs  [0:3];
    int          seen       [0:3];

    int          n;
    int          i;
    int          j;
    int          k;
    int          idx;
    int          waited;
    bit          accepted;
    bit          fifth_bad;
    logic [48:0] o;
    logic [70:0] ro;
    logic [3:0]  gid;
    logic [31:0] gaddr;
    logic [15:0] rdata;
    logic [63:0] exp_data;
    logic [63:0] got_data;
    logic [63:0] mask64;
    logic [7:0]  mask;
    begin
      plan_ids[0] = 4'h1;
      plan_ids[1] = 4'h2;
      plan_ids[2] = 4'h3;
      plan_ids[3] = 4'h4;
      plan_addrs[0] = 32'h0000_2000;
      plan_addrs[1] = 32'h0000_2001;
      plan_addrs[2] = 32'h0000_2002;
      plan_addrs[3] = 32'h0000_2003;

      @(negedge clk);
      clear_obs();

      n = 0;
      i = 0;
      while (i < 4) begin
        if (i == 0)
          bfm_ar(plan_ids[i], plan_addrs[i], 8'd0, 3'd0, BURST_INCR,
                 MAX_WAIT, accepted, waited);
        else
          bfm_ar(plan_ids[i], plan_addrs[i], 8'd0, 3'd0, BURST_INCR,
                 60, accepted, waited);

        if (!accepted)
          break;
        n = n + 1;
        i = i + 1;
      end

      if (n == 0)
        fatal("A4", "no read was accepted in the outstanding-read test");

      // No response has been returned, so all n accepted reads are outstanding.
      fifth_bad = 1'b0;
      if (n == 4) begin
        bfm_ar(4'h5, 32'h0000_2004, 8'd0, 3'd0, BURST_INCR,
               60, accepted, waited);
        if (accepted) begin
          note_fail("A4", "fifth read accepted while four reads were outstanding");
          fifth_bad = 1'b1;
          bfm_reset(4);
          clear_obs();
          drain_cycles(10);
        end
      end

      if (!fifth_bad) begin
        for (i = 0; i < 4; i = i + 1)
          seen[i] = 0;

        // Respond to downstream requests as they appear.  If several are
        // available, take the newest first; response order is unconstrained.
        for (k = 0; k < n; k = k + 1) begin
          wait_dn_ar_one("A2");
          if (dn_ar_q.size() > 1)
            o = dn_ar_q.pop_back();
          else
            o = dn_ar_q.pop_front();

          cap_ids[k] = aobs_id(o);
          cap_addrs[k] = aobs_addr(o);

          idx = -1;
          for (i = 0; i < n; i = i + 1) begin
            if (plan_ids[i] == cap_ids[k])
              idx = i;
          end

          if (idx < 0) begin
            note_fail("A2", $sformatf("unexpected downstream read id %0h",
                                      cap_ids[k]));
          end else begin
            if (seen[idx] != 0)
              note_fail("A2", $sformatf("duplicate downstream read id %0h",
                                        cap_ids[k]));
            seen[idx] = 1;
            if (cap_addrs[k] !== plan_addrs[idx])
              note_fail("B3", $sformatf("read id %0h: addr got %08h expected %08h",
                                        cap_ids[k], cap_addrs[k],
                                        plan_addrs[idx]));
          end

          if (aobs_size(o) !== 3'd0)
            note_fail("B1", $sformatf("read id %0h: size got %0d expected 0",
                                      cap_ids[k], aobs_size(o)));
          if (aobs_len(o) !== 8'd0)
            note_fail("B2", $sformatf("read id %0h: len got %0d expected 0",
                                      cap_ids[k], aobs_len(o)));

          rdata = 16'd0;
          rdata[7:0] = pattern_byte(cap_addrs[k], 7);
          send_dn_r(cap_ids[k], rdata, RESP_OKAY, 1'b1);
        end

        for (i = 0; i < 4; i = i + 1)
          seen[i] = 0;

        for (k = 0; k < n; k = k + 1) begin
          wait_up_r_one("A3");
          ro = up_r_q.pop_front();
          gid = robs_id(ro);

          idx = -1;
          for (j = 0; j < n; j = j + 1) begin
            if (cap_ids[j] == gid)
              idx = j;
          end

          if (idx < 0) begin
            note_fail("A3", $sformatf("upstream R has unknown id %0h", gid));
          end else begin
            if (seen[idx] != 0)
              note_fail("A3", $sformatf("duplicate upstream R id %0h", gid));
            seen[idx] = 1;

            if (robs_last(ro) !== 1'b1)
              note_fail("D4", $sformatf("single-beat read id %0h: rlast was low",
                                        gid));
            if (robs_resp(ro) !== RESP_OKAY)
              note_fail("D5", $sformatf("single-beat read id %0h: resp got %0b",
                                        gid, robs_resp(ro)));

            build_up_beat(cap_addrs[idx], 3'd0, 8'd0, 0, 7, exp_data, mask);
            got_data = robs_data(ro);
            mask64 = 64'd0;
            for (j = 0; j < 8; j = j + 1) begin
              if (mask[j])
                mask64[j*8 +: 8] = 8'hff;
            end
            if ((got_data & mask64) !== (exp_data & mask64))
              note_fail("D1/D2",
                        $sformatf("single-beat read id %0h: data got %016h expected %016h",
                                  gid, got_data, exp_data));
          end
        end

        for (i = 0; i < n; i = i + 1) begin
          if (seen[i] == 0)
            note_fail("A3", $sformatf("missing upstream R for id %0h",
                                      cap_ids[i]));
        end

        drain_cycles(DRAIN_CYCLES);
        check_empty_obs("A2", "A3", "outstanding reads");
      end
    end
  endtask

  // -------------------------------------------------------------------------
  // Observation monitor
  // -------------------------------------------------------------------------

  always @(posedge clk) begin
    if (rst_n === 1'b1) begin
      if ((m_awvalid === 1'b1) && (m_awready === 1'b1))
        dn_aw_q.push_back({m_awid, m_awaddr, m_awlen, m_awsize, m_awburst});

      if ((m_arvalid === 1'b1) && (m_arready === 1'b1))
        dn_ar_q.push_back({m_arid, m_araddr, m_arlen, m_arsize, m_arburst});

      if ((m_wvalid === 1'b1) && (m_wready === 1'b1))
        dn_w_q.push_back({m_wdata, m_wstrb, m_wlast});

      if ((s_bvalid === 1'b1) && (s_bready === 1'b1))
        up_b_q.push_back({s_bid, s_bresp});

      if ((s_rvalid === 1'b1) && (s_rready === 1'b1))
        up_r_q.push_back({s_rid, s_rdata, s_rresp, s_rlast});
    end
  end

  // F1: after the first reset edge has established defined reset state, no
  // valid may be presented while reset remains asserted.
  always @(posedge clk) begin
    if (rst_n === 1'b0) begin
      if (reset_low_edges < 1) begin
        reset_low_edges = reset_low_edges + 1;
      end else if (!f1_reported) begin
        if ((m_awvalid === 1'b1) || (m_wvalid === 1'b1) ||
            (m_arvalid === 1'b1) || (s_bvalid === 1'b1) ||
            (s_rvalid === 1'b1)) begin
          note_fail("F1", "a valid output was asserted while reset was active");
          f1_reported = 1'b1;
        end
      end
    end else begin
      reset_low_edges = 0;
      f1_reported = 1'b0;
    end
  end

  // -------------------------------------------------------------------------
  // Main test sequence
  // -------------------------------------------------------------------------

  initial begin : main
    rst_n = 1'b0;

    s_awid = 4'd0;
    s_awaddr = 32'd0;
    s_awlen = 8'd0;
    s_awsize = 3'd0;
    s_awburst = 2'd0;
    s_awvalid = 1'b0;
    s_wdata = 64'd0;
    s_wstrb = 8'd0;
    s_wlast = 1'b0;
    s_wvalid = 1'b0;
    s_bready = 1'b1;
    s_arid = 4'd0;
    s_araddr = 32'd0;
    s_arlen = 8'd0;
    s_arsize = 3'd0;
    s_arburst = 2'd0;
    s_arvalid = 1'b0;
    s_rready = 1'b1;

    m_awready = 1'b1;
    m_wready = 1'b1;
    m_arready = 1'b1;
    m_bid = 4'd0;
    m_bresp = 2'd0;
    m_bvalid = 1'b0;
    m_rid = 4'd0;
    m_rdata = 16'd0;
    m_rresp = 2'd0;
    m_rlast = 1'b0;
    m_rvalid = 1'b0;

    errors = 0;
    finished = 1'b0;
    reset_low_edges = 0;
    f1_reported = 1'b0;

    bfm_reset(4);
    clear_obs();
    drain_cycles(2);

    // B1/B2/B3/B4 and the read data path.  The first four calls are the four
    // measured B2 cases.
    run_read_test(4'h1, 32'h0000_1000, 8'd1, 3'd3, BURST_INCR,
                  1, -1, RESP_OKAY, 0);
    run_read_test(4'h2, 32'h0000_1004, 8'd1, 3'd3, BURST_INCR,
                  2, -1, RESP_OKAY, 0);
    run_read_test(4'h3, 32'h0000_1001, 8'd0, 3'd1, BURST_INCR,
                  3, -1, RESP_OKAY, 0);
    run_read_test(4'h4, 32'h0000_1000, 8'd0, 3'd3, BURST_INCR,
                  4, -1, RESP_OKAY, 0);

    // Size 0 stays 0; size 1 stays 1; size 2 is reduced to 1.
    run_read_test(4'h5, 32'h0000_1003, 8'd3, 3'd0, BURST_INCR,
                  5, -1, RESP_OKAY, 0);
    run_read_test(4'h6, 32'h0000_1002, 8'd1, 3'd1, BURST_INCR,
                  6, -1, RESP_OKAY, 0);
    run_read_test(4'h7, 32'h0000_1000, 8'd1, 3'd2, BURST_INCR,
                  7, -1, RESP_OKAY, 0);

    // C3: a single-beat FIXED request is accepted and converted.
    run_read_test(4'h8, 32'h0000_1010, 8'd0, 3'd3, BURST_FIXED,
                  8, -1, RESP_OKAY, 0);

    // D6/D7: sticky error precedence and preservation of the error code.
    run_read_test(4'h9, 32'h0000_1100, 8'd1, 3'd3, BURST_INCR,
                  9, 0, RESP_SLVERR, 0);
    run_read_test(4'hA, 32'h0000_1100, 8'd1, 3'd3, BURST_INCR,
                  10, 3, RESP_SLVERR, 0);
    run_read_test(4'hB, 32'h0000_1100, 8'd1, 3'd3, BURST_INCR,
                  11, 7, RESP_SLVERR, 1);
    run_read_test(4'hC, 32'h0000_1100, 8'd1, 3'd3, BURST_INCR,
                  12, 4, RESP_DECERR, 1);
    run_read_test(4'hD, 32'h0000_1100, 8'd1, 3'd3, BURST_INCR,
                  13, 0, RESP_DECERR, 0);

    // E1/E2/E3/E4: measured strobe splitting, unaligned lanes, and an
    // entirely unstrobed pair of downstream beats.
    wstrb_plan[0] = 8'h81;
    run_write_test(4'h1, 32'h0000_1200, 8'd0, 3'd3, BURST_INCR,
                   RESP_OKAY, 21);

    wstrb_plan[0] = 8'h0f;
    run_write_test(4'h2, 32'h0000_1200, 8'd0, 3'd3, BURST_INCR,
                   RESP_OKAY, 22);

    wstrb_plan[0] = 8'hff;
    run_write_test(4'h3, 32'h0000_1202, 8'd0, 3'd1, BURST_INCR,
                   RESP_OKAY, 23);

    wstrb_plan[0] = 8'hff;
    run_write_test(4'h4, 32'h0000_1204, 8'd0, 3'd3, BURST_INCR,
                   RESP_OKAY, 24);

    wstrb_plan[0] = 8'h81;
    wstrb_plan[1] = 8'h3c;
    run_write_test(4'h5, 32'h0000_1300, 8'd1, 3'd3, BURST_INCR,
                   RESP_OKAY, 25);

    // C3 on the write channel, with B4 forcing INCR on four beats.
    wstrb_plan[0] = 8'hff;
    run_write_test(4'h6, 32'h0000_1310, 8'd0, 3'd3, BURST_FIXED,
                   RESP_OKAY, 26);

    // E6: write response error codes are preserved.
    wstrb_plan[0] = 8'h5a;
    run_write_test(4'h7, 32'h0000_1320, 8'd0, 3'd3, BURST_INCR,
                   RESP_SLVERR, 27);

    wstrb_plan[0] = 8'hff;
    run_write_test(4'h8, 32'h0000_1330, 8'd0, 3'd3, BURST_INCR,
                   RESP_DECERR, 28);

    // C1/C2/C4: WRAP and multi-beat FIXED are accepted upstream, produce no
    // downstream traffic, and receive SLVERR with the required beat counts.
    run_refused_read(4'h9, 32'h0000_1400, 8'd3, 3'd3, BURST_WRAP);

    wstrb_plan[0] = 8'hff;
    wstrb_plan[1] = 8'hff;
    wstrb_plan[2] = 8'hff;
    wstrb_plan[3] = 8'hff;
    run_refused_write(4'hA, 32'h0000_1410, 8'd3, 3'd3, BURST_WRAP, 31);

    run_refused_read(4'hB, 32'h0000_1420, 8'd1, 3'd3, BURST_FIXED);

    wstrb_plan[0] = 8'hff;
    wstrb_plan[1] = 8'hff;
    run_refused_write(4'hC, 32'h0000_1430, 8'd1, 3'd3, BURST_FIXED, 32);

    // F3: outstanding reads and writes do not survive reset.
    run_reset_read_test(4'hD, 32'h0000_3000);
    run_read_test(4'hE, 32'h0000_3010, 8'd0, 3'd3, BURST_INCR,
                  41, -1, RESP_OKAY, 0);

    wstrb_plan[0] = 8'hff;
    run_reset_write_test(4'hF, 32'h0000_3100, 42);

    wstrb_plan[0] = 8'hff;
    run_write_test(4'h1, 32'h0000_3110, 8'd0, 3'd3, BURST_INCR,
                   RESP_OKAY, 43);

    // A4/L3: outstanding reads, arbitrary downstream/response order, and the
    // prohibition on accepting a fifth read while four remain outstanding.
    run_outstanding_test();

    run_read_test(4'h2, 32'h0000_4000, 8'd0, 3'd3, BURST_INCR,
                  51, -1, RESP_OKAY, 0);

    drain_cycles(DRAIN_CYCLES);

    finished = 1'b1;
    if (errors == 0)
      $display("RESULT: PASS");
    else
      $display("RESULT: FAIL");
    $finish;
  end

endmodule
