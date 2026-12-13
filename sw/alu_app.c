/*
 * alu_app.c - Prueba de la ALU (alu_ip) desde el Cortex-A9 por AXI4-Lite.
 *
 * Mapa de registros del IP (base 0x43C0_0000, XPAR_ALU_IP_0_S00_AXI_BASEADDR):
 *   0x00  W: A                 R: A
 *   0x04  W: B                 R: B
 *   0x08  W: OP (bits 3..0)    R: flags (bit 3 = N, 2 = Z, 1 = C, 0 = V)
 *   0x0C  W: sin uso           R: Y
 *
 * Parte 1: un caso fijo por operacion, para ver el resultado en la consola.
 * Parte 2: NRAND casos aleatorios; cada resultado del hardware se compara con
 *          alu_ref(), un modelo en C de la misma ALU. Al final, resumen.
 */

#include "xparameters.h"
#include "xil_printf.h"
#include "xil_io.h"     /* Xil_Out32/Xil_In32: alu_ip.h (generado por el wizard) los usa pero no lo incluye */
#include "alu_ip.h"

/* ---------- 1. Direcciones y codigos ---------- */

#define ALU_BASE    XPAR_ALU_IP_0_S00_AXI_BASEADDR
#define REG_A       ALU_IP_S00_AXI_SLV_REG0_OFFSET   /* 0x00 */
#define REG_B       ALU_IP_S00_AXI_SLV_REG1_OFFSET   /* 0x04 */
#define REG_OP      ALU_IP_S00_AXI_SLV_REG2_OFFSET   /* 0x08: escribe OP, lee flags */
#define REG_Y       ALU_IP_S00_AXI_SLV_REG3_OFFSET   /* 0x0C: lee Y */

/* Mismos codigos que alu_pckg.vhd */
#define OP_ADD   0x0
#define OP_SUB   0x1
#define OP_AND   0x2
#define OP_OR    0x3
#define OP_XOR   0x4
#define OP_SLL   0x5
#define OP_SRL   0x6
#define OP_SRA   0x7
#define OP_SLT   0x8
#define OP_SLTU  0x9

/* Bits del registro de flags */
#define FLAG_N   0x8
#define FLAG_Z   0x4
#define FLAG_C   0x2
#define FLAG_V   0x1

#define NRAND    10000

static const char *op_name[16] = {
    "ADD", "SUB", "AND", "OR ", "XOR", "SLL", "SRL", "SRA",
    "SLT", "SLTU", "0xA", "0xB", "0xC", "0xD", "0xE", "0xF"
};

/* ---------- 2. Acceso al hardware ---------- */

/* Escribe A, B y OP; despues lee Y y flags. Son 3 escrituras y 2 lecturas AXI.
 * La ALU es combinacional: cuando llega la lectura, Y ya esta estable. */
static void alu_hw(u32 a, u32 b, u32 op, u32 *y, u32 *flags)
{
    ALU_IP_mWriteReg(ALU_BASE, REG_A,  a);
    ALU_IP_mWriteReg(ALU_BASE, REG_B,  b);
    ALU_IP_mWriteReg(ALU_BASE, REG_OP, op);
    *y     = ALU_IP_mReadReg(ALU_BASE, REG_Y);
    *flags = ALU_IP_mReadReg(ALU_BASE, REG_OP) & 0xF;
}

/* ---------- 3. Modelo de referencia ---------- */

/* Calcula en C lo mismo que alu.vhd (N = 32). */
static void alu_ref(u32 a, u32 b, u32 op, u32 *y, u32 *flags)
{
    u32 r = 0, c = 0, v = 0;
    u32 sh = b & 0x1F;                    /* shamt = B(4 downto 0) */

    switch (op) {
    case OP_ADD:
        r = a + b;
        c = (r < a);                      /* hubo acarreo si el resultado "dio la vuelta" */
        v = ((~(a ^ b) & (a ^ r)) >> 31) & 1;   /* mismos signos y cambia el signo */
        break;
    case OP_SUB:
        r = a - b;
        c = (a >= b);                     /* C = no hubo prestamo */
        v = (((a ^ b) & (a ^ r)) >> 31) & 1;    /* signos distintos y cambia el signo */
        break;
    case OP_AND:  r = a & b;  break;
    case OP_OR:   r = a | b;  break;
    case OP_XOR:  r = a ^ b;  break;
    case OP_SLL:  r = a << sh; break;
    case OP_SRL:  r = a >> sh; break;
    case OP_SRA:  r = (u32)((s32)a >> sh); break;   /* ARM gcc: >> de signed es aritmetico */
    case OP_SLT:  r = ((s32)a < (s32)b) ? 1 : 0; break;
    case OP_SLTU: r = (a < b) ? 1 : 0; break;
    default:      r = 0; break;           /* OP invalido -> Y = 0 */
    }

    *y = r;
    *flags = ((r >> 31) ? FLAG_N : 0)
           | ((r == 0)  ? FLAG_Z : 0)
           | (c ? FLAG_C : 0)
           | (v ? FLAG_V : 0);
}

