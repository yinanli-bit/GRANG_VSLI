#pragma once
#include <stdint.h>
#include <stdbool.h>

typedef enum { HAM7, BCH31, CRC64 } Code;
typedef struct {
    Code code;
    unsigned n, k, r;
    uint16_t h[64];
} Matrix;
typedef struct {
    uint64_t tx, hard;
    double noise[64], y[64], llr[64];
    int8_t q[64];
    uint32_t words[10];
    unsigned clips;
} Frame;

extern const char *const names[3];
void matrix(Matrix *m, Code id);
unsigned syndrome(const Matrix *m, uint64_t cw);
uint64_t encode(const Matrix *m, uint64_t msg);
uint64_t message(const Matrix *m, uint64_t cw);
uint32_t random32(uint32_t *state);
int quantize(double scaled, unsigned *clips);
void pack(Frame *f, unsigned n);
void channel(Frame *f, const Matrix *m, uint32_t *state, double db, double scale, bool clean);
