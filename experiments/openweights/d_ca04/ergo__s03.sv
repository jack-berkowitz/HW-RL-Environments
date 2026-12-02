module async_fifo_cdc #(
    parameter int DATA_W      = 32,
    parameter int LOG_DEPTH   = 3,
    parameter int SYNC_STAGES = 2
) (
    input  logic              wr_clk,
    input  logic              wr_rst_n,
    input  logic              wr_valid,
    output logic              wr_ready,
    input  logic [DATA_W-1:0] wr_data,

    input  logic              rd_clk,
    input  logic              rd_rst_n,
    output logic              rd_valid,
    input  logic              rd_ready,
    output logic [DATA_W-1:0] rd_data
);

    localparam int DEPTH = (1 << LOG_DEPTH);
    localparam int PTR_W = LOG_DEPTH + 1;

    logic [DATA_W-1:0] mem [0:DEPTH-1];

    logic [PTR_W-1:0] wr_bin;
    logic [PTR_W-1:0] wr_bin_next;
    logic [PTR_W-1:0] wr_gray;
    logic [PTR_W-1:0] wr_gray_next;

    logic [PTR_W-1:0] rd_bin;
    logic [PTR_W-1:0] rd_bin_next;
    logic [PTR_W-1:0] rd_gray;
    logic [PTR_W-1:0] rd_gray_next;

    logic [PTR_W-1:0] rd_gray_sync_w [0:SYNC_STAGES-1];
    logic [PTR_W-1:0] wr_gray_sync_r [0:SYNC_STAGES-1];
    logic [PTR_W-1:0] rd_gray_sync_w_final;
    logic [PTR_W-1:0] wr_gray_sync_r_final;

    logic wr_full;
    logic rd_empty;

    integer wr_sync_index;
    integer rd_sync_index;

    assign wr_bin_next  = wr_bin + 1'b1;
    assign wr_gray_next = (wr_bin_next >> 1) ^ wr_bin_next;

    assign rd_bin_next  = rd_bin + 1'b1;
    assign rd_gray_next = (rd_bin_next >> 1) ^ rd_bin_next;

    assign rd_gray_sync_w_final = rd_gray_sync_w[SYNC_STAGES-1];
    assign wr_gray_sync_r_final = wr_gray_sync_r[SYNC_STAGES-1];

    // A full condition differs from the synchronized read Gray pointer only
    // in the upper two pointer bits.
    assign wr_full = (wr_gray == {
        ~rd_gray_sync_w_final[LOG_DEPTH:LOG_DEPTH-1],
         rd_gray_sync_w_final[LOG_DEPTH-2:0]
    });

    assign rd_empty = (rd_gray == wr_gray_sync_r_final);

    assign wr_ready = wr_rst_n & ~wr_full;
    assign rd_valid = rd_rst_n & ~rd_empty;

    // The payload memory is written only in the write domain.  A read address
    // is used only after the corresponding write pointer has crossed safely.
    always_ff @(posedge wr_clk) begin
        if (wr_valid && wr_ready)
            mem[wr_bin[LOG_DEPTH-1:0]] <= wr_data;
    end

    assign rd_data = mem[rd_bin[LOG_DEPTH-1:0]];

    // Write pointer and its Gray-coded crossing value.
    always_ff @(posedge wr_clk or negedge wr_rst_n) begin
        if (!wr_rst_n) begin
            wr_bin  <= '0;
            wr_gray <= '0;
        end else if (wr_valid && wr_ready) begin
            wr_bin  <= wr_bin_next;
            wr_gray <= wr_gray_next;
        end
    end

    // Read pointer and its Gray-coded crossing value.
    always_ff @(posedge rd_clk or negedge rd_rst_n) begin
        if (!rd_rst_n) begin
            rd_bin  <= '0;
            rd_gray <= '0;
        end else if (rd_valid && rd_ready) begin
            rd_bin  <= rd_bin_next;
            rd_gray <= rd_gray_next;
        end
    end

    // Read pointer synchronizer in the write domain.
    always_ff @(posedge wr_clk or negedge wr_rst_n) begin
        if (!wr_rst_n) begin
            for (wr_sync_index = 0;
                 wr_sync_index < SYNC_STAGES;
                 wr_sync_index = wr_sync_index + 1)
                rd_gray_sync_w[wr_sync_index] <= '0;
        end else begin
            rd_gray_sync_w[0] <= rd_gray;
            for (wr_sync_index = 1;
                 wr_sync_index < SYNC_STAGES;
                 wr_sync_index = wr_sync_index + 1)
                rd_gray_sync_w[wr_sync_index] <=
                    rd_gray_sync_w[wr_sync_index-1];
        end
    end

    // Write pointer synchronizer in the read domain.
    always_ff @(posedge rd_clk or negedge rd_rst_n) begin
        if (!rd_rst_n) begin
            for (rd_sync_index = 0;
                 rd_sync_index < SYNC_STAGES;
                 rd_sync_index = rd_sync_index + 1)
                wr_gray_sync_r[rd_sync_index] <= '0;
        end else begin
            wr_gray_sync_r[0] <= wr_gray;
            for (rd_sync_index = 1;
                 rd_sync_index < SYNC_STAGES;
                 rd_sync_index = rd_sync_index + 1)
                wr_gray_sync_r[rd_sync_index] <=
                    wr_gray_sync_r[rd_sync_index-1];
        end
    end

endmodule
