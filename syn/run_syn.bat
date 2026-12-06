@echo off
rem Синтез (Yosys) і розміщення/трасування (nextpnr) для Lattice iCE40 HX8K, такт 50 МГц
cd /d "%~dp0"
for %%T in (i2c_master i2c_slave) do (
  yosys -q -l yosys_%%T.log -p "read_verilog ../rtl/%%T.v; synth_ice40 -top %%T -json %%T.json; tee -o stat_%%T.txt stat"
  nextpnr-ice40 --hx8k --package ct256 --json %%T.json --freq 50 --report report_%%T.json --log nextpnr_%%T.log
)
