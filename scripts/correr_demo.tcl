# correr_demo.tcl - Programa Board01, corre sw/build/alu_demo.elf y lee por JTAG el texto que imprime.
# Uso: D:\Xilinx\SDK\2018.1\bin\xsct.bat D:\User\Documentos\Posgrado\MyS-TPF\scripts\correr_demo.tcl
# Las direcciones de estado (0x0010802C) y salida (0x00108038) salen de:
#   arm-none-eabi-nm alu_demo.elf | grep -E "estado|salida"   (revisarlas si se recompila alu_demo.c)
# Resultado: el texto queda en capturas/demo_flags_salida.txt (es lo mismo que se ve por minicom).

set SDK   D:/User/Documentos/Posgrado/MyS-TPF/vivado/mys_tpf/mys_tpf.sdk
set HW    $SDK/system_wrapper_hw_platform_0
set ELF   D:/User/Documentos/Posgrado/MyS-TPF/sw/build/alu_demo.elf
set CABLE "*003017A4C8ABA"   ;# Board01 (Board00 seria *003017A4C81CA)

# 1. Conectarse al hw_server de la catedra
connect -url tcp:lseserver.ddns.net:3121

# 2. Reset de todo el sistema (PS), desde el APU de Board01
# Si el DAP quedo trabado ("APB AP transaction error", p. ej. por otro diseno cargado), rst -dap lo destraba
if {[catch {targets -set -nocase -filter "name =~ \"APU*\" && jtag_cable_name =~ \"$CABLE\""}]} {
    targets -set -nocase -filter "name =~ \"DAP*\" && jtag_cable_name =~ \"$CABLE\""
    rst -dap
    after 2000
    targets -set -nocase -filter "name =~ \"APU*\" && jtag_cable_name =~ \"$CABLE\""
}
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
after 3000
stop

# 6. Leer estado[] y el texto de salida[] (4 caracteres por palabra, little endian)
set est [mrd -value 0x0010802C 3]
puts "ESTADO: $est"
set largo [lindex $est 1]
set nw [expr {($largo + 3) / 4}]
set texto ""
foreach w [mrd -value 0x00108038 $nw] { append texto [binary format i $w] }
set texto [string range $texto 0 [expr {$largo - 1}]]
set f [open D:/User/Documentos/Posgrado/MyS-TPF/capturas/demo_flags_salida.txt w]
fconfigure $f -translation lf -encoding binary
puts -nonewline $f $texto
close $f
puts $texto
