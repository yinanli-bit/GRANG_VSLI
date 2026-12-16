#include "link.h"
#include <math.h>
#include <string.h>

const char *const names[3] = {"HAM7","BCH31","CRC64"};

void matrix(Matrix *m, Code id) {
    static const uint16_t perm[] = {6,2,5,1,3,7,4};
    *m = (Matrix){.code=id};
    if (id==HAM7) {
        m->n=7; m->r=3;
        memcpy(m->h,perm,sizeof perm);
    } else {
        unsigned g = id==BCH31 ? 0x769 : 0x11021;
        m->n = id==BCH31 ? 31 : 64;
        m->r = id==BCH31 ? 10 : 16;
        unsigned h=1;
        for (unsigned i=0;i<m->n;i++) {
            m->h[i]=h;                   // x^i mod g(x)
            h <<= 1;
            if (h >> m->r) h ^= g;
        }
    }
    m->k=m->n-m->r;
}

unsigned syndrome(const Matrix *m, uint64_t cw) {
    unsigned s=0;
    for (unsigned i=0;i<m->n;i++) if ((cw>>i)&1) s ^= m->h[i];
    return s;
}

uint64_t encode(const Matrix *m, uint64_t msg) {
    if (m->code!=HAM7) {
        uint64_t v=msg<<m->r;
        return v ^ syndrome(m,v);       // low r columns form an identity
    }
    unsigned v=(msg&1) | ((msg&2)<<1) | ((msg&12)<<2);
    unsigned s=syndrome(m,v);           // pivots h[3]=1, h[1]=2, h[6]=4
    return v | ((s&1)<<3) | (s&2) | ((s&4)<<4);
}

uint64_t message(const Matrix *m, uint64_t cw) {
    if (m->code!=HAM7) return cw>>m->r;
    return (cw&1) | ((cw>>1)&2) | ((cw>>2)&12);
}

// Nonzero seed. No hidden cache across frames or SEED commands.
uint32_t random32(uint32_t *state) {
    uint32_t x=*state;
    x ^= x<<13; x ^= x>>17; x ^= x<<5;
    return *state=x;
}

int quantize(double scaled, unsigned *clips) {
    double q=round(8*scaled);
    if (q>15) { ++*clips; return 15; }
    if (q< -16) { ++*clips; return -16; }
    return (int)q;
}

void pack(Frame *f, unsigned n) {
    f->hard=0;
    memset(f->words,0,sizeof f->words);
    for (unsigned i=0;i<n;i++) {
        unsigned j=5*i/32, shift=5*i%32;
        uint32_t q=(uint32_t)f->q[i]&31;
        if (f->q[i]>0) f->hard |= UINT64_C(1)<<i;
        f->words[j] |= q<<shift;
        if (shift>27) f->words[j+1] |= q>>(32-shift);
    }
}

void channel(Frame *f, const Matrix *m, uint32_t *state, double db, double scale, bool clean) {
    double var=m->n/(2.0*m->k*pow(10.0,db/10));
    f->clips=0;
    for (unsigned i=0;i<m->n;i+=2) {
        double a=0,b=0;
        if (!clean) {
            double radius=sqrt(-2*var*log(random32(state)*0x1p-32));
            double angle=6.283185307179586*random32(state)*0x1p-32;
            a=radius*cos(angle);
            b=radius*sin(angle);
        }
        for (unsigned j=i;j<i+2 && j<m->n;j++) {
            f->noise[j]=j==i ? a : b;
            f->y[j]=(((f->tx>>j)&1) ? 1.0 : -1.0)+f->noise[j];
            f->llr[j]=2*f->y[j]/var;
            f->q[j]=quantize(scale*f->llr[j],&f->clips);
        }
    }
    pack(f,m->n);
}
