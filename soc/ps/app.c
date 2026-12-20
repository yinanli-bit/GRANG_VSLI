#include "io.h"
#include <stdio.h>
#include <stdarg.h>
#include <stdlib.h>
#include <math.h>
#include <string.h>

typedef struct {
    unsigned lw, hw, frames, seed;
    double db, scale, step, end;
    uint64_t tx;
    bool batch;
    enum { AWGN, CLEAN, DIRECT } source;
    int8_t q[64];
} Settings;

typedef struct {
    uint64_t pre, post, info, pre_frames, post_frames, exhausted, undetected, nonzero;
    uint64_t clips, cycles, valid, timeouts, errors, min, max;
    uint32_t initial;
    uint64_t begin;
} Stats;

static Matrix m;
static Settings p={.lw=40,.hw=8,.frames=1000,.seed=12345,.db=2,.scale=0.125};
static uint32_t rng=12345;
static enum { IDLE, READY_STATE, RUNNING, COMPLETE, ERROR_STATE } state;
static Stats stats;
static Frame frame;
static double db;
static unsigned point;
static char line[320];
static unsigned used;
static bool overflow, busy_line;

static void say(const char *fmt, ...) {
    char buf[384];
    va_list ap;
    va_start(ap,fmt);
    vsnprintf(buf,sizeof buf,fmt,ap);
    va_end(ap);
    send_text(buf);
}

static void set_state(int next) {
    state=next;
    write_reg(GPIO,p.batch | ((state==RUNNING)<<1) | ((state==COMPLETE)<<2) | ((state==ERROR_STATE)<<3));
}

static void status(void) {
    static const char *const states[]={"IDLE","READY","RUNNING","COMPLETE","ERROR"};
    static const char *const modes[]={"AWGN","CLEAN","DIRECT"};
    say("%s %s %s %s SNR=%.6g END=%.6g STEP=%.6g LW=%u HW=%u FRAMES=%u SEED=%u RNG=%u SCALE=%.8g "
        "MSG=0x%llX CW=0x%llX PL=0x%03X PL_HZ=%u\r\n",states[state],p.batch?"BATCH":"MANUAL",names[m.code],
        p.batch?"AWGN":modes[p.source],p.db,p.step?p.end:p.db,p.step,p.lw,p.hw,p.frames,p.seed,rng,p.scale,
        (unsigned long long)message(&m,p.tx),(unsigned long long)p.tx,(unsigned)read_reg(STATUS),PL_HZ);
    if (state!=RUNNING) send_text("READY. Press KEY1 to start.\r\n");
}

static unsigned bits(uint64_t x) {
    unsigned n=0;
    while (x) { n++; x &= x-1; }
    return n;
}

static void manual(Result r, uint32_t initial) {
    say("MANUAL %s %s SNR=%.6g LW=%u HW=%u RNG=%u SCALE=%.8g MSG=0x%llX TX=0x%llX\r\n",
        names[m.code],p.source==DIRECT?"DIRECT":p.source==CLEAN?"CLEAN":"AWGN",db,p.lw,p.hw,
        initial,p.scale,(unsigned long long)message(&m,p.tx),(unsigned long long)p.tx);
    if (p.source!=DIRECT) {
        const double *values[]={frame.noise,frame.y,frame.llr};
        const char *labels[]={"NOISE","RX","LLR"};
        send_text("BPSK");
        for (unsigned i=0;i<m.n;i++) say(" %d",(p.tx>>i)&1 ? 1 : -1);
        for (unsigned k=0;k<3;k++) {
            say("\r\n%s",labels[k]);
            for (unsigned i=0;i<m.n;i++) say(" %.7g",values[k][i]);
        }
        send_text("\r\n");
    }
    send_text("Q");
    for (unsigned i=0;i<m.n;i++) say(" %d",frame.q[i]);
    say("\r\nHARD=0x%llX S0=0x%X PL_CW=0x%llX MSG_OUT=0x%llX S1=0x%X PRE=%u POST=%u "
        "DECODE_FAIL=%u MATCH=%d CYCLES=%u US=%.3f CLIPS=%u\r\n",
        (unsigned long long)frame.hard,syndrome(&m,frame.hard),(unsigned long long)r.cw,
        (unsigned long long)message(&m,r.cw),syndrome(&m,r.cw),bits(p.tx^frame.hard),
        bits(p.tx^r.cw),r.fail,p.tx==r.cw,r.cycles,r.cycles*1e6/PL_HZ,frame.clips);
}

