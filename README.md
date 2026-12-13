# TP final MyS — ALU de 32 bits como periférico AXI4-Lite (Arty Z7-10, Vivado/SDK 2018.1)

Ing. Alejo García Mata · CESE · Microarquitecturas y Softcores

## Contenido

| Carpeta | Qué hay |
|---|---|
| `alu/` | La ALU combinacional (`alu.vhd`, `alu_pckg.vhd`) y su testbench autoverificable (`alu_tb.vhd`: 37 dirigidos + 2000 aleatorios). |
| `ip_repo/alu_ip_1.0/` | El IP empaquetado. Lo modificado respecto del asistente está en `hdl/alu_ip_v1_0_S00_AXI.vhd`: señales `alu_*`, conexión de `slv_reg0..2` a la ALU, entradas `b"10"` (flags) y `b"11"` (Y) del mux de lectura e instancia `alu_inst`. |
| `testbench/` | `alu_ip_tb.vhd`: simula el IP completo por el bus AXI4-Lite (procedimientos `axi_write`/`axi_read`; 28 chequeos). |
| `sw/` | `alu_app.c` (prueba en placa: 13 casos fijos + 10 000 aleatorios contra un modelo en C), `alu_bench.c` (medición HW vs SW con el global timer), `alu_demo.c` (demos de flags: suma de 64 bits con C, multiplicación por desplazamiento y suma con Z, Fibonacci hasta V; su salida real en la placa está en `demo_flags_salida.txt`). |
| `scripts/` | Simulación con XSim (`sim_alu.bat`, `sim_alu_ip.bat`), carga y ejecución en la placa remota por JTAG con XSCT (`correr_*.tcl`) y conversión de VCD a PNG (`vcd_a_png.ps1`). |
| `vivado/` | Block design (`system.bd`), bitstream (`system_wrapper.bit`) y hardware exportado (`system.hdf`). |
| `informe/` | Informe en LaTeX (`informe.tex`) y compilado (`informe.pdf`). Las figuras están en `capturas/`. |
| `capturas/` | Capturas de simulación, Vivado y la placa que usa el informe. |
| `presentacion/` | Guion del video (`guion.md`) y vista general de las diapositivas. |

## Mapa de registros (base 0x43C0_0000)

| Offset | Escritura | Lectura |
|---|---|---|
| 0x00 | A | A |
| 0x04 | B | B |
| 0x08 | OP (bits 3..0) | flags: bit 3 = N, 2 = Z, 1 = C, 0 = V |
| 0x0C | — | Y |