/* ---------- 4. Comparar hardware contra referencia ---------- */

static int fallas = 0;

/* Devuelve 1 si coincide. Si no coincide, imprime el caso. */
static int check(u32 a, u32 b, u32 op, int mostrar)
{
    u32 y_hw, f_hw, y_ref, f_ref;

    alu_hw (a, b, op, &y_hw,  &f_hw);
    alu_ref(a, b, op, &y_ref, &f_ref);

    if (y_hw != y_ref || f_hw != f_ref) {
        fallas++;
        xil_printf("FALLO %s A=%08x B=%08x  hw: Y=%08x NZCV=%x  ref: Y=%08x NZCV=%x\r\n",
                   op_name[op], a, b, y_hw, f_hw, y_ref, f_ref);
        return 0;
    }
    if (mostrar) {
        xil_printf("%s  A=%08x B=%08x -> Y=%08x  N=%d Z=%d C=%d V=%d  OK\r\n",
                   op_name[op], a, b, y_hw,
                   (f_hw >> 3) & 1, (f_hw >> 2) & 1, (f_hw >> 1) & 1, f_hw & 1);
    }
    return 1;
}

/* ---------- 5. Generador pseudoaleatorio ---------- */

/* xorshift32: cuatro lineas, sin libc, y siempre da la misma secuencia
 * (con la misma semilla), asi una falla se puede reproducir. */
static u32 rnd_state = 0x12345678;

static u32 rnd(void)
{
    u32 x = rnd_state;
    x ^= x << 13;
    x ^= x >> 17;
    x ^= x << 5;
    rnd_state = x;
    return x;
}

/* ---------- 6. Programa principal ---------- */

int main(void)
{
    int i, ok = 0;

    xil_printf("\r\n=== TP MyS - ALU por AXI4-Lite (base 0x%08x) ===\r\n", ALU_BASE);

    /* Parte 1: un caso por operacion, con valores faciles de verificar a mano */
    xil_printf("\r\n-- Casos fijos --\r\n");
    check(0x00000005, 0x00000003, OP_ADD,  1);  /* 5 + 3 = 8 */
    check(0xFFFFFFFF, 0x00000001, OP_ADD,  1);  /* -1 + 1 = 0: Z=1, C=1 */
    check(0x7FFFFFFF, 0x00000001, OP_ADD,  1);  /* max positivo + 1: V=1, N=1 */
    check(0x00000003, 0x00000005, OP_SUB,  1);  /* 3 - 5 = -2: N=1, C=0 (hubo prestamo) */
    check(0x0000000F, 0x0000003C, OP_AND,  1);  /* 0x0C */
    check(0x0000000F, 0x000000F0, OP_OR,   1);  /* 0xFF */
    check(0xAAAAAAAA, 0xFFFFFFFF, OP_XOR,  1);  /* 0x55555555 */
    check(0x00000001, 0x00000004, OP_SLL,  1);  /* 1 << 4 = 0x10 */
    check(0x80000000, 0x0000001F, OP_SRL,  1);  /* 0x80000000 >> 31 = 1 */
    check(0x80000000, 0x00000004, OP_SRA,  1);  /* 0xF8000000 (copia el signo) */
    check(0xFFFFFFFF, 0x00000001, OP_SLT,  1);  /* -1 < 1 con signo: 1 */
    check(0xFFFFFFFF, 0x00000001, OP_SLTU, 1);  /* 0xFFFFFFFF < 1 sin signo: 0 */
    check(0x12345678, 0x9ABCDEF0, 0xF,     1);  /* OP invalido: Y=0, Z=1 */

    /* Parte 2: barrido aleatorio sobre los 16 codigos de OP (10 validos + 6 invalidos) */
    xil_printf("\r\n-- %d casos aleatorios --\r\n", NRAND);
    for (i = 0; i < NRAND; i++) {
        u32 a  = rnd();
        u32 b  = rnd();
        u32 op = rnd() & 0xF;
        ok += check(a, b, op, 0);
    }

    xil_printf("\r\nRESUMEN aleatorio: %d OK, %d fallas (total de fallas: %d)\r\n",
               ok, NRAND - ok, fallas);
    if (fallas == 0)
        xil_printf("Todas las pruebas completadas correctamente\r\n");
    else
        xil_printf("HUBO FALLAS\r\n");

    return 0;
}
