# cadcs_lab3 — I2C на Verilog (варіант 26)

Лабораторна робота №3 з дисципліни «Автоматизоване проєктування комп'ютерних систем»:
розробка та верифікація послідовного протоколу I2C на ПЛІС.

| Каталог | Вміст |
|---|---|
| `rtl/i2c_master.v` | майстер (передавач): дільник частоти SCL 100 кГц, START/STOP, адреса + R/W, запис/читання байта |
| `rtl/i2c_slave.v` | ведений (приймач) з адресою `0x26`, ACK, комірка `data_reg` |
| `tb/tb_i2c.v` | тестбенч: CLK 50 МГц, RESET, шина з pull-up, запис/читання, NACK |
| `sim/` | скрипт симуляції `run_sim.bat`, види GTKWave `v_*.tcl` |
| `syn/` | синтез Yosys + nextpnr для iCE40 HX8K (`run_syn.bat`) |

Інструменти: OSS CAD Suite (Icarus Verilog, Yosys, nextpnr-ice40), GTKWave.

```bat
sim\run_sim.bat
syn\run_syn.bat
```
