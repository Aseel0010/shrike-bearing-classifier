// Add this observer as a second simulation root alongside board_regression.
`timescale 1ns/1ps
module spi_trace;
    `define ctrl board_regression.dut.controller
    initial begin
        wait (`ctrl.start === 1'b1);
        $display("ACCEPT %0d",$time);
        wait (`ctrl.valid === 1'b1);
        $display("VALID %0d",$time);
    end
    wire [7:0] signals =
        {board_regression.clk,board_regression.cs,board_regression.sck,
         board_regression.mosi,`ctrl.start,`ctrl.busy,`ctrl.done,`ctrl.valid};
    initial $monitor("TRACE %0d %b",$time,signals);
endmodule
