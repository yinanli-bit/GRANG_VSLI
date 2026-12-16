// MMIO adapter for the CPU instruction test. No reference decoder or canned responses.
#include "Vorb_axi.h"
#include <cassert>

static Vorb_axi dut;
static void tick() {
    dut.aclk=0; dut.eval();
    dut.aclk=1; dut.eval();
}

extern "C" void init() {
    dut.key_n=1;
    dut.aresetn=0;
    tick(); tick();
    dut.aresetn=1;
    tick();
}

extern "C" void key(int released) {
    dut.key_n=released;
    for (int i=0;i<12;i++) tick();
}

extern "C" void put(unsigned addr, unsigned data) {
    dut.s_axi_awaddr=addr; dut.s_axi_wdata=data; dut.s_axi_wstrb=15;
    dut.s_axi_wvalid=dut.s_axi_awvalid=1;
    assert(dut.s_axi_awready && dut.s_axi_wready);
    tick();
    dut.s_axi_wvalid=dut.s_axi_awvalid=0;
    tick();
    assert(dut.s_axi_bvalid && !dut.s_axi_bresp);
    dut.s_axi_bready=1;
    tick();
    dut.s_axi_bready=0;
}

extern "C" unsigned get(unsigned addr) {
    dut.s_axi_araddr=addr;
    assert(dut.s_axi_arready);
    dut.s_axi_arvalid=1;
    tick();
    dut.s_axi_arvalid=0;
    assert(dut.s_axi_rvalid && !dut.s_axi_rresp);
    unsigned v=dut.s_axi_rdata;
    dut.s_axi_rready=1;
    tick();
    dut.s_axi_rready=0;
    return v;
}
