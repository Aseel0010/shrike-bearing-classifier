// Internal top level for simulation/integration. SPI mode 0, MSB first.
module spi_target (
    input clk, reset, cs_n, sck, mosi,
    output reg miso,
    output miso_en
);
    reg [1:0] cs_sync, data_sync;
    reg [2:0] clock_sync;
    wire rising = clock_sync[1] && !clock_sync[2];
    wire falling = !clock_sync[1] && clock_sync[2];
    assign miso_en = !cs_n && !reset;

    reg [4:0] count;
    reg [7:0] rx, command, tx;
    wire [7:0] received = {rx[6:0], data_sync[1]};
    wire complete = !cs_sync[1] && rising && count == 15;
    wire busy, done, prediction;
    wire signed [31:0] score0, score1;
    wire start = complete && command == 8'h70 && !busy;
    wire write_en = complete && command < 76 && !busy;
    reg valid;
    reg [6:0] read_address;
    wire [7:0] stored_parameter;
    accelerator core (.clk(clk), .reset(reset), .start(start), .write_en(write_en),
        .stored_parameter(stored_parameter), .address(write_en ? command[6:0] : read_address), .write_data(received), .busy(busy), .done(done),
        .score0(score0), .score1(score1), .prediction(prediction));

    always @(posedge clk) begin
        if (reset) begin
            cs_sync <= 3;
            data_sync <= 0;
            clock_sync <= 0;
            count <= 0;
            rx <= 0;
            tx <= 0;
            command <= 0;
            miso <= 0;
            valid <= 0;
        end else begin
            cs_sync <= {cs_sync[0], cs_n};
            data_sync <= {data_sync[0], mosi};
            clock_sync <= {clock_sync[1:0], sck};
            if (complete && command == 8'h78) read_address <= received[6:0];
            if (start) valid <= 0;
            else if (done) valid <= 1;
            if (cs_sync[1]) begin
                count <= 0;
                miso <= 0;
            end else if (rising && count < 16) begin
                count <= count + 1'b1;
                rx <= received;
                if (count == 7) begin
                    command <= received;
                    case (received)
                        8'h80: tx <= {5'd0,prediction,valid,busy};
                        8'h81: tx <= score0[7:0];
                        8'h82: tx <= score0[15:8];
                        8'h83: tx <= score0[23:16];
                        8'h84: tx <= score0[31:24];
                        8'h85: tx <= score1[7:0];
                        8'h86: tx <= score1[15:8];
                        8'h87: tx <= score1[23:16];
                        8'h88: tx <= score1[31:24];
                        // A preceding 0x78 frame selects the idle RAM address.
                        8'h89: tx <= stored_parameter;
                        8'h8a: tx <= 8'hb1;
                        default: tx <= 0;
                    endcase
                end
            end else if (falling && count >= 8 && count < 16) begin
                miso <= tx[7];
                tx <= {tx[6:0],1'b0};
            end
        end
    end
endmodule
// Each neuron occupies 12 bytes: four signed 16-bit Q12 weights and a
// signed little-endian bias. Only coefficients fitting signed 14 bits and
// accumulator bounds checked by the exporter are supported.
module accelerator(input clk, reset, start, write_en, input [6:0] address,
    input [7:0] write_data, output [7:0] stored_parameter, output busy,
    output reg done, output signed [31:0] score0, score1, output reg prediction);
    localparam IDLE=0, BIAS=1, LOW=2, HIGH=3, MAC=4, STORE=5;
    reg [2:0] state, neuron, bit_index;
    reg [1:0] index;
    reg [6:0] base;
    reg signed [22:0] acc, shifted, first_score, second_score;
    reg [7:0] multiplier, low_byte;
    reg [7:0] inputs [0:3], hidden [0:3];
    wire [6:0] read_addr = state == IDLE ? address :
        state == BIAS ? base + {5'b00010, ~index} :
        base + {4'b0,index,(state == HIGH)};
    (* ram_style="distributed" *) reg [7:0] ram [0:127];
    assign stored_parameter = ram[read_addr];
    always @(posedge clk)
        if (write_en && address < 72) ram[read_addr] <= write_data;
    assign score0 = first_score;
    assign score1 = second_score;
    assign busy = state != IDLE;
    wire [8:0] rounded = {1'b0,acc[20:13]} + acc[12];
    always @(posedge clk) begin
        if (reset) begin
            state <= IDLE;
            done <= 0;
            prediction <= 0;
        end else begin
            done <= 0;
            case (state)
            IDLE: begin
                if (write_en && address >= 72) inputs[address[1:0]] <= write_data;
                if (start) begin
                    base <= 0;
                    neuron <= 0;
                    index <= 0;
                    state <= BIAS;
                end
            end
            BIAS: begin
                acc <= {acc[14:0], stored_parameter};
                index <= index + 1'b1;
                if (index == 3) state <= LOW;
            end
            LOW: begin
                low_byte <= stored_parameter;
                state <= HIGH;
            end
            HIGH: begin
                shifted <= $signed({stored_parameter[5:0],low_byte});
                multiplier <= neuron[2] ? hidden[index] : inputs[index];
                bit_index <= 0;
                state <= MAC;
            end
            MAC: begin
                if (multiplier[0])
                    acc <= bit_index == 7 ? acc - shifted : acc + shifted;
                shifted <= shifted << 1;
                multiplier <= multiplier >> 1;
                bit_index <= bit_index + 1'b1;
                if (bit_index == 7) begin
                    index <= index + 1'b1;
                    state <= index == 3 ? STORE : LOW;
                end
            end
            STORE: begin
                if (!neuron[2]) hidden[neuron[1:0]] <= acc[22] ? 0 :
                    acc[21] || rounded >= 127 ? 127 : rounded[7:0];
                if (neuron == 4) first_score <= acc;
                if (neuron == 5) begin
                    second_score <= acc;
                    prediction <= acc > first_score;
                    done <= 1;
                    state <= IDLE;
                end else begin
                    base <= base + 12;
                    neuron <= neuron + 1'b1;
                    state <= BIAS;
                end
            end
            endcase
        end
    end
endmodule
