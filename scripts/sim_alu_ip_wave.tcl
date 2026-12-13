# Para el GUI de XSim: arma la forma de onda del bus AXI4-Lite del IP y corre todo.
add_wave_divider "Reloj y reset"
add_wave /alu_ip_tb/clk /alu_ip_tb/aresetn /alu_ip_tb/prueba
add_wave_divider "Escritura: AW, W, B"
add_wave /alu_ip_tb/awaddr /alu_ip_tb/awvalid /alu_ip_tb/awready
add_wave /alu_ip_tb/wdata /alu_ip_tb/wstrb /alu_ip_tb/wvalid /alu_ip_tb/wready
add_wave /alu_ip_tb/bvalid /alu_ip_tb/bready /alu_ip_tb/bresp
add_wave_divider "Lectura: AR, R"
add_wave /alu_ip_tb/araddr /alu_ip_tb/arvalid /alu_ip_tb/arready
add_wave /alu_ip_tb/rdata /alu_ip_tb/rvalid /alu_ip_tb/rready /alu_ip_tb/rresp
add_wave_divider "Dentro del IP"
add_wave /alu_ip_tb/dut/alu_ip_v1_0_S00_AXI_inst/slv_reg0 /alu_ip_tb/dut/alu_ip_v1_0_S00_AXI_inst/slv_reg1
add_wave /alu_ip_tb/dut/alu_ip_v1_0_S00_AXI_inst/alu_OP /alu_ip_tb/dut/alu_ip_v1_0_S00_AXI_inst/alu_Y
add_wave /alu_ip_tb/dut/alu_ip_v1_0_S00_AXI_inst/alu_flags
set_property radix hex [get_waves {/alu_ip_tb/awaddr /alu_ip_tb/wdata /alu_ip_tb/araddr /alu_ip_tb/rdata}]
set_property radix hex [get_waves {/alu_ip_tb/dut/alu_ip_v1_0_S00_AXI_inst/slv_reg0 /alu_ip_tb/dut/alu_ip_v1_0_S00_AXI_inst/slv_reg1 /alu_ip_tb/dut/alu_ip_v1_0_S00_AXI_inst/alu_Y}]
set_property radix unsigned [get_waves /alu_ip_tb/prueba]
run all
