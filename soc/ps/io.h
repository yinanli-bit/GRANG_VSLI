#pragma once
#include "link.h"

enum { ID=0, VERSION=4, CMD=8, STATUS=12, HEADER=16, COLUMN=20, COUNT=24,
       LIMIT=28, CYCLES=32, LO=36, HI=40, GPIO=44, INPUT=64 };
enum { READY=1, BUSY=2, DONE=4, FAIL=8, INVALID=16, ILLEGAL=32, TIMEOUT=64,
       LOAD=128, CFG_READY=256, KEY=512 };
enum { RESET=1, CLEAR=2, CONFIGURE=4, START=8, ACK=16 };
enum { OK, TIMED_OUT, IO_ERROR };
#ifndef PL_MHZ
#define PL_MHZ 100
#endif
#define PL_HZ (PL_MHZ * 1000000u)
#define TICKS_PER_S (666666666.0/2)

uint32_t read_reg(unsigned addr);
void write_reg(unsigned addr, uint32_t value);
uint64_t ticks(void);
int receive(void); // -1 when RX empty
void send_text(const char *s);

typedef struct { uint64_t cw; unsigned cycles, fail; } Result;
int configure(const Matrix *m, unsigned lw, unsigned hw);
int decode(const Frame *f, Result *out);
void recover(void);
void boot(void);
void poll(void);
