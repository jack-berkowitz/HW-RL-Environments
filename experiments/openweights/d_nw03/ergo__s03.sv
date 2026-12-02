module axis_switch_oq #(
  parameter int unsigned S_COUNT = 4,
  parameter int unsigned M_COUNT = 4,
  parameter int unsigned DATA_W  = 32
) (
  input  logic                              clk_i,
  input  logic                              rst_ni,

  input  logic [S_COUNT-1:0]                s_valid_i,
  output logic [S_COUNT-1:0]                s_ready_o,
  input  logic [S_COUNT*DATA_W-1:0]         s_data_i,
  input  logic [S_COUNT*(DATA_W/8)-1:0]     s_keep_i,
  input  logic [S_COUNT-1:0]                s_last_i,
  input  logic [S_COUNT*$clog2(M_COUNT)-1:0] s_dest_i,

  output logic [M_COUNT-1:0]                m_valid_o,
  input  logic [M_COUNT-1:0]                m_ready_i,
  output logic [M_COUNT*DATA_W-1:0]         m_data_o,
  output logic [M_COUNT*(DATA_W/8)-1:0]     m_keep_o,
  output logic [M_COUNT-1:0]                m_last_o
);

  localparam int unsigned KEEP_W = DATA_W/8;
  localparam int unsigned DEST_W = $clog2(M_COUNT);
  localparam int unsigned SRC_W  = $clog2(S_COUNT);

  // Two eight-beat frame banks per output: at most two frames, sixteen beats.
  logic [DATA_W-1:0] data_mem [0:M_COUNT-1][0:1][0:7];
  logic [KEEP_W-1:0] keep_mem [0:M_COUNT-1][0:1][0:7];

  // Input-side frame reception state, one context per output.
  logic [M_COUNT-1:0] wr_active;
  logic [SRC_W-1:0]   wr_src   [0:M_COUNT-1];
  logic               wr_bank  [0:M_COUNT-1];
  logic [3:0]         wr_count [0:M_COUNT-1];

  // Bank ownership: set when a frame starts, cleared when its frame leaves.
  logic [1:0]         bank_busy [0:M_COUNT-1];

  // Frame-level round-robin pointer for each output.
  logic [SRC_W-1:0]   rr_ptr [0:M_COUNT-1];

  // Completed-frame descriptor FIFO, depth two per output.
  logic [1:0]         desc_count  [0:M_COUNT-1];
  logic               desc_rd_ptr [0:M_COUNT-1];
  logic               desc_wr_ptr [0:M_COUNT-1];
  logic               desc_bank   [0:M_COUNT-1][0:1];
  logic [3:0]         desc_len    [0:M_COUNT-1][0:1];

  // Read position within the frame at the head of the descriptor FIFO.
  logic [2:0]         out_pos [0:M_COUNT-1];

  // Per-output input grants.
  logic [M_COUNT-1:0] grant_valid;
  logic [SRC_W-1:0]   grant_src  [0:M_COUNT-1];
  logic               grant_bank [0:M_COUNT-1];

  // Frame completion and frame retirement events.
  logic [M_COUNT-1:0] push_desc;
  logic [M_COUNT-1:0] pop_desc;
  logic [M_COUNT-1:0] out_fire;
  logic               push_bank [0:M_COUNT-1];
  logic [3:0]         push_len  [0:M_COUNT-1];

  integer arb_o;
  integer arb_k;
  integer arb_idx;
  logic   arb_found;

  integer pp_o;
  integer out_o;
  integer seq_o;

  // Each output arbitrates independently, so disjoint input/output pairs
  // proceed in parallel.  An output is locked to one input only for the
  // duration of a single frame, preserving frame atomicity.
  always_comb begin
    s_ready_o   = {S_COUNT{1'b0}};
    grant_valid = {M_COUNT{1'b0}};
    arb_found   = 1'b0;
    arb_idx     = 0;

    for (arb_o = 0; arb_o < M_COUNT; arb_o = arb_o + 1) begin
      grant_src[arb_o] = {SRC_W{1'b0}};

      if (!bank_busy[arb_o][0]) begin
        grant_bank[arb_o] = 1'b0;
      end else begin
        grant_bank[arb_o] = 1'b1;
      end

      arb_found = 1'b0;
      arb_idx   = 0;

      if (wr_active[arb_o]) begin
        grant_src[arb_o] = wr_src[arb_o];
        if (s_valid_i[wr_src[arb_o]] &&
            (s_dest_i[(wr_src[arb_o]*DEST_W) +: DEST_W] ==
             arb_o[DEST_W-1:0])) begin
          grant_valid[arb_o] = 1'b1;
        end
      end else if (!bank_busy[arb_o][0] || !bank_busy[arb_o][1]) begin
        for (arb_k = 0; arb_k < S_COUNT; arb_k = arb_k + 1) begin
          arb_idx = rr_ptr[arb_o] + arb_k;
          if (arb_idx >= S_COUNT) begin
            arb_idx = arb_idx - S_COUNT;
          end

          if (!arb_found &&
              s_valid_i[arb_idx] &&
              (s_dest_i[(arb_idx*DEST_W) +: DEST_W] ==
               arb_o[DEST_W-1:0])) begin
            grant_valid[arb_o] = 1'b1;
            grant_src[arb_o]   = arb_idx[SRC_W-1:0];
            arb_found          = 1'b1;
          end
        end
      end
    end

    for (arb_o = 0; arb_o < M_COUNT; arb_o = arb_o + 1) begin
      if (grant_valid[arb_o]) begin
        s_ready_o[grant_src[arb_o]] = 1'b1;
      end
    end
  end

  // A descriptor is pushed only after the final beat of a frame has been
  // accepted.  A descriptor is popped only after the final beat has left.
  always_comb begin
    for (pp_o = 0; pp_o < M_COUNT; pp_o = pp_o + 1) begin
      if (grant_valid[pp_o]) begin
        push_desc[pp_o] = s_last_i[grant_src[pp_o]];
      end else begin
        push_desc[pp_o] = 1'b0;
      end

      if (wr_active[pp_o]) begin
        push_bank[pp_o] = wr_bank[pp_o];
        push_len[pp_o]  = wr_count[pp_o] + 4'd1;
      end else begin
        push_bank[pp_o] = grant_bank[pp_o];
        push_len[pp_o]  = 4'd1;
      end

      out_fire[pp_o] = (desc_count[pp_o] != 2'd0) && m_ready_i[pp_o];
      pop_desc[pp_o] = 1'b0;

      if ((desc_count[pp_o] != 2'd0) &&
          out_fire[pp_o] &&
          ({1'b0, out_pos[pp_o]} ==
           (desc_len[pp_o][desc_rd_ptr[pp_o]] - 4'd1))) begin
        pop_desc[pp_o] = 1'b1;
      end
    end
  end

  // Output valid is derived only from stored state, never from m_ready_i.
  always_comb begin
    m_valid_o = {M_COUNT{1'b0}};
    m_data_o  = {M_COUNT*DATA_W{1'b0}};
    m_keep_o  = {M_COUNT*KEEP_W{1'b0}};
    m_last_o  = {M_COUNT{1'b0}};

    for (out_o = 0; out_o < M_COUNT; out_o = out_o + 1) begin
      if (desc_count[out_o] != 2'd0) begin
        m_valid_o[out_o] = 1'b1;

        m_data_o[(out_o*DATA_W) +: DATA_W] =
          data_mem[out_o][desc_bank[out_o][desc_rd_ptr[out_o]]][out_pos[out_o]];

        m_keep_o[(out_o*KEEP_W) +: KEEP_W] =
          keep_mem[out_o][desc_bank[out_o][desc_rd_ptr[out_o]]][out_pos[out_o]];

        m_last_o[out_o] =
          ({1'b0, out_pos[out_o]} ==
           (desc_len[out_o][desc_rd_ptr[out_o]] - 4'd1));
      end
    end
  end

  always_ff @(posedge clk_i) begin
    if (!rst_ni) begin
      for (seq_o = 0; seq_o < M_COUNT; seq_o = seq_o + 1) begin
        wr_active[seq_o]   <= 1'b0;
        wr_src[seq_o]      <= {SRC_W{1'b0}};
        wr_bank[seq_o]     <= 1'b0;
        wr_count[seq_o]    <= 4'd0;
        bank_busy[seq_o]   <= 2'b00;
        rr_ptr[seq_o]      <= {SRC_W{1'b0}};
        desc_count[seq_o]  <= 2'd0;
        desc_rd_ptr[seq_o] <= 1'b0;
        desc_wr_ptr[seq_o] <= 1'b0;
        out_pos[seq_o]     <= 3'd0;
      end
    end else begin
      for (seq_o = 0; seq_o < M_COUNT; seq_o = seq_o + 1) begin
        case ({push_desc[seq_o], pop_desc[seq_o]})
          2'b10: begin
            desc_bank[seq_o][desc_wr_ptr[seq_o]] <= push_bank[seq_o];
            desc_len[seq_o][desc_wr_ptr[seq_o]]  <= push_len[seq_o];
            desc_wr_ptr[seq_o]                   <= ~desc_wr_ptr[seq_o];
            desc_count[seq_o]                    <= desc_count[seq_o] + 2'd1;
          end

          2'b01: begin
            desc_rd_ptr[seq_o] <= ~desc_rd_ptr[seq_o];
            desc_count[seq_o]  <= desc_count[seq_o] - 2'd1;
          end

          2'b11: begin
            desc_bank[seq_o][desc_wr_ptr[seq_o]] <= push_bank[seq_o];
            desc_len[seq_o][desc_wr_ptr[seq_o]]  <= push_len[seq_o];
            desc_wr_ptr[seq_o]                   <= ~desc_wr_ptr[seq_o];
            desc_rd_ptr[seq_o]                   <= ~desc_rd_ptr[seq_o];
          end

          default: begin
          end
        endcase

        if (pop_desc[seq_o]) begin
          out_pos[seq_o] <= 3'd0;
        end else if (out_fire[seq_o]) begin
          out_pos[seq_o] <= out_pos[seq_o] + 3'd1;
        end

        if (grant_valid[seq_o]) begin
          if (!wr_active[seq_o]) begin
            data_mem[seq_o][grant_bank[seq_o]][3'd0] <=
              s_data_i[(grant_src[seq_o]*DATA_W) +: DATA_W];
            keep_mem[seq_o][grant_bank[seq_o]][3'd0] <=
              s_keep_i[(grant_src[seq_o]*KEEP_W) +: KEEP_W];
          end else begin
            data_mem[seq_o][wr_bank[seq_o]][wr_count[seq_o][2:0]] <=
              s_data_i[(grant_src[seq_o]*DATA_W) +: DATA_W];
            keep_mem[seq_o][wr_bank[seq_o]][wr_count[seq_o][2:0]] <=
              s_keep_i[(grant_src[seq_o]*KEEP_W) +: KEEP_W];
          end
        end

        if (grant_valid[seq_o]) begin
          if (!wr_active[seq_o]) begin
            if (&grant_src[seq_o]) begin
              rr_ptr[seq_o] <= {SRC_W{1'b0}};
            end else begin
              rr_ptr[seq_o] <= grant_src[seq_o] + 1'b1;
            end

            if (s_last_i[grant_src[seq_o]]) begin
              wr_active[seq_o] <= 1'b0;
            end else begin
              wr_active[seq_o] <= 1'b1;
              wr_src[seq_o]    <= grant_src[seq_o];
              wr_bank[seq_o]   <= grant_bank[seq_o];
              wr_count[seq_o]  <= 4'd1;
            end
          end else if (s_last_i[grant_src[seq_o]]) begin
            wr_active[seq_o] <= 1'b0;
          end else begin
            wr_count[seq_o] <= wr_count[seq_o] + 4'd1;
          end
        end

        if (grant_valid[seq_o] && !wr_active[seq_o]) begin
          bank_busy[seq_o][grant_bank[seq_o]] <= 1'b1;
        end

        if (pop_desc[seq_o]) begin
          bank_busy[seq_o][desc_bank[seq_o][desc_rd_ptr[seq_o]]] <= 1'b0;
        end
      end
    end
  end

endmodule
