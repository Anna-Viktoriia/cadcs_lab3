// ============================================================================
// i2c_slave.v - I2C Slave (приймач), Verilog-2001
//
// Ведений пристрій з однією 8-бітною коміркою пам'яті. Розпізнає умови
// START/STOP, приймає байт адреси, відповідає ACK лише на власну адресу
// SLAVE_ADDR, при записі приймає байт даних (ACK після кожного байта) і
// зберігає його в data_reg, при читанні видає вміст data_reg.
// Лінії SCL/SDA дискретизуються системним тактом clk (у CLK/SCL разів
// частіше за SCL) через 2-тригерний синхронізатор; фронти SCL і зміни SDA
// виявляються порівнянням двох послідовних відліків.
// ============================================================================
`timescale 1ns/1ps
module i2c_slave #(
    parameter [6:0] SLAVE_ADDR = 7'h26      // власна адреса (варіант 26)
)(
    input  wire       clk,        // системний такт (>= 8 x f_SCL)
    input  wire       rst,        // синхронне скидання, активний рівень 1
    input  wire       scl,        // лінія SCL (лише читання)
    inout  wire       sda,        // лінія SDA (open-drain)
    output reg  [7:0] rx_data,    // останній прийнятий байт даних
    output reg        rx_valid,   // імпульс 1 такт - прийнято новий байт
    output reg  [7:0] data_reg    // комірка пам'яті веденого
);
    // ---- синхронізатор і детектор фронтів ----
    reg [2:0] scl_s, sda_s;                       // [0] - найновіший відлік
    always @(posedge clk) begin
        if (rst) begin                             // шина у спокої - обидві лінії 1
            scl_s <= 3'b111;
            sda_s <= 3'b111;
        end else begin
            scl_s <= {scl_s[1:0], scl};
            sda_s <= {sda_s[1:0], sda};
        end
    end
    wire scl_h    = scl_s[1];
    wire sda_h    = sda_s[1];
    wire scl_rise = (scl_s[2:1] == 2'b01);
    wire scl_fall = (scl_s[2:1] == 2'b10);
    wire start_det = scl_h && (sda_s[2:1] == 2'b10);   // SDA 1->0 при SCL=1
    wire stop_det  = scl_h && (sda_s[2:1] == 2'b01);   // SDA 0->1 при SCL=1

    // ---- стани ----
    localparam [2:0] S_IDLE  = 3'd0,  // очікування START
                     S_ADDR  = 3'd1,  // прийом байта адреси
                     S_AACK  = 3'd2,  // видача ACK на адресу
                     S_RX    = 3'd3,  // прийом байта даних (запис майстром)
                     S_RACK  = 3'd4,  // видача ACK на прийнятий байт
                     S_TX    = 3'd5,  // видача байта даних (читання майстром)
                     S_WACK  = 3'd6;  // очікування ACK/NACK від майстра

    reg [2:0] state;
    reg [7:0] sh;                     // зсувний регістр прийому
    reg [7:0] tsh;                    // зсувний регістр передачі
    reg [3:0] bitcnt;                 // кількість прийнятих/переданих біт
    reg       rw;                     // біт R/W з байта адреси
    reg       sda_drive;              // 1 - притягти SDA до 0

    assign sda = sda_drive ? 1'b0 : 1'bz;

    always @(posedge clk) begin
        rx_valid <= 1'b0;
        if (rst) begin
            state <= S_IDLE; sh <= 8'd0; tsh <= 8'd0; bitcnt <= 4'd0; rw <= 1'b0;
            sda_drive <= 1'b0; rx_data <= 8'd0; data_reg <= 8'd0;
        end else if (start_det) begin                // (повторний) START
            state <= S_ADDR; bitcnt <= 4'd0; sda_drive <= 1'b0;
        end else if (stop_det) begin                 // STOP - шина вільна
            state <= S_IDLE; sda_drive <= 1'b0;
        end else if (scl_rise) begin                 // фронт SCL: читаємо SDA
            if (state == S_ADDR || state == S_RX) begin
                sh <= {sh[6:0], sda_h}; bitcnt <= bitcnt + 4'd1;
            end
        end else if (scl_fall) begin                 // спад SCL: змінюємо SDA
            case (state)
            S_ADDR: if (bitcnt == 4'd8) begin
                if (sh[7:1] == SLAVE_ADDR) begin     // наша адреса - ACK
                    rw <= sh[0]; sda_drive <= 1'b1; state <= S_AACK;
                end else begin                       // чужа адреса - мовчимо
                    state <= S_IDLE;
                end
            end
            S_AACK: if (rw) begin                    // читання: видаємо біт 7
                tsh <= data_reg; sda_drive <= ~data_reg[7];
                bitcnt <= 4'd1; state <= S_TX;
            end else begin                           // запис: готуємось приймати
                sda_drive <= 1'b0; bitcnt <= 4'd0; state <= S_RX;
            end
            S_RX: if (bitcnt == 4'd8) begin          // байт прийнято - ACK
                data_reg <= sh; rx_data <= sh; rx_valid <= 1'b1;
                sda_drive <= 1'b1; state <= S_RACK;
            end
            S_RACK: begin                            // відпускаємо SDA
                sda_drive <= 1'b0; bitcnt <= 4'd0; state <= S_RX;
            end
            S_TX: if (bitcnt == 4'd8) begin          // байт передано
                sda_drive <= 1'b0; state <= S_WACK;
            end else begin                           // наступний біт
                sda_drive <= ~tsh[6]; tsh <= {tsh[6:0], 1'b0};
                bitcnt <= bitcnt + 4'd1;
            end
            S_WACK: state <= S_IDLE;                 // один байт на читання
            default: state <= S_IDLE;
            endcase
        end
    end
endmodule
