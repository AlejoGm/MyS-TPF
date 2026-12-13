@echo off
rem Simula el IP completo (alu_ip_v1_0, ALU + AXI4-Lite) con el testbench alu_ip_tb en XSim 2018.1.
rem Uso:  sim_alu_ip.bat        batch, deja el log y dice OK / FALLO
rem       sim_alu_ip.bat gui    abre la forma de onda del bus AXI (para la captura)
rem Compila las fuentes del IP tal como estan en ip_repo (las que se empaquetaron).
setlocal
set VIV=D:\Xilinx\Vivado\2018.1\bin
set HDL=%~dp0..\ip_repo\alu_ip_1.0\hdl
set TB=%~dp0..\MyS-TPF\alu_ip\alu_ip_tb.vhd
set WORK=%~dp0..\sim\alu_ip
set SNAP=alu_ip_tb

if not exist "%WORK%" mkdir "%WORK%"
pushd "%WORK%"

call "%VIV%\xvhdl.bat" "%HDL%\alu_pckg.vhd" "%HDL%\alu.vhd" "%HDL%\alu_ip_v1_0_S00_AXI.vhd" "%HDL%\alu_ip_v1_0.vhd" "%TB%" || goto :fail
call "%VIV%\xelab.bat" alu_ip_tb -debug typical -s %SNAP% || goto :fail

rem Tcl trata "\" como escape: la ruta del .tcl se le pasa con "/"
set WAVE=%~dp0sim_alu_ip_wave.tcl
set WAVE=%WAVE:\=/%
if /i "%~1"=="gui" (
  call "%VIV%\xsim.bat" %SNAP% -gui -tclbatch "%WAVE%"
  popd
  exit /b 0
)

call "%VIV%\xsim.bat" %SNAP% -R -log %SNAP%.log
findstr /c:"Todas las pruebas AXI completadas correctamente" %SNAP%.log >nul || goto :fail

popd
echo SIM_ALU_IP OK
exit /b 0

:fail
popd
echo SIM_ALU_IP FALLO
exit /b 1
