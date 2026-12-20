OUTPUT_ARCH(m68k)
ENTRY(_start)

MEMORY {
    FASTRAM (rwx) : ORIGIN = 0x08000000, LENGTH = 96K
}

SECTIONS {
    .text : {
        *(.text.entry)
        *(.text .text.*)
        *(.rodata .rodata.*)
        . = ALIGN(4);
    } > FASTRAM

    .data : {
        *(.data .data.*)
        . = ALIGN(4);
    } > FASTRAM

    .bss (NOLOAD) : {
        __bss_start = .;
        *(.bss .bss.*)
        *(COMMON)
        . = ALIGN(4);
        __bss_end = .;
    } > FASTRAM

    /DISCARD/ : {
        *(.comment)
        *(.note*)
        *(.eh_frame*)
    }
}
