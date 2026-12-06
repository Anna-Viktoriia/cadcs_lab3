// ============================================================================
// tb_i2c.v - тестбенч для i2c_master + i2c_slave
//
// Імітує зовнішнє середовище: генерує clk (50 МГц) і reset, подає команди
// майстру, моделює шину I2C з резисторами підтяжки (pullup) і перевіряє:
//   1) запис 0xA5 за адресою 0x26 - ведений приймає байт, ACK;
//   2) читання з 0x26 - майстер отримує 0xA5 (перевірка Rx майстра);
//   3) запис/читання 0x3C;
//   4) звернення до неіснуючої адреси 0x50 - очікується NACK (ack_error=1).
// ============================================================================
`timescale 1ns/1ps
module tb_i2c;
    reg        clk = 1'b0, rst = 1'b1;
    reg        start = 1'b0, rw = 1'b0;
    reg  [6:0] addr = 7'h00;
    reg  [7:0] wdata = 8'h00;
    wire [7:0] rdata, rx_data, data_reg;
    wire       busy, done, ack_error, rx_valid;

    // шина I2C з підтяжкою до логічної 1
    tri1 scl, sda;
    pullup (scl);
    pullup (sda);

    always #10 clk = ~clk;                       // 50 МГц

    i2c_master #(.CLK_FREQ(50_000_000), .I2C_FREQ(100_000)) u_master (
        .clk(clk), .rst(rst), .start(start), .rw(rw), .addr(addr), .wdata(wdata),
        .rdata(rdata), .busy(busy), .done(done), .ack_error(ack_error),
        .scl(scl), .sda(sda));

    i2c_slave #(.SLAVE_ADDR(7'h26)) u_slave (
        .clk(clk), .rst(rst), .scl(scl), .sda(sda),
        .rx_data(rx_data), .rx_valid(rx_valid), .data_reg(data_reg));

    integer errors = 0;

    // одна транзакція: подати start і дочекатися done
    task i2c_xfer(input r, input [6:0] a, input [7:0] d);
    begin
        @(posedge clk); rw <= r; addr <= a; wdata <= d; start <= 1'b1;
        @(posedge clk); start <= 1'b0;
        @(posedge done); @(posedge clk);
    end
    endtask

    task check(input cond, input [8*48-1:0] msg);
    begin
        if (cond) $display("[%t] PASS: %0s", $time, msg);
        else begin $display("[%t] FAIL: %0s", $time, msg); errors = errors + 1; end
    end
    endtask

    initial begin
        $timeformat(-6, 2, " us", 10);
        $dumpfile("tb_i2c.vcd");
        $dumpvars(0, tb_i2c);
        repeat (5) @(posedge clk);
        rst <= 1'b0;
        repeat (5) @(posedge clk);

        // 1) запис 0xA5
        i2c_xfer(1'b0, 7'h26, 8'hA5);
        check(!ack_error,         "write 0xA5 -> 0x26: ACK");
        check(data_reg == 8'hA5,  "slave received 0xA5");

        // 2) читання
        i2c_xfer(1'b1, 7'h26, 8'h00);
        check(!ack_error,         "read  <- 0x26: ACK");
        check(rdata == 8'hA5,     "master read 0xA5");

        // 3) запис і читання 0x3C
        i2c_xfer(1'b0, 7'h26, 8'h3C);
        check(data_reg == 8'h3C,  "slave received 0x3C");
        i2c_xfer(1'b1, 7'h26, 8'h00);
        check(rdata == 8'h3C,     "master read 0x3C");

        // 4) неіснуюча адреса
        i2c_xfer(1'b0, 7'h50, 8'hFF);
        check(ack_error,          "write -> 0x50: NACK detected");
        check(data_reg == 8'h3C,  "slave data unchanged");

        if (errors == 0) $display("ALL TESTS PASSED");
        else             $display("TESTS FAILED: %0d", errors);
        $finish;
    end

    // захист від зависання
    initial begin #20_000_000; $display("TIMEOUT"); $finish; end
endmodule
