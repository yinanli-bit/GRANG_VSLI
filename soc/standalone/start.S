/* Debug launch on Cortex-A9 #0 after system reset and XSA ps7_init.
 * DDR initialized, MMU/caches off. Polling only. No boot image or FSBL. */
.syntax unified
.cpu cortex-a9
.fpu vfpv3
.arm
.section .text.start,"ax"
.global _start
_start:
    cpsid if
    cps #0x13
    ldr sp, =_stack_top
    mrc p15, 0, r0, c1, c0, 2
    orr r0, r0, #(0xf << 20)
    mcr p15, 0, r0, c1, c0, 2
    isb
    mov r0, #0x40000000
    vmsr fpexc, r0
    mov r0, #0
    vmsr fpscr, r0
    ldr r1, =__bss_start
    ldr r2, =__bss_end
1:  cmp r1, r2
    strlo r0, [r1], #4
    blo 1b
    bl main
2:  b 2b
