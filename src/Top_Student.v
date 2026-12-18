`timescale 1ns / 1ps

module clk_div_toggle #(
    parameter integer HALF_PERIOD = 8
) (
    input      clk,
    output reg clk_out = 1'b0,
    output reg rise_en = 1'b0
);
    reg [23:0] cnt = 24'd0;

    always @ (posedge clk) begin
        if (cnt >= HALF_PERIOD - 1) begin
            cnt     <= 24'd0;
            clk_out <= ~clk_out;
            rise_en <= ~clk_out;
        end else begin
            cnt     <= cnt + 24'd1;
            rise_en <= 1'b0;
        end
    end
endmodule

module seg7_hex (
    input      [3:0] val,
    output reg [6:0] seg
);
    always @ (*) begin
        case (val)
            4'd0:    seg = 7'b1000000;
            4'd1:    seg = 7'b1111001;
            4'd2:    seg = 7'b0100100;
            4'd3:    seg = 7'b0110000;
            4'd4:    seg = 7'b0011001;
            4'd5:    seg = 7'b0010010;
            4'd6:    seg = 7'b0000010;
            4'd7:    seg = 7'b1111000;
            4'd8:    seg = 7'b0000000;
            4'd9:    seg = 7'b0010000;
            default: seg = 7'b1111111;
        endcase
    end
endmodule

module Top_Student (
    input             clk,
    input             J_MIC3_Pin3,
    output            J_MIC3_Pin1,
    output            J_MIC3_Pin4,
    output            JB_cs,
    output            JB_sdin,
    output            JB_sclk,
    output            JB_d_cn,
    output            JB_resn,
    output            JB_vccen,
    output            JB_pmoden,
    input      [15:0] sw,
    output reg [15:0] led = 16'd0,
    output reg [6:0]  seg = 7'b1111111,
    output            dp,
    output reg [3:0]  an  = 4'b1111
);
    wire clk20k;
    wire rise_20k;
    wire clk6p25m;
    wire rise_6p25m;

    clk_div_toggle #(.HALF_PERIOD(2500)) u_clk20k (
        .clk     (clk),
        .clk_out (clk20k),
        .rise_en (rise_20k)
    );

    clk_div_toggle #(.HALF_PERIOD(8)) u_clk6p25m (
        .clk     (clk),
        .clk_out (clk6p25m),
        .rise_en (rise_6p25m)
    );

    wire [11:0] mic_in;

    Audio_Capture u_mic (
        .CLK      (clk),
        .cs       (clk20k),
        .MISO     (J_MIC3_Pin3),
        .clk_samp (J_MIC3_Pin1),
        .sclk     (J_MIC3_Pin4),
        .sample   (mic_in)
    );

    wire        frame_begin;
    wire        sending_pixels;
    wire        sample_pixel;
    wire [12:0] pixel_index;
    wire [4:0]  teststate;
    reg  [15:0] oled_data = 16'h07E0;

    Oled_Display u_oled (
        .clk            (clk6p25m),
        .reset          (1'b0),
        .frame_begin    (frame_begin),
        .sending_pixels (sending_pixels),
        .sample_pixel   (sample_pixel),
        .pixel_index    (pixel_index),
        .pixel_data     (oled_data),
        .cs             (JB_cs),
        .sdin           (JB_sdin),
        .sclk           (JB_sclk),
        .d_cn           (JB_d_cn),
        .resn           (JB_resn),
        .vccen          (JB_vccen),
        .pmoden         (JB_pmoden),
        .teststate      (teststate)
    );

    reg [15:0] sw_s0 = 16'd0;
    reg [15:0] sw_s1 = 16'd0;
    always @ (posedge clk) begin
        sw_s0 <= sw;
        sw_s1 <= sw_s0;
    end

    reg        samp_d0   = 1'b0;
    reg        samp_d1   = 1'b0;
    reg [11:0] mic_sync  = 12'h800;
    reg [11:0] mic_10hz  = 12'h800;
    reg [23:0] cnt_10hz  = 24'd0;

    reg [19:0] dc_acc    = 20'h80000;
    reg [10:0] win_cnt   = 11'd0;
    reg [11:0] peak_cur  = 12'd0;
    reg [11:0] peak_hold = 12'd0;
    reg [4:0]  vol_level = 5'd0;

    wire [11:0] dc_est   = dc_acc[19:8];
    wire signed [12:0] diff_s = $signed({1'b0, mic_in}) - $signed({1'b0, dc_est});
    wire [11:0] abs_amp  = diff_s[12] ? (~diff_s[11:0] + 12'd1) : diff_s[11:0];
    wire [12:0] scaled_amp = sw_s1[5] ? {peak_hold, 1'b0} : {1'b0, peak_hold};

    always @ (posedge clk) begin
        samp_d0 <= rise_20k;
        samp_d1 <= samp_d0;

        if (samp_d1) begin
            mic_sync <= mic_in;
            dc_acc   <= dc_acc + {{8{diff_s[12]}}, diff_s[11:0]};

            if (win_cnt == 11'd1999) begin
                win_cnt   <= 11'd0;
                peak_hold <= (abs_amp > peak_cur) ? abs_amp : peak_cur;
                peak_cur  <= 12'd0;
            end else begin
                win_cnt <= win_cnt + 11'd1;
                if (abs_amp > peak_cur) begin
                    peak_cur <= abs_amp;
                end
            end
        end

        if (cnt_10hz >= 24'd9_999_999) begin
            cnt_10hz <= 24'd0;
            mic_10hz <= mic_sync;
        end else begin
            cnt_10hz <= cnt_10hz + 24'd1;
        end
    end

    always @ (posedge clk) begin
        if (scaled_amp < 13'd40)       vol_level <= 5'd0;
        else if (scaled_amp < 13'd100) vol_level <= 5'd1;
        else if (scaled_amp < 13'd170) vol_level <= 5'd2;
        else if (scaled_amp < 13'd250) vol_level <= 5'd3;
        else if (scaled_amp < 13'd340) vol_level <= 5'd4;
        else if (scaled_amp < 13'd440) vol_level <= 5'd5;
        else if (scaled_amp < 13'd550) vol_level <= 5'd6;
        else if (scaled_amp < 13'd670) vol_level <= 5'd7;
        else if (scaled_amp < 13'd800) vol_level <= 5'd8;
        else if (scaled_amp < 13'd940) vol_level <= 5'd9;
        else if (scaled_amp < 13'd1090) vol_level <= 5'd10;
        else if (scaled_amp < 13'd1250) vol_level <= 5'd11;
        else if (scaled_amp < 13'd1420) vol_level <= 5'd12;
        else if (scaled_amp < 13'd1600) vol_level <= 5'd13;
        else if (scaled_amp < 13'd1790) vol_level <= 5'd14;
        else if (scaled_amp < 13'd1960) vol_level <= 5'd15;
        else                            vol_level <= 5'd16;
    end

    wire [15:0] therm_led = (vol_level == 5'd16) ? 16'hFFFF : ((16'd1 << vol_level) - 16'd1);
    wire [11:0] raw_led   = sw_s1[0] ? mic_10hz : mic_sync;

    always @ (posedge clk) begin
        case (sw_s1[15:14])
            2'b00:   led <= {4'd0, raw_led};
            2'b01:   led <= {4'd0, raw_led};
            default: led <= therm_led;
        endcase
    end

    reg [12:0] pidx_r = 13'd0;
    always @ (posedge clk) begin
        pidx_r <= pixel_index;
    end

    wire [7:0]  q32    = pidx_r[12:5];
    wire [4:0]  r32    = pidx_r[4:0];
    wire [18:0] q32_m  = q32 * 11'd683;
    wire [5:0]  py     = q32_m[16:11];
    wire [1:0]  rem3   = q32 - ({py, 1'b0} + py);
    wire [6:0]  px     = {rem3, r32};

    reg [6:0] px_r = 7'd0;
    reg [5:0] py_r = 6'd0;
    always @ (posedge clk) begin
        px_r <= px;
        py_r <= py;
    end

    wire [5:0]  dy_bar   = py_r - 6'd8;
    wire [16:0] dy_m     = dy_bar * 11'd683;
    wire [3:0]  bar_top  = dy_m[14:11];
    wire [1:0]  bar_rem  = dy_bar - ({bar_top, 1'b0} + bar_top);
    wire [3:0]  bar_idx  = 4'd15 - bar_top;
    wire        in_bar   = (px_r >= 7'd40) && (px_r <= 7'd55) &&
                           (py_r >= 6'd8)  && (py_r <= 6'd54) &&
                           (bar_rem < 2'd2);
    wire        bar_lit  = ({1'b0, bar_idx} < vol_level);
    wire [15:0] bar_col  = (bar_idx <= 4'd4)  ? 16'h07E0 :
                           (bar_idx <= 4'd10) ? 16'hFFE0 : 16'hF800;

    wire [1:0]  b_width  = (sw_s1[15:14] == 2'b11) ? 2'd3 : (sw_s1[4] ? 2'd1 : 2'd0);
    wire        in_bord  = (b_width != 2'd0) && (
                           (px_r < b_width) || (px_r >= (7'd96 - b_width)) ||
                           (py_r < b_width) || (py_r >= (6'd64 - b_width)));

    reg [15:0] solid_col;
    always @ (*) begin
        case (sw_s1[3:1])
            3'b000:  solid_col = 16'h07E0;
            3'b001:  solid_col = 16'hF800;
            3'b010:  solid_col = 16'h001F;
            3'b011:  solid_col = 16'hFFE0;
            3'b100:  solid_col = 16'h07FF;
            3'b101:  solid_col = 16'hF81F;
            3'b110:  solid_col = 16'hFFFF;
            default: solid_col = 16'h0000;
        endcase
    end

    reg [15:0] c1_col;
    always @ (*) begin
        case (sw_s1[2:1])
            2'b00:   c1_col = {5'd0, mic_sync[11:6], 5'd0};
            2'b01:   c1_col = {mic_sync[11:7], 6'd0, 5'd0};
            2'b10:   c1_col = {5'd0, 6'd0, mic_sync[11:7]};
            default: c1_col = {mic_sync[11:7], 6'd0, mic_sync[11:7]};
        endcase
    end

    always @ (posedge clk) begin
        case (sw_s1[15:14])
            2'b00: oled_data <= solid_col;
            2'b01: oled_data <= c1_col;
            default: begin
                if (in_bord) begin
                    oled_data <= 16'hFFFF;
                end else if (in_bar) begin
                    oled_data <= bar_lit ? bar_col : 16'h1082;
                end else begin
                    oled_data <= 16'h0000;
                end
            end
        endcase
    end

    reg [15:0] seg_cnt = 16'd0;
    reg        seg_sel = 1'b0;
    always @ (posedge clk) begin
        seg_cnt <= seg_cnt + 16'd1;
        if (seg_cnt == 16'hFFFF) begin
            seg_sel <= ~seg_sel;
        end
    end

    wire [3:0] d_tens = (vol_level >= 5'd10) ? 4'd1 : 4'd0;
    wire [3:0] d_ones = (vol_level >= 5'd10) ? (vol_level - 5'd10) : vol_level[3:0];
    wire [6:0] s_tens;
    wire [6:0] s_ones;
    seg7_hex u_st (.val(d_tens), .seg(s_tens));
    seg7_hex u_so (.val(d_ones), .seg(s_ones));

    always @ (posedge clk) begin
        if (sw_s1[15:14] == 2'b00 || sw_s1[15:14] == 2'b01) begin
            an  <= 4'b1111;
            seg <= 7'b1111111;
        end else if (seg_sel == 1'b0) begin
            an  <= 4'b1110;
            seg <= s_ones;
        end else begin
            an  <= 4'b1101;
            seg <= s_tens;
        end
    end

    assign dp = 1'b1;
endmodule
