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

    logic [PTR_W-1:0] wr_bin_reg;
    logic [PTR_W-1:0] wr_gray_reg;
    logic [PTR_W-1:0] rd_bin_reg;
    logic [PTR_W-1:0] rd_gray_reg;

    logic [PTR_W-1:0] rd_gray_sync [0:SYNC_STAGES-1];
    logic [PTR_W-1:0] wr_gray_sync [0:SYNC_STAGES-1];

    logic wr_full_reg;
    logic rd_empty_reg;

    wire wr_fire;
    wire rd_fire;

    wire [PTR_W-1:0] wr_bin_next;
    wire [PTR_W-1:0] wr_gray_next;
    wire [PTR_W-1:0] rd_bin_next;
    wire [PTR_W-1:0] rd_gray_next;

    wire [PTR_W-1:0] rd_gray_in_wr;
    wire [PTR_W-1:0] wr_gray_in_rd;

    wire wr_full_next;
    wire rd_empty_next;

    assign wr_ready = wr_rst_n & ~wr_full_reg;
    assign rd_valid = rd_rst_n & ~rd_empty_reg;

    assign rd_data = mem[rd_bin_reg[LOG_DEPTH-1:0]];

    assign wr_fire = wr_valid & wr_ready;
    assign rd_fire = rd_valid & rd_ready;

    assign wr_bin_next  = wr_fire ? (wr_bin_reg + 1'b1) : wr_bin_reg;
    assign wr_gray_next = (wr_bin_next >> 1) ^ wr_bin_next;

    assign rd_bin_next  = rd_fire ? (rd_bin_reg + 1'b1) : rd_bin_reg;
    assign rd_gray_next = (rd_bin_next >> 1) ^ rd_bin_next;

    assign rd_gray_in_wr = rd_gray_sync[SYNC_STAGES-1];
    assign wr_gray_in_rd = wr_gray_sync[SYNC_STAGES-1];

    assign wr_full_next =
        (wr_gray_next == {~rd_gray_in_wr[PTR_W-1],
                          ~rd_gray_in_wr[PTR_W-2],
                           rd_gray_in_wr[PTR_W-3:0]});

    assign rd_empty_next = (rd_gray_next == wr_gray_in_rd);

    generate
        for (genvar s = 0; s < SYNC_STAGES; s++) begin : g_sync_rd_to_wr
            if (s == 0) begin : g_first
                always_ff @(posedge wr_clk or negedge wr_rst_n) begin
                    if (!wr_rst_n)
                        rd_gray_sync[s] <= {PTR_W{1'b0}};
                    else
                        rd_gray_sync[s] <= rd_gray_reg;
                end
            end else begin : g_rest
                always_ff @(posedge wr_clk or negedge wr_rst_n) begin
                    if (!wr_rst_n)
                        rd_gray_sync[s] <= {PTR_W{1'b0}};
                    else
                        rd_gray_sync[s] <= rd_gray_sync[s-1];
                end
            end
        end
    endgenerate

    generate
        for (genvar t = 0; t < SYNC_STAGES; t++) begin : g_sync_wr_to_rd
            if (t == 0) begin : g_first
                always_ff @(posedge rd_clk or negedge rd_rst_n) begin
                    if (!rd_rst_n)
                        wr_gray_sync[t] <= {PTR_W{1'b0}};
                    else
                        wr_gray_sync[t] <= wr_gray_reg;
                end
            end else begin : g_rest
                always_ff @(posedge rd_clk or negedge rd_rst_n) begin
                    if (!rd_rst_n)
                        wr_gray_sync[t] <= {PTR_W{1'b0}};
                    else
                        wr_gray_sync[t] <= wr_gray_sync[t-1];
                end
            end
        end
    endgenerate

    always_ff @(posedge wr_clk or negedge wr_rst_n) begin
        if (!wr_rst_n) begin
            wr_bin_reg  <= {PTR_W{1'b0}};
            wr_gray_reg <= {PTR_W{1'b0}};
            wr_full_reg <= 1'b0;
        end else begin
            wr_bin_reg  <= wr_bin_next;
            wr_gray_reg <= wr_gray_next;
            wr_full_reg <= wr_full_next;
        end
    end

    always_ff @(posedge rd_clk or negedge rd_rst_n) begin
        if (!rd_rst_n) begin
            rd_bin_reg   <= {PTR_W{1'b0}};
            rd_gray_reg  <= {PTR_W{1'b0}};
            rd_empty_reg <= 1'b1;
        end else begin
            rd_bin_reg   <= rd_bin_next;
            rd_gray_reg  <= rd_gray_next;
            rd_empty_reg <= rd_empty_next;
        end
    end

    always_ff @(posedge wr_clk) begin
        if (wr_fire) begin
            mem[wr_bin_reg[LOG_DEPTH-1:0]] <= wr_data;
        end
    end

endmodule
