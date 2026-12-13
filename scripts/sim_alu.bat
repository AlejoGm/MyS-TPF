@echo off
rem Simula el testbench de la ALU (tb_alu) con XSim de Vivado 2018.1.
rem Uso:  sim_alu.bat           N=32, batch
rem       sim_alu.bat 8         N=8, batch
rem       sim_alu.bat 32 gui    abre la forma de onda en el GUI de XSim (para la captura)
rem Deja los archivos de trabajo en ..\sim\alu y el log en ..\sim\alu\tb_alu_N<N>.log
setlocal
set VIV=D:\Xilinx\Vivado\2018.1\bin
set SRC=%~dp0..\MyS-TPF\alu
set WORK=%~dp0..\sim\alu

set N=%~1
if "%N%"=="" set N=32
set SNAP=tb_alu_N%N%

if not exist "%WORK%" mkdir "%WORK%"
pushd "%WORK%"

call "%VIV%\xvhdl.bat" "%SRC%\alu_pckg.vhd" "%SRC%\alu.vhd" "%SRC%\alu_tb.vhd" || goto :fail
call "%VIV%\xelab.bat" tb_alu -generic_top "N=%N%" -debug typical -s %SNAP% || goto :fail

if /i "%~2"=="gui" (
  call "%VIV%\xsim.bat" %SNAP% -gui -tclbatch "%~dp0sim_alu_wave.tcl"
  popd
  exit /b 0
)

call "%VIV%\xsim.bat" %SNAP% -R -log %SNAP%.log
findstr /c:"Todas las pruebas completadas correctamente" %SNAP%.log >nul || goto :fail

popd
echo SIM_ALU OK (N=%N%)
exit /b 0

:fail
popd
echo SIM_ALU FALLO (N=%N%)
exit /b 1
