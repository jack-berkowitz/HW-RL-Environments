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

    // Binary pointers are used only inside their own clock domains.
    logic [PTR_W-1:0] wr_bin;
    logic [PTR_W-1:0] wr_gray;
    logic [PTR_W-1:0] wr_bin_next;
    logic [PTR_W-1:0] wr_gray_next;

    logic [PTR_W-1:0] rd_bin;
    logic [PTR_W-1:0] rd_gray;
    logic [PTR_W-1:0] rd_bin_next;
    logic [PTR_W-1:0] rd_gray_next;

    // Gray-pointer synchronisers.  Only the last stage is used.
    logic [PTR_W-1:0] rd_gray_sync [0:SYNC_STAGES-1];
    logic [PTR_W-1:0] wr_gray_sync [0:SYNC_STAGES-1];
    logic [PTR_W-1:0] rd_gray_synced;
    logic [PTR_W-1:0] wr_gray_synced;

    logic wr_full;
    logic rd_empty;

    integer wi;
    integer ri;

    always_comb begin
        wr_bin_next  = wr_bin + 1'b1;
        wr_gray_next = (wr_bin_next >> 1) ^ wr_bin_next;
    end

    always_comb begin
        rd_bin_next  = rd_bin + 1'b1;
        rd_gray_next = (rd_bin_next >> 1) ^ rd_bin_next;
    end

    // Write-domain pointer and read-pointer synchroniser.
    always_ff @(posedge wr_clk or negedge wr_rst_n) begin
        if (!wr_rst_n) begin
            wr_bin <= {PTR_W{1'b0}};
            wr_gray <= {PTR_W{1'b0}};
            for (wi = 0; wi < SYNC_STAGES; wi = wi + 1) begin
                rd_gray_sync[wi] <= {PTR_W{1'b0}};
            end
        end else begin
            rd_gray_sync[0] <= rd_gray;
            for (wi = 1; wi < SYNC_STAGES; wi = wi + 1) begin
                rd_gray_sync[wi] <= rd_gray_sync[wi-1];
            end

            if (wr_valid && wr_ready) begin
                wr_bin  <= wr_bin_next;
                wr_gray <= wr_gray_next;
            end
        end
    end

    // The payload array is the FIFO's only beat storage.
    always_ff @(posedge wr_clk) begin
        if (wr_valid && wr_ready) begin
            mem[wr_bin[LOG_DEPTH-1:0]] <= wr_data;
        end
    end

    // Read-domain pointer and write-pointer synchroniser.
    always_ff @(posedge rd_clk or negedge rd_rst_n) begin
        if (!rd_rst_n) begin
            rd_bin <= {PTR_W{1'b0}};
            rd_gray <= {PTR_W{1'b0}};
            for (ri = 0; ri < SYNC_STAGES; ri = ri + 1) begin
                wr_gray_sync[ri] <= {PTR_W{1'b0}};
            end
        end else begin
            wr_gray_sync[0] <= wr_gray;
            for (ri = 1; ri < SYNC_STAGES; ri = ri + 1) begin
                wr_gray_sync[ri] <= wr_gray_sync[ri-1];
            end

            if (rd_valid && rd_ready) begin
                rd_bin  <= rd_bin_next;
                rd_gray <= rd_gray_next;
            end
        end
    end

    always_comb begin
        rd_gray_synced = rd_gray_sync[SYNC_STAGES-1];

        // Full means that the write pointer is exactly one lap ahead of
        // the synchronised read pointer.  Comparing the current pointers
        // (rather than the next write pointer) gives exactly DEPTH entries.
        wr_full = (wr_gray == {~rd_gray_synced[PTR_W-1],
                               ~rd_gray_synced[PTR_W-2],
                                rd_gray_synced[PTR_W-3:0]});

        wr_ready = wr_rst_n && !wr_full;
    end

    always_comb begin
        wr_gray_synced = wr_gray_sync[SYNC_STAGES-1];

        rd_empty = (rd_gray == wr_gray_synced);
        rd_valid = rd_rst_n && !rd_empty;
        rd_data  = mem[rd_bin[LOG_DEPTH-1:0]];
    end

endmodule
