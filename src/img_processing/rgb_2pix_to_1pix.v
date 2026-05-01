module rgb_2pix_to_1pix #(
    parameter HFP  = 13'd88,
    parameter HSP  = 13'd44,
    parameter HACT = 13'd1920,
    parameter HBP  = 13'd148,
    parameter VFP  = 13'd4,
    parameter VSP  = 13'd5,
    parameter VACT = 13'd1080,
    parameter VBP  = 13'd36
) (
    input  wire        in_clk,
    input  wire        out_clk,
    input  wire        rst_n,
    input  wire        in_vs,
    input  wire        in_hs,
    input  wire        in_de,
    input  wire        in_valid,
    input  wire [47:0] in_datax2,
    output reg         out_vs,
    output reg         out_hs,
    output reg         out_de,
    output reg         out_valid,
    output reg [23:0]  out_data
);

localparam FIFO_DEPTH = 2048;
localparam H_TOTAL    = HFP + HSP + HACT + HBP;
localparam V_TOTAL    = VFP + VSP + VACT + VBP;
localparam H_SYNC_END = HSP;
localparam H_ACT_STA  = HSP + HBP;
localparam H_ACT_END  = HSP + HBP + HACT;
localparam V_SYNC_END = VSP;
localparam V_ACT_STA  = VSP + VBP;
localparam V_ACT_END  = VSP + VBP + VACT;

wire [50:0] fifo_rd_data;
wire [11:0] fifo_wr_usedw;
wire [11:0] fifo_rd_usedw;
wire        fifo_full;
wire        fifo_empty;
reg         fifo_rd_en = 1'b0;
wire        pix_wr_fire;

reg         in_vs_d1 = 1'b0;
reg         frame_toggle_in = 1'b0;
reg         frame_toggle_sync0 = 1'b0;
reg         frame_toggle_sync1 = 1'b0;
reg         frame_toggle_sync2 = 1'b0;
wire        frame_restart_req;

reg  [12:0] h_cnt = 13'd0;
reg  [12:0] v_cnt = 13'd0;
reg         timing_run = 1'b0;
reg         de_phase = 1'b0;
reg  [47:0] curr_word = 48'd0;
reg  [47:0] next_word = 48'd0;
reg         curr_valid = 1'b0;
reg         next_valid = 1'b0;
reg         curr_vs = 1'b0;
reg         curr_hs = 1'b0;
reg         next_vs = 1'b0;
reg         next_hs = 1'b0;
reg         curr_is_first = 1'b0;
reg         next_is_first = 1'b0;

wire active_area;
wire need_new_word;
wire can_prefetch;

assign pix_wr_fire       = in_valid & in_de & ~fifo_full;
assign frame_restart_req = frame_toggle_sync1 ^ frame_toggle_sync2;
assign active_area       = (h_cnt >= H_ACT_STA) && (h_cnt < H_ACT_END) &&
                           (v_cnt >= V_ACT_STA) && (v_cnt < V_ACT_END);
assign need_new_word     = active_area && (de_phase == 1'b0);
assign can_prefetch      = (!curr_valid) || (!next_valid);

always @(posedge in_clk or negedge rst_n) begin
    if (!rst_n) begin
        in_vs_d1        <= 1'b0;
        frame_toggle_in <= 1'b0;
    end else begin
        in_vs_d1 <= in_vs;
        if (~in_vs_d1 & in_vs) begin
            frame_toggle_in <= ~frame_toggle_in;
        end
    end
end

DC_FIFO #(
    .FIFO_MODE  ("Normal"),
    .DATA_WIDTH (51),
    .FIFO_DEPTH (FIFO_DEPTH)
) u_ratio_fifo (
    .Reset   (~rst_n),
    .WrClk   (in_clk),
    .WrEn    (pix_wr_fire),
    .WrDNum  (fifo_wr_usedw),
    .WrFull  (fifo_full),
    .WrData  ({in_vs, in_hs, in_de, in_datax2}),
    .RdClk   (out_clk),
    .RdEn    (fifo_rd_en),
    .RdDNum  (fifo_rd_usedw),
    .RdEmpty (fifo_empty),
    .DataVal (),
    .RdData  (fifo_rd_data)
);

