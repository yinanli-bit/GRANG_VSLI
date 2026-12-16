ENTRY(_start)
MEMORY { DDR (rwx) : ORIGIN = 0x00100000, LENGTH = 8M }
SECTIONS {
    .text : { KEEP(*(.text.start)) *(.text*) } > DDR
    .rodata : { *(.rodata*) } > DDR
    .ARM.exidx : { *(.ARM.exidx*) } > DDR
    .data : { *(.data*) } > DDR
    .bss (NOLOAD) : {
        . = ALIGN(8); __bss_start = .;
        *(.bss*) *(COMMON)
        . = ALIGN(8); __bss_end = .;
        end = .;
    } > DDR
    _stack_top = ORIGIN(DDR) + LENGTH(DDR);
}
