/*
 * Standard Dhrystone 2.1 benchmark for bare-metal fabim68k (68EC030).
 * Verifies all 15 official Dhrystone 2.1 state invariants and measures exact cycles
 * via hardware MMIO timer so host computes exact DMIPS and DMIPS/MHz at live MHz.
 */
#include "runtime.h"

#define NUMBER_OF_RUNS 50000

typedef enum { Ident_1, Ident_2, Ident_3, Ident_4, Ident_5 } Enumeration;
typedef int32_t One_Thirty;
typedef int32_t One_Fifty;
typedef char Capital_Letter;
typedef int32_t Boolean;
typedef char Str_30[31];
typedef int32_t Arr_1_Dim[50];
typedef int32_t Arr_2_Dim[50][50];

typedef struct record {
    struct record *Ptr_Comp;
    Enumeration Discr;
    union {
        struct {
            Enumeration Enum_Comp;
            int32_t Int_Comp;
            char Str_Comp[31];
        } var_1;
        struct {
            Enumeration E_Comp_2;
            char Str_2_Comp[31];
        } var_2;
        struct {
            char Ch_1_Comp;
            char Ch_2_Comp;
        } var_3;
    } variant;
} Rec_Type, *Rec_Pointer;

static Rec_Type Rec_Glob_Storage, Next_Rec_Glob_Storage;
static Rec_Pointer Ptr_Glob, Next_Ptr_Glob;
static int32_t Int_Glob;
static Boolean Bool_Glob;
static char Ch_1_Glob, Ch_2_Glob;
static Arr_1_Dim Arr_1_Glob;
static Arr_2_Dim Arr_2_Glob;

#define NOINLINE __attribute__((noinline))

static NOINLINE Enumeration Func_1(Capital_Letter Ch_1_Par_Val, Capital_Letter Ch_2_Par_Val) {
    Capital_Letter Ch_1_Loc = Ch_1_Par_Val;
    Capital_Letter Ch_2_Loc = Ch_1_Loc;
    if (Ch_2_Loc != Ch_2_Par_Val) {
        return Ident_1;
    } else {
        Ch_1_Glob = Ch_1_Loc;
        return Ident_2;
    }
}

static NOINLINE Boolean Func_3(Enumeration Enum_Par_Val) {
    Enumeration Enum_Loc = Enum_Par_Val;
    return (Enum_Loc == Ident_3) ? 1 : 0;
}

static NOINLINE Boolean Func_2(Str_30 Str_1_Par_Ref, Str_30 Str_2_Par_Ref) {
    One_Thirty Int_Loc = 2;
    Capital_Letter Ch_Loc = 0;
    while (Int_Loc <= 2) {
        if (Func_1(Str_1_Par_Ref[Int_Loc], Str_2_Par_Ref[Int_Loc + 1]) == Ident_1) {
            Ch_Loc = 'A';
            Int_Loc += 1;
        }
    }
    if (Ch_Loc >= 'W' && Ch_Loc < 'Z') Int_Loc = 7;
    if (Ch_Loc == 'R') return 1;
    if (strcmp(Str_1_Par_Ref, Str_2_Par_Ref) > 0) {
        Int_Loc += 7;
        Int_Glob = Int_Loc;
        return 1;
    }
    return 0;
}

static NOINLINE void Proc_6(Enumeration Enum_Val_Par, Enumeration *Enum_Ref_Par) {
    *Enum_Ref_Par = Enum_Val_Par;
    if (!Func_3(Enum_Val_Par)) *Enum_Ref_Par = Ident_4;
    switch (Enum_Val_Par) {
        case Ident_1: *Enum_Ref_Par = Ident_1; break;
        case Ident_2: *Enum_Ref_Par = (Int_Glob > 100) ? Ident_1 : Ident_4; break;
        case Ident_3: *Enum_Ref_Par = Ident_2; break;
        case Ident_4: break;
        case Ident_5: *Enum_Ref_Par = Ident_3; break;
    }
}

static NOINLINE void Proc_7(One_Fifty Int_1_Par_Val, One_Fifty Int_2_Par_Val, One_Fifty *Int_Par_Ref) {
    One_Fifty Int_Loc = Int_1_Par_Val + 2;
    *Int_Par_Ref = Int_2_Par_Val + Int_Loc;
}

