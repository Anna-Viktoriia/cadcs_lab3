@echo off
rem Симуляція тестбенча I2C в Icarus Verilog (OSS CAD Suite у PATH)
cd /d "%~dp0"
iverilog -g2005 -Wall -o tb_i2c.vvp ../rtl/i2c_master.v ../rtl/i2c_slave.v ../tb/tb_i2c.v || exit /b 1
vvp -n tb_i2c.vvp
rem перегляд осцилограм: gtkwave -S v_write.tcl tb_i2c.vcd