always @(posedge out_clk or negedge rst_n) begin
    if (!rst_n) begin
        frame_toggle_sync0 <= 1'b0;
        frame_toggle_sync1 <= 1'b0;
        frame_toggle_sync2 <= 1'b0;
    end else begin
        frame_toggle_sync0 <= frame_toggle_in;
        frame_toggle_sync1 <= frame_toggle_sync0;
        frame_toggle_sync2 <= frame_toggle_sync1;
    end
end

always @(posedge out_clk or negedge rst_n) begin
    if (!rst_n) begin
        h_cnt         <= 13'd0;
        v_cnt         <= 13'd0;
        timing_run    <= 1'b0;
        de_phase      <= 1'b0;
        curr_word     <= 48'd0;
        next_word     <= 48'd0;
        curr_valid    <= 1'b0;
        next_valid    <= 1'b0;
        curr_vs       <= 1'b0;
        curr_hs       <= 1'b0;
        next_vs       <= 1'b0;
        next_hs       <= 1'b0;
        curr_is_first <= 1'b0;
        next_is_first <= 1'b0;
        fifo_rd_en    <= 1'b0;
        out_vs        <= 1'b0;
        out_hs        <= 1'b0;
        out_de        <= 1'b0;
        out_valid     <= 1'b0;
        out_data      <= 24'd0;
    end else begin
        fifo_rd_en <= 1'b0;

        if (frame_restart_req) begin
            timing_run    <= 1'b1;
            h_cnt         <= 13'd0;
            v_cnt         <= 13'd0;
            de_phase      <= 1'b0;
            curr_valid    <= 1'b0;
            next_valid    <= 1'b0;
            curr_is_first <= 1'b0;
            next_is_first <= 1'b0;
        end else if (timing_run) begin
            if (h_cnt == H_TOTAL - 1) begin
                h_cnt <= 13'd0;
                if (v_cnt == V_TOTAL - 1) begin
                    v_cnt <= 13'd0;
                end else begin
                    v_cnt <= v_cnt + 1'b1;
                end
            end else begin
                h_cnt <= h_cnt + 1'b1;
            end
        end

        if (can_prefetch && !fifo_empty) begin
            fifo_rd_en <= 1'b1;
            if (!curr_valid) begin
                curr_word     <= fifo_rd_data[47:0];
                curr_vs       <= fifo_rd_data[50];
                curr_hs       <= fifo_rd_data[49];
                curr_valid    <= fifo_rd_data[48];
                curr_is_first <= 1'b1;
            end else if (!next_valid) begin
                next_word     <= fifo_rd_data[47:0];
                next_vs       <= fifo_rd_data[50];
                next_hs       <= fifo_rd_data[49];
                next_valid    <= fifo_rd_data[48];
                next_is_first <= 1'b1;
            end
        end

        out_vs <= timing_run && (v_cnt < V_SYNC_END);
        out_hs <= timing_run && (h_cnt < H_SYNC_END);
        out_de <= timing_run && active_area;

        if (timing_run && active_area) begin
            out_valid <= 1'b1;

            if (need_new_word) begin
                if (!curr_valid && next_valid) begin
                    curr_word     <= next_word;
                    curr_vs       <= next_vs;
                    curr_hs       <= next_hs;
                    curr_valid    <= next_valid;
                    curr_is_first <= next_is_first;
                    next_valid    <= 1'b0;
                end

                if (curr_valid) begin
                    out_data <= curr_word[23:0];
                end else begin
                    out_data <= 24'd0;
                end
            end else begin
                if (curr_valid) begin
                    out_data <= curr_word[47:24];
                end else begin
                    out_data <= 24'd0;
                end

                if (curr_valid) begin
                    if (next_valid) begin
                        curr_word     <= next_word;
                        curr_vs       <= next_vs;
                        curr_hs       <= next_hs;
                        curr_valid    <= next_valid;
                        curr_is_first <= next_is_first;
                        next_valid    <= 1'b0;
                    end else begin
                        curr_valid <= 1'b0;
                    end
                end
            end

            de_phase <= ~de_phase;
        end else begin
            out_valid <= 1'b0;
            out_data  <= 24'd0;
            de_phase  <= 1'b0;
        end
    end
end

endmodule
