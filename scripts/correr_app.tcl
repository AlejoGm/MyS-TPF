# correr_app.tcl - Programa la Arty Z7 remota (Board01) y corre alu_app.elf.
# Hace lo mismo que la Run Configuration del SDK, pero con XSCT. Es el plan B.
# (El 03/12 el SDK no bajaba el .elf porque la Run Configuration no tenia la aplicacion
# mapeada a ps7_cortexa9_0 en la pestana Application; no era culpa del hw_server.)
#
# Uso (abrir antes minicom en Board01 para ver la salida):
#   D:\Xilinx\SDK\2018.1\bin\xsct.bat D:\User\Documentos\Posgrado\MyS-TPF\scripts\correr_app.tcl

set SDK   D:/User/Documentos/Posgrado/MyS-TPF/vivado/mys_tpf/mys_tpf.sdk
set HW    $SDK/system_wrapper_hw_platform_0
set ELF   $SDK/alu_app/Debug/alu_app.elf
set CABLE "*003017A4C8ABA"   ;# Board01 (Board00 seria *003017A4C81CA)

# 1. Conectarse al hw_server de la catedra
connect -url tcp:lseserver.ddns.net:3121

# 2. Reset de todo el sistema (PS), desde el APU de Board01
targets -set -nocase -filter "name =~ \"APU*\" && jtag_cable_name =~ \"$CABLE\""
rst -system
after 3000

# 3. Cargar el bitstream en la PL (la ALU + el interconnect)
targets -set -filter "jtag_cable_name =~ \"$CABLE\" && level==0" -index 1
fpga -file $HW/system_wrapper.bit

# 4. Inicializar el PS: DDR, relojes, MIO (ps7_init) y habilitar PS<->PL (ps7_post_config)
source $HW/ps7_init.tcl
targets -set -nocase -filter "name =~ \"APU*\" && jtag_cable_name =~ \"$CABLE\""
loadhw -hw $HW/system.hdf -mem-ranges [list {0x40000000 0xbfffffff}]
configparams force-mem-access 1
ps7_init
ps7_post_config
configparams force-mem-access 0

# 5. Bajar el programa a la DDR y arrancar el core 0
targets -set -nocase -filter "name =~ \"*Cortex-A9*#0\" && jtag_cable_name =~ \"$CABLE\""
dow $ELF
con
puts "alu_app corriendo en Board01 - mirar minicom"
