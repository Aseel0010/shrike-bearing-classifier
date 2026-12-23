// Port names match Vicharak's pre-mapped Shrike-Lite GPIO extender project.
(* top *) module top (
    (* iopad_external_pin, clkbuf_inhibit *) input clk,
    (* iopad_external_pin *) output clk_en,
    (* iopad_external_pin *) output pll_en, pll_bypass, pll_clk_selection,
    (* iopad_external_pin *) output [5:0] pll_refdiv,
    (* iopad_external_pin *) output [11:0] pll_fbdiv,
    (* iopad_external_pin *) output [2:0] pll_postdiv1, pll_postdiv2,
    (* iopad_external_pin *) input rst_n, spi_ss_n, spi_sck, spi_mosi,
    (* iopad_external_pin *) output spi_miso, spi_miso_en,
    (* iopad_external_pin *) input [7:0] i_gpio_pins,
    (* iopad_external_pin *) output [7:0] o_gpio_pins, o_gpio_en
);
    assign clk_en = 1'b1;
    // Workshop PLL calculator: 50 MHz * 21 / (1 * 7 * 6) = 25 MHz.
    assign pll_en = 1'b1;
    assign pll_refdiv = 6'd1;
    assign pll_fbdiv = 12'd21;
    assign pll_postdiv1 = 3'd7;
    assign pll_postdiv2 = 3'd6;
    assign pll_bypass = 1'b0;
    assign pll_clk_selection = 1'b0;
    // The template exposes eight additional pins. Leave their drivers off.
    assign o_gpio_pins = 8'b0;
    assign o_gpio_en = 8'b0;

    reg [1:0] reset_pipe;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) reset_pipe <= 2'b11;
        else reset_pipe <= {reset_pipe[0], 1'b0};
    end
    spi_target controller (.clk(clk), .reset(reset_pipe[1]),
        .cs_n(spi_ss_n), .sck(spi_sck), .mosi(spi_mosi),
        .miso(spi_miso), .miso_en(spi_miso_en));
endmodule
