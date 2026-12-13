/*
 * alu_bench.c - Mide cuanto tarda una operacion de la ALU por el bus AXI4-Lite
 * (hardware) contra la misma operacion hecha en C por el Cortex-A9 (software).
 *
 * Usa el global timer del Zynq (XTime_GetTime), que cuenta a CPU/2 (650 MHz / 2
 * = 325 MHz, o sea un tick cada ~3,08 ns). Cada prueba repite N veces y guarda
 * el total de ticks en bench[]; desde la PC se lee bench[] por JTAG (o se mira
 * la salida por UART).
 *
 * Pruebas:
 *   T0  lazo vacio (costo del propio for, para descontar)
 *   T1  una escritura AXI    (Xil_Out32 a A, 0x00)
 *   T2  una lectura AXI      (Xil_In32 de Y, 0x0C)
 *   T3  operacion completa por hardware: escribe A, B, OP; lee Y y flags
 *   T4  ADD en software, solo el resultado
 *   T5  ADD en software con los 4 flags (lo mismo que entrega el hardware)
 */

#include "xparameters.h"
#include "xil_printf.h"
#include "xil_io.h"
#include "xtime_l.h"
#include "alu_ip.h"

#define ALU_BASE  XPAR_ALU_IP_0_S00_AXI_BASEADDR
#define REG_A     0x00
#define REG_B     0x04
#define REG_OP    0x08
#define REG_Y     0x0C
#define N         10000

/* Resultados, para leerlos por JTAG:
 * [0] = 0xBE7C0DE0 cuando termino, [1] = ticks por segundo, [2] = N,
 * [3..8] = ticks de T0..T5, [9] = errores de la comprobacion HW vs SW. */
volatile u32 bench[10];
volatile u32 sumidero;          /* para que el compilador no borre los calculos */

static u32 ticks_desde(XTime t0)
{
    XTime t1;
    XTime_GetTime(&t1);
    return (u32)(t1 - t0);
}

int main(void)
{
    XTime t0;
    u32 i, s, a, b, y, c, v, f;
    u32 errores = 0;

    bench[0] = 0;
    bench[1] = COUNTS_PER_SECOND;
    bench[2] = N;

    /* T0: lazo vacio */
    XTime_GetTime(&t0);
    for (i = 0; i < N; i++) { __asm__ volatile("" ::: "memory"); }
    bench[3] = ticks_desde(t0);

    /* T1: una escritura AXI por vuelta */
    XTime_GetTime(&t0);
    for (i = 0; i < N; i++) { Xil_Out32(ALU_BASE + REG_A, i); }
    bench[4] = ticks_desde(t0);

    /* T2: una lectura AXI por vuelta */
    s = 0;
    XTime_GetTime(&t0);
    for (i = 0; i < N; i++) { s ^= Xil_In32(ALU_BASE + REG_Y); }
    bench[5] = ticks_desde(t0);
    sumidero = s;

    /* T3: operacion completa por hardware (ADD), como alu_hw() de alu_app.c */
    s = 0;
    XTime_GetTime(&t0);
    for (i = 0; i < N; i++) {
        Xil_Out32(ALU_BASE + REG_A,  i);
        Xil_Out32(ALU_BASE + REG_B,  i * 3);
        Xil_Out32(ALU_BASE + REG_OP, 0);            /* ADD */
        s ^= Xil_In32(ALU_BASE + REG_Y);
        s ^= Xil_In32(ALU_BASE + REG_OP);           /* flags */
    }
    bench[6] = ticks_desde(t0);
    sumidero = s;

    /* T4: ADD en software, solo el resultado */
    s = 0;
    XTime_GetTime(&t0);
    for (i = 0; i < N; i++) {
        a = i; b = i * 3;
        __asm__ volatile("" : "+r"(a), "+r"(b));    /* que no lo resuelva en tiempo de compilacion */
        s ^= a + b;
    }
    bench[7] = ticks_desde(t0);
    sumidero = s;

    /* T5: ADD en software con los flags N Z C V */
    s = 0;
    XTime_GetTime(&t0);
    for (i = 0; i < N; i++) {
        a = i; b = i * 3;
        __asm__ volatile("" : "+r"(a), "+r"(b));
        y = a + b;
        c = (y < a);
        v = ((~(a ^ b) & (a ^ y)) >> 31) & 1;
        f = ((y >> 31) << 3) | ((y == 0) << 2) | (c << 1) | v;
        s ^= y ^ f;
    }
    bench[8] = ticks_desde(t0);
    sumidero = s;

    /* Comprobacion: el hardware da lo mismo que el software en estos casos */
    for (i = 0; i < 1000; i++) {
        a = i * 0x9E3779B9u; b = ~a + i;
        Xil_Out32(ALU_BASE + REG_A, a);
        Xil_Out32(ALU_BASE + REG_B, b);
        Xil_Out32(ALU_BASE + REG_OP, 0);
        y = a + b;
        if (Xil_In32(ALU_BASE + REG_Y) != y) errores++;
    }
    bench[9] = errores;
    bench[0] = 0xBE7C0DE0;

    xil_printf("\r\n=== alu_bench: ticks para N=%d (1 tick = 1/%d s) ===\r\n", N, COUNTS_PER_SECOND);
    xil_printf("T0 lazo vacio      %d\r\nT1 escritura AXI   %d\r\nT2 lectura AXI     %d\r\n",
               bench[3], bench[4], bench[5]);
    xil_printf("T3 operacion HW    %d\r\nT4 ADD SW          %d\r\nT5 ADD SW + flags  %d\r\n",
               bench[6], bench[7], bench[8]);
    xil_printf("errores HW vs SW: %d\r\n", errores);
    return 0;
}