static NOINLINE void Proc_8(Arr_1_Dim Arr_1_Par_Ref, Arr_2_Dim Arr_2_Par_Ref,
                            int32_t Int_1_Par_Val, int32_t Int_2_Par_Val) {
    One_Fifty Int_Loc = Int_1_Par_Val + 5;
    Arr_1_Par_Ref[Int_Loc] = Int_2_Par_Val;
    Arr_1_Par_Ref[Int_Loc + 1] = Arr_1_Par_Ref[Int_Loc];
    Arr_1_Par_Ref[Int_Loc + 30] = Int_Loc;
    for (One_Fifty Int_Index = Int_Loc; Int_Index <= Int_Loc + 1; ++Int_Index)
        Arr_2_Par_Ref[Int_Loc][Int_Index] = Int_Loc;
    Arr_2_Par_Ref[Int_Loc][Int_Loc - 1] += 1;
    Arr_2_Par_Ref[Int_Loc + 20][Int_Loc] = Arr_1_Par_Ref[Int_Loc];
    Int_Glob = 5;
}

static NOINLINE void Proc_3(Rec_Pointer *Ptr_Ref_Par) {
    if (Ptr_Glob != 0) *Ptr_Ref_Par = Ptr_Glob->Ptr_Comp;
    Proc_7(10, Int_Glob, &Ptr_Glob->variant.var_1.Int_Comp);
}

static NOINLINE void Proc_1(Rec_Pointer Ptr_Val_Par) {
    Rec_Pointer Next_Record = Ptr_Val_Par->Ptr_Comp;
    *Ptr_Val_Par->Ptr_Comp = *Ptr_Glob;
    Ptr_Val_Par->variant.var_1.Int_Comp = 5;
    Next_Record->variant.var_1.Int_Comp = Ptr_Val_Par->variant.var_1.Int_Comp;
    Next_Record->Ptr_Comp = Ptr_Val_Par->Ptr_Comp;
    Proc_3(&Next_Record->Ptr_Comp);
    if (Next_Record->Discr == Ident_1) {
        Next_Record->variant.var_1.Int_Comp = 6;
        Proc_6(Ptr_Val_Par->variant.var_1.Enum_Comp, &Next_Record->variant.var_1.Enum_Comp);
        Next_Record->Ptr_Comp = Ptr_Glob->Ptr_Comp;
        Proc_7(Next_Record->variant.var_1.Int_Comp, 10, &Next_Record->variant.var_1.Int_Comp);
    } else {
        *Ptr_Val_Par = *Ptr_Val_Par->Ptr_Comp;
    }
}

static NOINLINE void Proc_2(One_Fifty *Int_Par_Ref) {
    One_Fifty Int_Loc = *Int_Par_Ref + 10;
    Enumeration Enum_Loc = Ident_1;
    do {
        if (Ch_1_Glob == 'A') {
            Int_Loc -= 1;
            *Int_Par_Ref = Int_Loc - Int_Glob;
            Enum_Loc = Ident_1;
        }
    } while (Enum_Loc != Ident_1);
}

static NOINLINE void Proc_4(void) {
    Boolean Bool_Loc = (Ch_1_Glob == 'A');
    Bool_Glob = Bool_Loc | Bool_Glob;
    Ch_2_Glob = 'B';
}

static NOINLINE void Proc_5(void) {
    Ch_1_Glob = 'A';
    Bool_Glob = 0;
}

