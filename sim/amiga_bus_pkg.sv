package amiga_bus_pkg;

    typedef enum logic [3:0] {
        SPACE_IACK        = 4'd0,  // FC == 3'b111 interrupt acknowledge
        SPACE_CHIP_RAM    = 4'd1,  // $000000-$1FFFFF (when not OVL read)
        SPACE_ZORRO2_FAST = 4'd2,  // $00200000-$009FFFFF (up to 8 MB local SDRAM)
        SPACE_CIA         = 4'd3,  // $BFD000-$BFFFFF (motherboard 8520 CIAs)
        SPACE_RANGER_RAM  = 4'd4,  // $C00000-$D7FFFF (motherboard slow/Ranger RAM)
        SPACE_CUSTOM      = 4'd5,  // $DFF000-$DFFFFF & mirrors ($D80000-$DFFFFF)
        SPACE_AUTOCONFIG  = 4'd6,  // $E80000-$E8FFFF (Zorro II autoconfig)
        SPACE_ROM         = 4'd7,  // $F80000-$FFFFFF (and $000000-$07FFFF read when OVL)
        SPACE_EXT_ROM     = 4'd8,  // $E00000-$E7FFFF (extended ROM)
        SPACE_CPU_FAST    = 4'd9,  // $08000000-$08FFFFFF (16 MB CPU-local Fast RAM)
        SPACE_MB_OTHER    = 4'd10, // Reserved/other 24-bit space -> motherboard bus
        SPACE_UNMAPPED_32 = 4'd11  // Non-zero high byte that would alias into Fast RAM
    } amiga_space_e;

    typedef enum logic [1:0] {
        SZ_BYTE = 2'b00,
        SZ_WORD = 2'b01,
        SZ_LONG = 2'b10
    } bus_size_e;

endpackage
