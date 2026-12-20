    .section .text.entry, "ax"
    .global _start
    .align 2
_start:
    /* Clear .bss */
    lea     __bss_start, %a0
    lea     __bss_end, %a1
    moveq   #0, %d0
1:
    cmp.l   %a1, %a0
    bhs.s   2f
    move.l  %d0, (%a0)+
    bra.s   1b
2:
    /* Call C entry main(), returns uint32_t digest/status in %d0 */
    jsr     main
    rts