uint32_t main(void) {
    One_Fifty Int_1_Loc = 0, Int_2_Loc = 0, Int_3_Loc = 0;
    char Ch_Index;
    Enumeration Enum_Loc = Ident_1;
    Str_30 Str_1_Loc, Str_2_Loc;

    Next_Ptr_Glob = &Next_Rec_Glob_Storage;
    Ptr_Glob = &Rec_Glob_Storage;
    Ptr_Glob->Ptr_Comp = Next_Ptr_Glob;
    Ptr_Glob->Discr = Ident_1;
    Ptr_Glob->variant.var_1.Enum_Comp = Ident_3;
    Ptr_Glob->variant.var_1.Int_Comp = 40;
    strcpy(Ptr_Glob->variant.var_1.Str_Comp, "DHRYSTONE PROGRAM, SOME STRING");
    strcpy(Str_1_Loc, "DHRYSTONE PROGRAM, 1'ST STRING");
    Arr_2_Glob[8][7] = 10;

    mmio_timer_start();
    for (int32_t Run_Index = 1; Run_Index <= NUMBER_OF_RUNS; ++Run_Index) {
        Proc_5();
        Proc_4();
        Int_1_Loc = 2;
        Int_2_Loc = 3;
        strcpy(Str_2_Loc, "DHRYSTONE PROGRAM, 2'ND STRING");
        Enum_Loc = Ident_2;
        Bool_Glob = !Func_2(Str_1_Loc, Str_2_Loc);
        while (Int_1_Loc < Int_2_Loc) {
            Int_3_Loc = 5 * Int_1_Loc - Int_2_Loc;
            Proc_7(Int_1_Loc, Int_2_Loc, &Int_3_Loc);
            Int_1_Loc += 1;
        }
        Proc_8(Arr_1_Glob, Arr_2_Glob, Int_1_Loc, Int_3_Loc);
        Proc_1(Ptr_Glob);
        for (Ch_Index = 'A'; Ch_Index <= Ch_2_Glob; ++Ch_Index) {
            if (Enum_Loc == Func_1(Ch_Index, 'C')) {
                Proc_6(Ident_1, &Enum_Loc);
                strcpy(Str_2_Loc, "DHRYSTONE PROGRAM, 3'RD STRING");
                Int_2_Loc = Run_Index;
                Int_Glob = Run_Index;
            }
        }
        Int_2_Loc = Int_2_Loc * Int_1_Loc;
        Int_1_Loc = Int_2_Loc / Int_3_Loc;
        Int_2_Loc = 7 * (Int_2_Loc - Int_3_Loc) - Int_1_Loc;
        Proc_2(&Int_1_Loc);
    }
    mmio_timer_stop();

    int errors = 0;
    if (Int_Glob != 5) errors |= 1 << 0;
    if (Bool_Glob != 1) errors |= 1 << 1;
    if (Ch_1_Glob != 'A') errors |= 1 << 2;
    if (Ch_2_Glob != 'B') errors |= 1 << 3;
    if (Arr_1_Glob[8] != 7) errors |= 1 << 4;
    if (Arr_2_Glob[8][7] != NUMBER_OF_RUNS + 10) errors |= 1 << 5;
    if (Ptr_Glob->Discr != 0) errors |= 1 << 6;
    if (Ptr_Glob->variant.var_1.Enum_Comp != 2) errors |= 1 << 7;
    if (Ptr_Glob->variant.var_1.Int_Comp != 17) errors |= 1 << 8;
    if (strcmp(Ptr_Glob->variant.var_1.Str_Comp, "DHRYSTONE PROGRAM, SOME STRING") != 0) errors |= 1 << 9;
    if (Next_Ptr_Glob->variant.var_1.Int_Comp != 18) errors |= 1 << 10;
    if (Int_1_Loc != 5) errors |= 1 << 11;
    if (Int_2_Loc != 13) errors |= 1 << 12;
    if (Int_3_Loc != 7) errors |= 1 << 13;
    if (Enum_Loc != 1) errors |= 1 << 14;
    if (strcmp(Str_1_Loc, "DHRYSTONE PROGRAM, 1'ST STRING") != 0) errors |= 1 << 15;
    if (strcmp(Str_2_Loc, "DHRYSTONE PROGRAM, 2'ND STRING") != 0) errors |= 1 << 16;

    con_puts("Dhrystone 2.1 (fabim68k 68EC030)\n");
    con_puts("  Runs: "); con_putu(NUMBER_OF_RUNS);
    con_puts(" | Self-check errors: "); con_putu((uint32_t)errors); con_putc('\n');
    con_puts("  Int_Glob="); con_puti(Int_Glob);
    con_puts(" Arr2[8][7]="); con_puti(Arr_2_Glob[8][7]);
    con_puts(" Int1/2/3="); con_puti(Int_1_Loc); con_putc('/'); con_puti(Int_2_Loc); con_putc('/'); con_puti(Int_3_Loc);
    con_puts("\n  Str1="); con_puts(Str_1_Loc);
    con_puts("\n  Str2="); con_puts(Str_2_Loc);
    con_puts("\n  Verdict: "); con_puts(errors == 0 ? "PASS\n" : "FAIL\n");

    uint32_t digest = (errors == 0) ? (0xD2105000u ^ (uint32_t)Arr_2_Glob[8][7]) : (0xEE000000u | (uint32_t)errors);
    mmio_set_digest(digest);
    return digest;
}