static void accumulate(Result r) {
    uint64_t before=frame.tx^frame.hard, after=frame.tx^r.cw;
    unsigned syn=syndrome(&m,r.cw);
    stats.valid++;
    stats.pre+=bits(before);
    stats.post+=bits(after);
    stats.info+=bits(message(&m,after));
    stats.pre_frames+=before!=0;
    stats.post_frames+=after!=0;
    stats.exhausted+=r.fail;
    stats.undetected+=!r.fail && !syn && after!=0;
    stats.nonzero+=syn!=0;
    stats.clips+=frame.clips;
    if (r.cycles<stats.min) stats.min=r.cycles;
    if (r.cycles>stats.max) stats.max=r.cycles;
    stats.cycles+=r.cycles;
}

static double ratio(uint64_t a, uint64_t b) {
    return b ? (double)a/b : NAN;
}

static void summary(const char *why) {
    uint64_t dt=ticks()-stats.begin, n=stats.valid, bad=stats.errors+stats.timeouts;
    uint64_t cw=n*m.n, info=n*m.k;
    send_text("FIELDS,code,n,k,r,db,lw,hw,seed,rng_start,rng_end,scale,pl_hz,requested,attempted,valid,"
        "cw_bits,info_bits,pre_bits,post_bits,info_errors,pre_frames,post_frames,exhausted,undetected,"
        "nonzero,timeouts,io_errors,clips,min_cycles,max_cycles,total_cycles,ps_ticks,"
        "pre_ber,post_ber,info_ber,pre_bler,post_bler,clip_rate,exception_rate,avg_cycles,"
        "core_mbps,historical_mbps,system_mbps,reason\r\n");
    say("DATA,%s,%u,%u,%u,%.9g,%u,%u,%u,%u,%u,%.9g,%u,%u,",names[m.code],m.n,m.k,m.r,
        db,p.lw,p.hw,p.seed,stats.initial,rng,p.scale,PL_HZ,p.frames);
    uint64_t counts[]={n+bad,n,cw,info,stats.pre,stats.post,stats.info,stats.pre_frames,stats.post_frames,
        stats.exhausted,stats.undetected,stats.nonzero,stats.timeouts,stats.errors,stats.clips,
        n?stats.min:0,stats.max,stats.cycles,dt};
    for (unsigned i=0;i<sizeof counts/sizeof *counts;i++) say("%llu,",(unsigned long long)counts[i]);
    say("%.10g,%.10g,%.10g,%.10g,%.10g,%.10g,%.10g,%.10g,%.10g,%.10g,%.10g,%s\r\n",
        ratio(stats.pre,cw),ratio(stats.post,cw),ratio(stats.info,info),ratio(stats.pre_frames,n),
        ratio(stats.post_frames,n),ratio(stats.clips,cw),ratio(bad,n+bad),ratio(stats.cycles,n),
        ratio(info,stats.cycles)*PL_HZ/1e6,ratio(info,stats.cycles+n)*PL_HZ/1e6,
        ratio(info,dt)*TICKS_PER_S/1e6,why);
}

static void begin_point(void) {
    db=p.db+point*p.step;
    stats=(Stats){.initial=rng,.min=UINT64_MAX,.begin=ticks()};
}

static void finish(int next) {
    write_reg(CMD,ACK);
    set_state(next);
    if (next==ERROR_STATE) send_text("ERROR. PL reset. Check connection and retry.\r\n");
    else send_text("COMPLETE\r\n");
    status();
}

