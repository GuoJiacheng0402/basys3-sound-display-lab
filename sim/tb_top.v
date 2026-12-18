`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Closed-loop testbench for Top_Student.
//   - PmodMIC3 model: ADCS7476-style SPI ADC (4 leading zeros + 12 bits, MSB first)
//     fed with bias + amp * sin(2*pi*freq*t).
//   - Pmod OLEDrgb model: decodes the SSD1331 SPI stream back into a 96x64 frame
//     buffer and dumps chosen frames to build/sim/*.hex (see scripts/render_frames.py).
// Run with scripts/sim.sh. Plusargs: +disp (display scenario) or +audio (level scenario).
//////////////////////////////////////////////////////////////////////////////////
module tb_top;
    reg clk = 1'b0;
    always #5 clk = ~clk;

    reg  [15:0] sw   = 16'd0;
    reg         btnC = 1'b0;
    wire [15:0] led;
    wire [6:0]  seg;
    wire        dp;
    wire [3:0]  an;
    wire        mic_cs, mic_sclk;
    reg         mic_miso = 1'b0;
    wire        o_cs, o_sdin, o_sclk, o_dcn, o_resn, o_vccen, o_pmoden;

    // 1 ms hold instead of 3 s keeps the reboot test short.
    Top_Student #(.RESET_HOLD_CYCLES(100_000)) dut (
        .clk(clk), .btnC(btnC),
        .J_MIC3_Pin3(mic_miso), .J_MIC3_Pin1(mic_cs), .J_MIC3_Pin4(mic_sclk),
        .JB_cs(o_cs), .JB_sdin(o_sdin), .JB_sclk(o_sclk), .JB_d_cn(o_dcn),
        .JB_resn(o_resn), .JB_vccen(o_vccen), .JB_pmoden(o_pmoden),
        .sw(sw), .led(led), .seg(seg), .dp(dp), .an(an)
    );

    // ------------------------------------------------------------------ ADC model
    real    amp = 0.0, freq = 440.0, bias = 1980.0;
    reg  [15:0] adc_word = 16'd0;
    integer adc_idx = 0;
    integer code;
    real    v;
    always @ (negedge mic_cs) begin
        v    = bias + amp * $sin(6.283185307179586 * freq * $realtime * 1.0e-9);
        code = $rtoi(v + 0.5);
        if (code < 0)    code = 0;
        if (code > 4095) code = 4095;
        adc_word = {4'b0000, code[11:0]};
        adc_idx  = 15;
        #10 mic_miso = adc_word[15];
    end
    always @ (negedge mic_sclk) begin
        if (!mic_cs) begin
            #10;
            if (adc_idx > 0) adc_idx = adc_idx - 1;
            mic_miso = adc_word[adc_idx];
        end
    end

    // ------------------------------------------------------------------ SSD1331 model
    reg [15:0] fb [0:6143];
    reg [15:0] shreg = 16'd0;
    integer    nbits = 0, ptr = 0, i;
    integer    frames_done = 0, resets_seen = 0;
    initial for (i = 0; i < 6144; i = i + 1) fb[i] = 16'h0000;

    always @ (posedge o_sclk) begin
        if (!o_cs) begin
            if (o_dcn) begin
                shreg = {shreg[14:0], o_sdin};
                nbits = nbits + 1;
                if (nbits == 16) begin
                    if (ptr < 6144) fb[ptr] = shreg;
                    ptr   = ptr + 1;
                    nbits = 0;
                end
            end else begin
                ptr   = 0;          // column/row address commands restart the frame
                nbits = 0;
            end
        end
    end
    always @ (negedge o_pmoden) begin   // pmoden = !reset inside Oled_Display
        resets_seen = resets_seen + 1;
        for (i = 0; i < 6144; i = i + 1) fb[i] = 16'h0000;
    end

    reg            dump_req = 1'b0;
    reg [8*48-1:0] dump_name;
    integer        fh;
    always @ (negedge o_dcn) if (ptr > 100) begin
        frames_done = frames_done + 1;
        if (dump_req) begin
            fh = $fopen(dump_name, "w");
            $fwrite(fh, "# ptr=%0d vol=%0d sw=%h led=%h\n", ptr, dut.vol_level, sw, led);
            for (i = 0; i < 6144; i = i + 1) $fwrite(fh, "%h\n", fb[i]);
            $fclose(fh);
            $display("[%5.1f ms] frame %0s  pixels=%0d vol=%0d led=%b", $realtime / 1.0e6, dump_name, ptr, dut.vol_level, led);
            dump_req = 1'b0;
        end
    end

    task grab(input [8*48-1:0] name);
        integer f0;
        begin
            f0 = frames_done;
            wait (frames_done >= f0 + 2);
            dump_name = name;
            dump_req  = 1'b1;
            wait (dump_req == 1'b0);
        end
    endtask

    // ------------------------------------------------------------------ 7-seg decode
    function [7:0] seg2ch(input [6:0] s);
        case (s)
            7'b1000000: seg2ch = "0"; 7'b1111001: seg2ch = "1"; 7'b0100100: seg2ch = "2";
            7'b0110000: seg2ch = "3"; 7'b0011001: seg2ch = "4"; 7'b0010010: seg2ch = "5";
            7'b0000010: seg2ch = "6"; 7'b1111000: seg2ch = "7"; 7'b0000000: seg2ch = "8";
            7'b0010000: seg2ch = "9"; 7'b1111111: seg2ch = " "; default:    seg2ch = "?";
        endcase
    endfunction
    reg [7:0] dig0 = " ", dig1 = " ";
    always @ (posedge clk) begin
        if (an == 4'b1110) dig0 <= seg2ch(seg);
        if (an == 4'b1101) dig1 <= seg2ch(seg);
        if (an == 4'b1111) begin dig0 <= " "; dig1 <= " "; end
    end

    integer errors = 0;
    task expect_level(input [8*24-1:0] tag, input integer lo, input integer hi);
        begin
            #2_000_000;
            if (dut.vol_level >= lo && dut.vol_level <= hi)
                $display("[%5.1f ms] PASS %0s: level=%0d (expected %0d..%0d) leds=%b 7seg='%c%c'",
                         $realtime / 1.0e6, tag, dut.vol_level, lo, hi, led, dig1, dig0);
            else begin
                $display("[%5.1f ms] FAIL %0s: level=%0d (expected %0d..%0d)",
                         $realtime / 1.0e6, tag, dut.vol_level, lo, hi);
                errors = errors + 1;
            end
        end
    endtask

    task hold_btnc;
        integer r0;
        begin
            r0 = resets_seen;
            btnC = 1'b1;
            #1_500_000;                 // 1.5 ms > 1 ms hold time in this testbench
            btnC = 1'b0;
            if (resets_seen > r0 && dut.vol_level == 0)
                $display("[%5.1f ms] PASS reboot: OLED re-initialised, level cleared", $realtime / 1.0e6);
            else begin
                $display("[%5.1f ms] FAIL reboot: resets_seen=%0d level=%0d", $realtime / 1.0e6, resets_seen, dut.vol_level);
                errors = errors + 1;
            end
        end
    endtask

    // ------------------------------------------------------------------ scenarios
    initial begin
        if ($test$plusargs("disp")) begin
            amp = 600.0;
            sw  = 16'h0000; grab("build/sim/mode00_green.hex");
            sw  = 16'h0004; grab("build/sim/mode00_blue.hex");
            sw  = 16'h4000; grab("build/sim/mode01_mic_green.hex");
            sw  = 16'h4006; grab("build/sim/mode01_mic_red_blue.hex");
            sw  = 16'h8000; grab("build/sim/mode10_volume.hex");
            sw  = 16'h8010; grab("build/sim/mode10_volume_border.hex");
            sw  = 16'hC000; grab("build/sim/mode11_volume_thick.hex");
            hold_btnc;
            grab("build/sim/after_reboot.hex");
        end else begin
            sw = 16'h8000;
            amp = 0.0;    #250_000_000; expect_level("silence",        0,  0);
            amp = 30.0;   #220_000_000; expect_level("amp 30",         0,  0);
            amp = 600.0;  #220_000_000; expect_level("amp 600",        7,  7);
            sw  = 16'h8020; #220_000_000; expect_level("amp 600 gain2", 11, 11);
            sw  = 16'h8000;
            amp = 1500.0; #220_000_000; expect_level("amp 1500",      13, 13);
            amp = 0.0;    #305_000_000; expect_level("decay 0.3 s",   10, 11);
            hold_btnc;                   expect_level("after reboot",   0,  0);
        end
        if (errors == 0) $display("ALL CHECKS PASSED");
        else             $display("%0d CHECK(S) FAILED", errors);
        $finish;
    end
endmodule
