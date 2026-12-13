/*
 * alu_demo.c - Tres demos de para que sirven los flags de la ALU (alu_ip).
 *
 * Todas las cuentas se hacen en la ALU de la FPGA, por el bus AXI4-Lite. El
 * procesador solo decide que operacion pedir mirando los flags que devuelve.
 * Cada resultado se compara con el mismo calculo hecho en C.
 *
 *   Demo 1  Suma de 64 bits con una ALU de 32: el flag C pasa el acarreo de la
 *           mitad baja a la mitad alta (lo que hace la instruccion ADC de ARM).
 *   Demo 2  Multiplicacion sin multiplicador: desplazar y sumar (SLL, SRL, AND,
 *           ADD). El flag Z de la ALU decide cuando termina el lazo.
 *   Demo 3  Fibonacci hasta que el flag V avisa que el resultado ya no entra en
 *           32 bits con signo.
 *
 * La salida va por la UART (minicom) y ademas se copia en salida[], para poder
 * leerla por JTAG con scripts/correr_demo.tcl sin abrir minicom.
 */

#include "xparameters.h"
#include "xil_io.h"     /* Xil_Out32/Xil_In32 (alu_ip.h los usa pero no lo incluye) */
#include "alu_ip.h"

/* ---------- 1. Direcciones, codigos y flags (igual que alu_app.c) ---------- */

#define ALU_BASE  XPAR_ALU_IP_0_S00_AXI_BASEADDR
#define REG_A     ALU_IP_S00_AXI_SLV_REG0_OFFSET   /* 0x00 */
#define REG_B     ALU_IP_S00_AXI_SLV_REG1_OFFSET   /* 0x04 */
#define REG_OP    ALU_IP_S00_AXI_SLV_REG2_OFFSET   /* 0x08: escribe OP, lee flags */
#define REG_Y     ALU_IP_S00_AXI_SLV_REG3_OFFSET   /* 0x0C: lee Y */

#define OP_ADD   0x0
#define OP_AND   0x2
#define OP_SLL   0x5
#define OP_SRL   0x6

#define FLAG_N   0x8
#define FLAG_Z   0x4
#define FLAG_C   0x2
#define FLAG_V   0x1

/* ---------- 2. Salida: UART + copia en memoria ---------- */

extern void outbyte(char c);              /* la UART del BSP standalone */

#define LARGO_SALIDA 4096
volatile char salida[LARGO_SALIDA];        /* copia del texto, para leerla por JTAG */
volatile u32  estado[3];                   /* [0] = 0xDE30F1A6 al terminar, [1] = largo, [2] = errores */
static u32 largo = 0;
static u32 errores = 0;

static void put_c(char c)
{
    outbyte(c);
    if (c != '\r' && largo < LARGO_SALIDA)
        salida[largo++] = c;
}

static void put_s(const char *s)
{
    while (*s) {
        if (*s == '\n') put_c('\r');
        put_c(*s++);
    }
}

static void put_hex(u32 x)                 /* siempre 8 digitos */
{
    int i;
    for (i = 28; i >= 0; i -= 4)
        put_c("0123456789ABCDEF"[(x >> i) & 0xF]);
}

static void put_dec(u32 x)                 /* decimal sin signo */
{
    char d[10];
    int n = 0;
    do { d[n++] = '0' + x % 10; x /= 10; } while (x);
    while (n) put_c(d[--n]);
}

static void put_sdec(s32 x)                /* decimal con signo */
{
    if (x < 0) { put_c('-'); put_dec((u32)(-(x + 1)) + 1); }
    else       put_dec((u32)x);
}

static void put_ok(int ok)
{
    put_s(ok ? "  OK\n" : "  FALLA\n");
    if (!ok) errores++;
}

/* ---------- 3. Una operacion en la ALU de la FPGA ---------- */

/* Escribe A, B y OP; devuelve Y. Si flags no es NULL, tambien lee los flags. */
static u32 alu(u32 op, u32 a, u32 b, u32 *flags)
{
    ALU_IP_mWriteReg(ALU_BASE, REG_A,  a);
    ALU_IP_mWriteReg(ALU_BASE, REG_B,  b);
    ALU_IP_mWriteReg(ALU_BASE, REG_OP, op);
    if (flags)
        *flags = ALU_IP_mReadReg(ALU_BASE, REG_OP) & 0xF;
    return ALU_IP_mReadReg(ALU_BASE, REG_Y);
}

/* ---------- 4. Demo 1: suma de 64 bits con el acarreo C ---------- */

