#include "io.h"

static uint32_t loaded;

void recover(void) {
    write_reg(CMD,RESET);
    loaded=0;
}

int configure(const Matrix *m, unsigned lw, unsigned hw) {
    uint32_t header=m->n | (m->r<<7) | (lw<<12) | (hw<<18);
    if (read_reg(ID)!=0x4f524238 || read_reg(VERSION)!=0x10000) return IO_ERROR;
    unsigned s=read_reg(STATUS);
    if (loaded==header && (s&READY)) return OK;
    if (!(s&CFG_READY) || (s&(TIMEOUT|ILLEGAL|INVALID))) return IO_ERROR;
    write_reg(HEADER,header);
    write_reg(CMD,CONFIGURE);
    for (unsigned i=0;i<m->n;i++) {
        if (!(read_reg(STATUS)&LOAD)) return IO_ERROR;
        write_reg(COLUMN,m->h[i]);
    }
    if (read_reg(COUNT)!=m->n || !(read_reg(STATUS)&READY)) return IO_ERROR;
    loaded=header;
    return OK;
}

int decode(const Frame *f, Result *out) {
    if (!(read_reg(STATUS)&READY)) return IO_ERROR;
    for (unsigned i=0;i<10;i++) write_reg(INPUT+4*i,f->words[i]);
    write_reg(CMD,START); // accepted START atomically clears old DONE
    uint64_t t=ticks();
    for (;;) {
        unsigned s=read_reg(STATUS);
        if (s&TIMEOUT) return TIMED_OUT;
        if (s&(INVALID|ILLEGAL)) return IO_ERROR;
        if (s&DONE) {
            out->fail=!!(s&FAIL);
            out->cw=read_reg(LO);
            out->cw|=(uint64_t)read_reg(HI)<<32;
            out->cycles=read_reg(CYCLES);
            return out->cycles && (s&READY) ? OK : IO_ERROR;
        }
        if (ticks()-t>(uint64_t)(TICKS_PER_S/100)) return TIMED_OUT;
    }
}