static void start_task(void) {
    set_state(RUNNING);
    write_reg(CMD,ACK);
    if (configure(&m,p.lw,p.hw)!=OK) {
        say("ERROR CONFIG status=0x%X valid=0\r\n",(unsigned)read_reg(STATUS));
        recover();
        finish(ERROR_STATE);
        return;
    }
    send_text("RUNNING\r\n");
    point=0;
    begin_point();
}

// At most one frame between two UART polls. Each sweep point has its own
// denominator and starting PRNG state. No UART progress in the timed loop.
static void step(void) {
    frame.tx=p.tx;
    if (p.batch) {
        uint64_t random=random32(&rng);
        random=(random<<32)|random32(&rng);
        frame.tx=encode(&m,random & ((UINT64_C(1)<<m.k)-1));
    }
    if (!p.batch && p.source==DIRECT) {
        memcpy(frame.q,p.q,sizeof p.q);
        frame.clips=0;
        pack(&frame,m.n);
    } else channel(&frame,&m,&rng,db,p.scale,!p.batch && p.source==CLEAN);
    Result result;
    int rc=syndrome(&m,frame.tx) ? IO_ERROR : decode(&frame,&result);
    if (rc!=OK) {
        if (rc==TIMED_OUT) stats.timeouts++; else stats.errors++;
        if (p.batch) summary("ERROR");
        say("ERROR %s status=0x%X\r\n",rc==TIMED_OUT?"TIMEOUT":"INTERFACE",(unsigned)read_reg(STATUS));
        recover();
        finish(ERROR_STATE);
    } else if (!p.batch) {
        manual(result,stats.initial);
        finish(COMPLETE);
    } else {
        accumulate(result);
        if (stats.valid==p.frames) {
            summary("COMPLETE");
            point++;
            if (p.step>0 && p.db+point*p.step<=p.end+1e-9) begin_point();
            else finish(COMPLETE);
        }
    }
}

static bool number(const char *s, double lo, double hi, double *v) {
    char *end;
    double x=strtod(s,&end);
    if (s==end || *end || !isfinite(x) || x<lo || x>hi) return false;
    *v=x;
    return true;
}

static bool integer(const char *s, int lo, unsigned hi, unsigned *v) {
    char *end;
    long long x=strtoll(s,&end,10);
    if (s==end || *end || x<lo || x>(long long)hi) return false;
    *v=(unsigned)x;
    return true;
}

// Binary must be full width. Hex may omit leading zeros, never high bits.
static bool parse_bits(const char *s, unsigned width, uint64_t *v) {
    int base=2;
    if (!strncmp(s,"0x",2) || !strncmp(s,"0X",2)) { base=16; s+=2; }
    else if (!strncmp(s,"0b",2) || !strncmp(s,"0B",2)) s+=2;
    size_t len=strlen(s);
    if (!len || (base==2 ? len!=width : len>(width+3)/4)) return false;
    if (strspn(s,base==2?"01":"0123456789abcdefABCDEF")!=len) return false;
    *v=strtoull(s,NULL,base);
    return width==64 || (*v>>width)==0;
}

