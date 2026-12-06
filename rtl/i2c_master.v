// ============================================================================
// i2c_master.v - I2C Master (передавач/ініціатор обміну), Verilog-2001
// Варіант 26: протокол I2C, мова Verilog.
//
// Майстер генерує тактовий сигнал SCL, умови START/STOP, передає байт адреси
// (7 біт + R/W), після чого або записує один байт даних (W), або читає один
// байт від веденого пристрою (R) і відповідає NACK. Лінії SCL і SDA - відкритий
// стік: модуль лише притягує їх до 0, а логічну 1 забезпечують резистори
// підтяжки (pull-up) на шині.
//
// Кожен біт на шині ділиться на 4 чверті (q = 0..3) тривалістю DIV тактів clk:
//   q0: SCL=0, виставляємо SDA (дані змінюються лише при низькому SCL)
//   q1: SCL=1 (відпускаємо лінію, підтяжка піднімає її)
//   q2: SCL=1, середина високого рівня - момент читання SDA
//   q3: SCL=0
// ============================================================================
`timescale 1ns/1ps
module i2c_master #(
    parameter integer CLK_FREQ = 50_000_000,   // частота системного такту, Гц
    parameter integer I2C_FREQ = 100_000       // частота SCL (Standard-mode), Гц
)(
    input  wire       clk,        // системний такт
    input  wire       rst,        // синхронне скидання, активний рівень 1
    input  wire       start,      // імпульс запуску транзакції (1 такт)
    input  wire       rw,         // 0 - запис байта, 1 - читання байта
    input  wire [6:0] addr,       // 7-бітна адреса веденого пристрою
    input  wire [7:0] wdata,      // байт для запису
    output reg  [7:0] rdata,      // прочитаний байт (дійсний після done)
    output reg        busy,       // 1 - транзакція триває
    output reg        done,       // імпульс 1 такт - транзакцію завершено
    output reg        ack_error,  // 1 - ведений не підтвердив (NACK)
    inout  wire       scl,        // лінія тактування I2C (open-drain)
    inout  wire       sda         // лінія даних I2C (open-drain)
);
    // ---- дільник частоти: тік на кожну чверть періоду SCL ----
    localparam integer DIV = CLK_FREQ / (4 * I2C_FREQ);   // 125 при 50 МГц/100 кГц

    reg [15:0] div_cnt;                 // лічильник тактів у межах чверті
    wire       tick = (div_cnt == DIV - 1);

    // ---- стани скінченного автомата (FSM) ----
    localparam [3:0] S_IDLE  = 4'd0,    // шина вільна, очікування start
                     S_START = 4'd1,    // формування умови START
                     S_ADDR  = 4'd2,    // передача 7 біт адреси + R/W
                     S_ACK1  = 4'd3,    // прийом ACK на адресу
                     S_WRITE = 4'd4,    // передача байта даних
                     S_ACK2  = 4'd5,    // прийом ACK на дані
                     S_READ  = 4'd6,    // прийом байта даних від веденого
                     S_MNACK = 4'd7,    // NACK майстра (кінець читання)
                     S_STOP  = 4'd8;    // формування умови STOP

    reg [3:0] state;
    reg [1:0] q;                        // номер чверті біта
    reg [7:0] sh;                       // зсувний регістр (передача/прийом)
    reg [2:0] bitcnt;                   // лічильник біт у байті (7..0)
    reg       rw_r;                     // збережений напрям обміну
    reg [7:0] wdata_r;                  // збережений байт для запису
    reg       ack_bit;                  // зчитаний біт підтвердження
    reg       scl_o, sda_o;             // 1 - відпустити лінію, 0 - притягти до 0

    // відкритий стік: керуємо лише нулем
    assign scl = scl_o ? 1'bz : 1'b0;
    assign sda = sda_o ? 1'bz : 1'b0;
    wire sda_in = sda;                  // поточний рівень на лінії SDA

    // ---- дільник частоти працює лише під час транзакції ----
    always @(posedge clk) begin
        if (rst || state == S_IDLE) div_cnt <= 16'd0;
        else if (tick)              div_cnt <= 16'd0;
        else                        div_cnt <= div_cnt + 16'd1;
    end

    // ---- основний автомат ----
    always @(posedge clk) begin
        done <= 1'b0;
        if (rst) begin
            state <= S_IDLE; q <= 2'd0; busy <= 1'b0; ack_error <= 1'b0;
            scl_o <= 1'b1; sda_o <= 1'b1; rdata <= 8'd0; sh <= 8'd0;
            bitcnt <= 3'd7; rw_r <= 1'b0; wdata_r <= 8'd0; ack_bit <= 1'b1;
        end else if (state == S_IDLE) begin
            scl_o <= 1'b1; sda_o <= 1'b1;
            if (start) begin                       // фіксуємо параметри транзакції
                busy <= 1'b1; ack_error <= 1'b0;
                sh <= {addr, rw}; rw_r <= rw; wdata_r <= wdata;
                q <= 2'd0; state <= S_START;
            end
        end else if (tick) begin
            q <= q + 2'd1;
            case (state)
            // START: SDA 1->0 при SCL=1, потім SCL->0
            S_START: case (q)
                2'd0, 2'd1: begin scl_o <= 1'b1; sda_o <= 1'b1; end
                2'd2:       sda_o <= 1'b0;
                2'd3:       begin scl_o <= 1'b0; bitcnt <= 3'd7; state <= S_ADDR; end
            endcase
            // передача біт (старший біт першим) - спільно для адреси й даних
            S_ADDR, S_WRITE: case (q)
                2'd0: begin scl_o <= 1'b0; sda_o <= sh[7]; end
                2'd1: scl_o <= 1'b1;
                2'd2: ;                              // ведений читає SDA
                2'd3: begin
                    scl_o <= 1'b0; sh <= {sh[6:0], 1'b0};
                    if (bitcnt == 3'd0) state <= (state == S_ADDR) ? S_ACK1 : S_ACK2;
                    else bitcnt <= bitcnt - 3'd1;
                end
            endcase
            // прийом ACK: відпускаємо SDA, ведений має притягти її до 0
            S_ACK1, S_ACK2: case (q)
                2'd0: begin scl_o <= 1'b0; sda_o <= 1'b1; end
                2'd1: scl_o <= 1'b1;
                2'd2: ack_bit <= sda_in;             // 0 = ACK, 1 = NACK
                2'd3: begin
                    scl_o <= 1'b0;
                    if (ack_bit) begin               // NACK - завершуємо обмін
                        ack_error <= 1'b1; state <= S_STOP;
                    end else if (state == S_ACK2) begin
                        state <= S_STOP;
                    end else if (rw_r) begin
                        bitcnt <= 3'd7; state <= S_READ;
                    end else begin
                        sh <= wdata_r; bitcnt <= 3'd7; state <= S_WRITE;
                    end
                end
            endcase
            // прийом байта: SDA відпущена, читаємо в середині SCL=1
            S_READ: case (q)
                2'd0: begin scl_o <= 1'b0; sda_o <= 1'b1; end
                2'd1: scl_o <= 1'b1;
                2'd2: sh <= {sh[6:0], sda_in};
                2'd3: begin
                    scl_o <= 1'b0;
                    if (bitcnt == 3'd0) state <= S_MNACK;
                    else bitcnt <= bitcnt - 3'd1;
                end
            endcase
            // майстер відповідає NACK - читаємо лише один байт
            S_MNACK: case (q)
                2'd0: begin scl_o <= 1'b0; sda_o <= 1'b1; end
                2'd1: scl_o <= 1'b1;
                2'd2: ;
                2'd3: begin scl_o <= 1'b0; rdata <= sh; state <= S_STOP; end
            endcase
            // STOP: SDA 0->1 при SCL=1
            S_STOP: case (q)
                2'd0: begin scl_o <= 1'b0; sda_o <= 1'b0; end
                2'd1: scl_o <= 1'b1;
                2'd2: sda_o <= 1'b1;
                2'd3: begin busy <= 1'b0; done <= 1'b1; state <= S_IDLE; end
            endcase
            default: state <= S_IDLE;
            endcase
        end
    end
endmodule
