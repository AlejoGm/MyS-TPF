# Para el GUI de XSim: agrega las senales del tb a la forma de onda y corre todo.
add_wave /tb_alu/A /tb_alu/B /tb_alu/OP /tb_alu/Y /tb_alu/Z /tb_alu/C /tb_alu/V /tb_alu/Nf
set_property radix hex [get_waves /tb_alu/A /tb_alu/B /tb_alu/Y]
run all