static bool command(void) {
    char *a[65];
    unsigned n=0;
    for (char *s=strtok(line," \t");s;s=strtok(NULL," \t")) {
        if (n==65) return false;
        a[n++]=s;
    }
    if (!n) return true;
    const char *cmd=a[0];
    if (state==RUNNING || busy_line) {
        if (state==RUNNING && n==1 && !strcmp(cmd,"STOP") && p.batch) {
            summary("STOP");
            finish(COMPLETE);
        } else send_text("BUSY. STOP only.\r\n");
        return true;
    }
    if (n==1 && !strcmp(cmd,"RUN")) { start_task(); return true; }
    if (n==1 && !strcmp(cmd,"HELP")) {
        send_text("STATUS | MODE MANUAL/BATCH | CODE HAM7/BCH31/CRC64 | SNR dB | SWEEP first last step | "
            "LW 1..40 | HW 1..8 | FRAMES 1..100000000 | SEED 1..4294967295 | SCALE 0.0001..16 | "
            "MSG/CW 0xHEX or binary | CHANNEL AWGN/CLEAN | LLR q0 ... qN-1 | RUN | STOP\r\n");
    } else if (n==1 && !strcmp(cmd,"STATUS")) { status(); return true; }
    else if (n==4 && !strcmp(cmd,"SWEEP")) {
        double first,last,inc;
        if (!number(a[1],-20,30,&first) || !number(a[2],first,30,&last) ||
            !number(a[3],0.01,50,&inc)) return false;
        p.db=first; p.end=last; p.step=inc;
    } else if (n==m.n+1 && !strcmp(cmd,"LLR")) {
        int8_t q[64]={0};
        for (unsigned i=0;i<m.n;i++) {
            unsigned x;
            if (!integer(a[i+1],-16,15,&x)) return false;
            q[i]=(int8_t)x;
        }
        memcpy(p.q,q,sizeof q);
        p.source=DIRECT;
    } else if (n!=2) return false;
    else if (!strcmp(cmd,"MODE")) {
        if (strcmp(a[1],"MANUAL") && strcmp(a[1],"BATCH")) return false;
        p.batch=!strcmp(a[1],"BATCH");
    } else if (!strcmp(cmd,"CODE")) {
        unsigned i=0;
        while (i<3 && strcmp(a[1],names[i])) i++;
        if (i==3) return false;
        matrix(&m,(Code)i);
        p.tx=0; p.source=AWGN;
    } else if (!strcmp(cmd,"MSG") || !strcmp(cmd,"CW")) {
        uint64_t v;
        bool msg=!strcmp(cmd,"MSG");
        if (!parse_bits(a[1],msg?m.k:m.n,&v)) return false;
        if (!msg && syndrome(&m,v)) {
            send_text("Invalid syndrome. Use a valid CW or MSG.\r\n");
            return false;
        }
        p.tx=msg?encode(&m,v):v;
        p.source=AWGN;
    } else if (!strcmp(cmd,"CHANNEL")) {
        if (strcmp(a[1],"AWGN") && strcmp(a[1],"CLEAN")) return false;
        p.source=!strcmp(a[1],"AWGN")?AWGN:CLEAN;
    } else if (!strcmp(cmd,"SNR")) {
        if (!number(a[1],-20,30,&p.db)) return false;
        p.step=0;
    } else if (!strcmp(cmd,"SEED")) {
        if (!integer(a[1],1,UINT32_MAX,&p.seed)) return false;
        rng=p.seed;
    } else if (!strcmp(cmd,"SCALE")) {
        if (!number(a[1],0.0001,16,&p.scale)) return false;
    } else if (!strcmp(cmd,"LW")) {
        if (!integer(a[1],1,40,&p.lw)) return false;
    } else if (!strcmp(cmd,"HW")) {
        if (!integer(a[1],1,8,&p.hw)) return false;
    } else if (!strcmp(cmd,"FRAMES")) {
        if (!integer(a[1],1,100000000,&p.frames)) return false;
    } else return false;
    set_state(READY_STATE);
    status();
    return true;
}

void boot(void) {
    matrix(&m,BCH31);
    recover();
    set_state(READY_STATE);
    send_text("ORB8 1.0 | HELP\r\n");
    status();
}

void poll(void) {
    for (int i=0;i<64;i++) {
        int c=receive();
        if (c<0) break;
        if (c=='\r' || c=='\n') {
            line[used]=0;
            if (overflow || (used && !command())) send_text("ERR invalid command or range. HELP\r\n");
            used=0; overflow=false; busy_line=false;
            if (state!=RUNNING) break;
        } else {
            busy_line |= state==RUNNING;
            if (used==sizeof line-1 || (c<32 && c!='\t') || c>126) overflow=true;
            else line[used++]=(char)c;
        }
    }
    if (state!=RUNNING && (read_reg(STATUS)&KEY)) {
        busy_line=used!=0;
        start_task();
    }
    if (state==RUNNING) step();
}
