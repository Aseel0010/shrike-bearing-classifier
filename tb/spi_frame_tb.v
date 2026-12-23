// Run against the frozen SPI target. All times in ns.
`timescale 1ns/1ps
module spi_frame_tb;
    reg clk=0,reset=1,cs=1,sck=0,mosi=0;
    wire miso,oe;
    always #20 clk=~clk;
    spi_target dut(clk,reset,cs,sck,mosi,miso,oe);
    reg [15:0] rx;
    task frame(input [15:0] payload,input integer bits,input integer halfperiod);
        integer i;
        begin
            rx=0; cs=0; #200;
            for(i=15;i>=16-bits;i=i-1) begin
                mosi=payload[i]; #(halfperiod); sck=1;
                rx={rx[14:0],miso}; #(halfperiod); sck=0;
            end
            #200; cs=1; #200;
            if(oe!==0) $fatal(1,"CS release");
        end
    endtask
    integer phase,bits;
    initial begin
        #220; reset=0;
        for(phase=0;phase<40;phase=phase+1) begin
            #1;
            frame(16'h003c,16,250);
            for(bits=1;bits<16;bits=bits+1) begin
                frame(16'h00ff,bits,250);
                frame(16'h7800,16,250);
                frame(16'h8900,16,250);
                if(rx[7:0]!==8'h3c) $fatal(1,"partial write %d",bits);
            end
            frame(16'h8a00,16,250);
            if(rx[7:0]!==8'hb1) $fatal(1,"image ID");
        end
        $display("PASS truncated frames and phase offsets"); $finish;
    end
endmodule
