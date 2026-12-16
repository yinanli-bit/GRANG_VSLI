// AX7020, PS7 init from the matching XSA. UART1 and SCU global timer
// offsets follow xuartps_hw.h and the Cortex-A9 standalone BSP xtime_l.h.
#include "io.h"
#define MMIO(a) (*(volatile uint32_t *)(uintptr_t)(a))
#define UART(a) MMIO(0xe0001000u+(a))
#define TIMER(a) MMIO(0xf8f00200u+(a))

uint32_t read_reg(unsigned a) {
    uint32_t v=MMIO(0x43c00000u+a);
    __asm__ volatile("dmb sy" ::: "memory");
    return v;
}

void write_reg(unsigned a, uint32_t v) {
    MMIO(0x43c00000u+a)=v;
    __asm__ volatile("dmb sy" ::: "memory");
}

uint64_t ticks(void) {
    uint32_t hi,lo;
    do {
        hi=TIMER(4);
        lo=TIMER(0);
    } while (hi!=TIMER(4));
    return ((uint64_t)hi<<32)|lo;
}

int receive(void) {
    if (UART(0x2c)&2) return -1;
    return UART(0x30)&255;
}

void send_text(const char *s) {
    while (*s) {
        while (UART(0x2c)&16) {}
        UART(0x30)=(unsigned char)*s++;
    }
}

int main(void) {
    UART(0)=0x28;
    UART(4)=0x20;       // 8N1, reference clock 100 MHz
    UART(0x18)=62;
    UART(0x34)=13;      // 100e6/(62*14) = 115207.37
    UART(0)=3;
    while (UART(0)&3) {}
    UART(0)=0x14;
    TIMER(8)=1;
    boot();
    for (;;) poll();
}
