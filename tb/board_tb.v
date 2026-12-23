// Exercise the board top through mode-0 SPI, on RTL or a flattened netlist.
`timescale 1ns/1ps
module board_regression;
    reg clk=0, rst_n=0, cs=1, sck=0, mosi=0;
    wire miso, miso_en;
    always #20 clk=~clk;
    top dut(.clk(clk), .rst_n(rst_n), .spi_ss_n(cs), .spi_sck(sck),
            .spi_mosi(mosi), .spi_miso(miso), .spi_miso_en(miso_en),
            .i_gpio_pins(8'd0));

    reg [7:0] reply;
    task transfer(input [7:0] cmd, input [7:0] value);
        reg [15:0] frame;
        integer bitno;
        begin
            frame={cmd,value};
            cs=0; #400;
            if(miso_en !== 1) $fatal(1,"MISO enable missing");
            for(bitno=15; bitno>=0; bitno=bitno-1) begin
                mosi=frame[bitno]; #400; sck=1;
                reply={reply[6:0],miso}; #400; sck=0;
            end
            #400; cs=1; #400;
            if(miso_en !== 0) $fatal(1,"MISO enable did not release");
        end
    endtask

    reg [7:0] params[0:71];
    task load_params;
        integer i;
        begin
            for(i=0;i<72;i=i+1) transfer(i,params[i]);
            for(i=0;i<72;i=i+1) begin
                transfer(8'h78,i); transfer(8'h89,0);
                if(reply !== params[i]) $fatal(1,"parameter readback at %0d",i);
            end
        end
    endtask

    task infer(input [31:0] features, input integer score0, score1);
        integer i;
        reg [31:0] word_read;
        begin
            for(i=0;i<4;i=i+1) transfer(72+i,features[8*i+:8]);
            transfer(8'h70,0); #12000;
            transfer(8'h80,0);
            if(reply !== (score1>score0 ? 6 : 2))
                $fatal(1,"status %h for expected scores %0d %0d",reply,score0,score1);
            for(i=0;i<8;i=i+1) begin
                transfer(8'h81+i,0); word_read[8*(i%4)+:8]=reply;
                if(i%4==3 && word_read !== (i==3 ? score0 : score1))
                    $fatal(1,"read score %0d, expected %0d", $signed(word_read), i==3 ? score0 : score1);
            end
        end
    endtask


    integer fd, count, a, b, c, d, s0, s1, pred, limit;
    initial begin
        #400; rst_n=1; #400;
        $readmemh("params.hex", params);
        load_params;
        fd=$fopen("vectors.txt","r");
        if (!fd) $fatal(1,"missing vectors");
        if (!$value$plusargs("limit=%d",limit)) limit=480;
        for(count=0;count<limit;count=count+1) begin
            if ($fscanf(fd,"%d%d%d%d%d%d%d",a,b,c,d,s0,s1,pred)!=7)
                $fatal(1,"missing test vector");
            infer({d[7:0],c[7:0],b[7:0],a[7:0]},s0,s1);
        end
        $display("PASS: parameter RAM and %0d SPI score pairs",count);
        $finish;
    end
endmodule