static void suma64(u32 ah, u32 al, u32 bh, u32 bl)
{
    u32 f, rl, rh;
    unsigned long long ref = (((unsigned long long)ah << 32) | al)
                           + (((unsigned long long)bh << 32) | bl);

    rl = alu(OP_ADD, al, bl, &f);          /* 1) mitad baja: guarda el flag C */
    rh = alu(OP_ADD, ah, bh, 0);           /* 2) mitad alta */
    if (f & FLAG_C)                        /* 3) si la baja tuvo acarreo, suma 1 */
        rh = alu(OP_ADD, rh, 1, 0);

    put_s("  "); put_hex(ah); put_c('_'); put_hex(al);
    put_s(" + "); put_hex(bh); put_c('_'); put_hex(bl); put_s("\n");
    put_s("    baja: "); put_hex(al); put_s(" + "); put_hex(bl);
    put_s(" = "); put_hex(rl); put_s("  C="); put_c((f & FLAG_C) ? '1' : '0'); put_s("\n");
    put_s("    alta: "); put_hex(ah); put_s(" + "); put_hex(bh);
    put_s((f & FLAG_C) ? " + 1" : " + 0"); put_s(" = "); put_hex(rh); put_s("\n");
    put_s("    resultado "); put_hex(rh); put_c('_'); put_hex(rl);
    put_ok(rh == (u32)(ref >> 32) && rl == (u32)ref);
}

/* ---------- 5. Demo 2: multiplicar desplazando y sumando ---------- */

/* Como la multiplicacion de la escuela, pero en binario: por cada bit 1 de B
 * se suma A (desplazado a esa posicion). Todo con operaciones de la ALU. */
static u32 mul_alu(u32 a, u32 b, int mostrar, u32 *ops)
{
    u32 r = 0, f, bit;

    *ops = 0;
    alu(OP_SRL, b, 0, &f); (*ops)++;              /* B = 0 ? lo dice el flag Z */
    while (!(f & FLAG_Z)) {
        bit = alu(OP_AND, b, 1, 0); (*ops)++;     /* bit bajo de B */
        if (bit) {
            r = alu(OP_ADD, r, a, 0); (*ops)++;   /* R = R + A */
        }
        if (mostrar) {
            put_s("    bit de B = "); put_dec(bit);
            put_s(bit ? "  -> R = R + A = " : "  -> R queda    = ");
            put_dec(r); put_s("   (A = "); put_dec(a); put_s(")\n");
        }
        a = alu(OP_SLL, a, 1, 0);    (*ops)++;    /* A = A << 1 */
        b = alu(OP_SRL, b, 1, &f);   (*ops)++;    /* B = B >> 1; Z = 1 si B quedo en 0 */
    }
    return r;
}

static void multiplicar(u32 a, u32 b, int mostrar)
{
    u32 ops, r;

    put_s("  "); put_dec(a); put_s(" x "); put_dec(b); put_s("\n");
    r = mul_alu(a, b, mostrar, &ops);
    put_s("    resultado "); put_dec(r); put_s(" con "); put_dec(ops);
    put_s(" operaciones de la ALU");
    put_ok(r == a * b);
}

/* ---------- 6. Demo 3: Fibonacci hasta que V avisa el desborde ---------- */

static void fibonacci(void)
{
    u32 a = 0, b = 1, s, f;                /* F(0) = 0, F(1) = 1 */
    u32 ra = 0, rb = 1, rs;                /* lo mismo calculado en C */
    int n = 1;

    while (1) {
        s  = alu(OP_ADD, a, b, &f);        /* F(n+1) = F(n-1) + F(n) */
        rs = ra + rb;
        n++;
        if (f & FLAG_V) {
            put_s("  F("); put_dec(n); put_s(") = "); put_sdec((s32)s);
            put_s("   V=1: no entra en 32 bits con signo\n");
            put_s("    (sin signo seria "); put_dec(s); put_s(")");
            put_ok(s == rs && n == 47);
            break;
        }
        if (n >= 43) {
            put_s("  F("); put_dec(n); put_s(") = "); put_sdec((s32)s); put_s("   V=0\n");
        }
        if (s != rs) errores++;
        a = b;  b = s;  ra = rb;  rb = rs;
    }
}

/* ---------- 7. Programa principal ---------- */

int main(void)
{
    estado[0] = 0;

    put_s("\n=== Demos de flags con la ALU de la FPGA ===\n");

    put_s("\n-- Demo 1: suma de 64 bits con una ALU de 32 (flag C) --\n");
    suma64(0x00000000, 0xFFFFFFFF, 0x00000000, 0x00000001);
    suma64(0x12345678, 0x9ABCDEF0, 0x0FEDCBA9, 0x87654321);

    put_s("\n-- Demo 2: multiplicar sin multiplicador (SLL, SRL, AND, ADD; flag Z) --\n");
    multiplicar(13, 11, 1);
    multiplicar(1234, 5678, 0);

    put_s("\n-- Demo 3: Fibonacci hasta el desborde (flag V) --\n");
    fibonacci();

    put_s("\nErrores contra C: "); put_dec(errores); put_s("\n");

    estado[1] = largo;
    estado[2] = errores;
    estado[0] = 0xDE30F1A6;
    return 0;
}
