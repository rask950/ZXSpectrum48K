`ifndef _PLA

////////////////////////////////////////////////////////////////////////////////
// PLA pattern matches for OPCODE_REG

parameter PLA_PF_EXTD	= 11'b00011101101;			// ED - EXTD Prefix only
parameter PLA_PF_IXIY	= 11'b00011z11101;			// DD - IX/FD - IY Prefix only
parameter PLA_PF_BITS	= 11'b00011001011;			// CB - BITS Prefix (without IX/IY)
parameter PLA_PF_BTXY	= 11'b10011001011;			// CB - BITS Prefix (with IX/IY)

// 8 bit load

parameter PLA_HALT   	= 11'bz0001110110;			// 76 - HALT
parameter PLA_LDR_HXY	= 11'bz0001zzz110;			// 46 - LD r,(HL/IX+n/IY+n)
parameter PLA_LDHXY_R	= 11'bz0001110zzz;			// 70 - LD (HL/IX+n/IY+n),r
parameter PLA_LDR_R  	= 11'bz0001zzzzzz;			// 40 - LD r,r

parameter PLA_LDHXY_N	= 11'bz0000110110;			// 36 - LD (HL/IX+n/IY+n),n
parameter PLA_LDR_N	 	= 11'bz0000zzz110;			// 06 - LD r,n

parameter PLA_LDA_MM 	= 11'bz000011z010;			// 32 - LD A,(nn)/3A - LD (nn),A
parameter PLA_LDA_RR 	= 11'bz00000zz010;			// 02 - LD A,(rr) / 0A - LD (rr),A

parameter PLA_LDARI  	= 11'b0100101z111;			// 57 - LD A,I/5F - LD A,R
parameter PLA_LDRIA  	= 11'b0100100z111;			// 47 - LD I,A/4F - LD R,A

// 16 bit load

parameter PLA_LDRR_NN	= 11'bz0000zz0001;			// 01 - LD rr,nn (BC/DE/HL/SP)
parameter PLA_LDHL_MM	= 11'bz000010z010;			// 22 - LD HL,(nn)/2A - LD (nn),HL
parameter PLA_LDRR_MM	= 11'b01001zzz011;			// 43 - LD (nn),rr/4B - LD rr,(nn)

parameter PLA_LDSP_HL	= 11'bz0011111001;			// F9 - LD SP,HL
parameter PLA_POP	 	= 11'bz0011zz0001;			// C1 - POP  BC/DE/HL/AF
parameter PLA_PUSH 	 	= 11'bz0011zz0101;			// C5 - PUSH BC/DE/HL/AF

// Exchange, block & search

parameter PLA_EXX	 	= 11'bz0011011001;			// D9 - EXX
parameter PLA_EX_AFAF	= 11'bz0000001000;			// 08 - EX AF,AF'
parameter PLA_EX_DEHL	= 11'bz0011101011;			// EB - EX DE,HL
parameter PLA_EX_SPHL	= 11'bz0011100011;			// E3 - EX (SP),HL

parameter PLA_LDDIR	 	= 11'b010101zz000;			// A0 - LDI/LDIR/LDD/LDDR
parameter PLA_CPDIR	 	= 11'b010101zz001;			// A1 - CPI/CPIR/CPD/CPDR

// 8 bit arithmetic

parameter PLA_ARI_HXY	= 11'bz0010zzz110;			// 86 - ADD/ADC/SUB/SBC/AND/XOR/OR/CP a,(HL/IX+n/IY+n)
parameter PLA_ARI_N	 	= 11'bz0011zzz110;			// C6 - ADD/ADC/SUB/SBC/AND/XOR/OR/CP a,n
parameter PLA_ARI_R	 	= 11'bz0010zzzzzz;			// 80 - ADD/ADC/SUB/SBC/AND/XOR/OR/CP a,r

parameter PLA_IDC_HXY	= 11'bz000011010z;			// 34 - INC/35 - DEC (HL/IX+n/IY+n)
parameter PLA_IDC_R	 	= 11'bz0000zzz10z;			// 04 - INC/05 - DEC r

// General purpose

parameter PLA_DI	 	= 11'bz0011110011;			// F3 - DI
parameter PLA_EI	 	= 11'bz0011111011;			// FB - EI

parameter PLA_CCF	 	= 11'bz0000111111;			// 3F - CCF
parameter PLA_SCF	 	= 11'bz0000110111;			// 37 - SCF
parameter PLA_CPL	 	= 11'bz0000101111;			// 2F - CPL
parameter PLA_DAA	 	= 11'bz0000100111;			// 27 - DAA

parameter PLA_IM	 	= 11'b01001zzz110;			// 86 - IM 0 (zzz)
parameter PLA_NEG	 	= 11'b01001zzz100;			// 84 - NEG

// 16 bit arithmetic

parameter PLA_ADHL_RR	= 11'bz0000zz1001;			// 09 - ADD HL,rr
parameter PLA_ASHL_RR	= 11'b01001zzz010;			// 42 - ADC HL,rr/4A - SBC HL,rr
parameter PLA_IDC_RR 	= 11'bz0000zzz011;			// 03 - INC/0B - DEC BC/DE/HL/SP

// Jump

parameter PLA_JP_HXY 	= 11'bz0011101001;			// E9 - JP (HL)
parameter PLA_JP_NN	 	= 11'bz0011000011;			// C3 - JP nn
parameter PLA_JPCC_NN	= 11'bz0011zzz010;			// C2 - JP cc,nn

parameter PLA_DJNZ_N 	= 11'bz0000010000;			// 10 - DJNZ n
parameter PLA_JR_N	 	= 11'bz0000011000;			// 18 - JR n
parameter PLA_JRCC_N 	= 11'bz00001zz000;			// 20 - JR c,n (NZ/Z/NC/C)

// Call/Return

parameter PLA_CALL_NN	= 11'bz0011001101;			// CD - CALL nn
parameter PLA_CLCC_NN	= 11'bz0011zzz100;			// C4 - CALL cc,nn
parameter PLA_RET	 	= 11'bz0011001001;			// C9 - RET
parameter PLA_RET_CC 	= 11'bz0011zzz000;			// C0 - RET cc
parameter PLA_RET_NI 	= 11'b0100100z101;			// 45 - RETN/4D - RETI

parameter PLA_RST_N  	= 11'bz0011zzz111;			// C7 - RST n

// Shift/Rotate

parameter PLA_RRLC_A 	= 11'bz00000zz111;			// 07 - RLCA/RLA/RRCA/RRA

parameter PLA_SHR_HXY	= 11'bz0100zzz110;			// 06 - RLC/RL/RRC/RR/SLA/SRA/SLL/SRL (HL/IX+n/IY+n)
parameter PLA_BIT_HXY	= 11'bz0101zzz110;			// 46 - BIT n,(HL/IX+n/IY+n)
parameter PLA_SET_HXY	= 11'bz0111zzz110;			// 86 - SET n,(HL/IX+n/IY+n)
parameter PLA_RES_HXY	= 11'bz0110zzz110;			// C6 - RES n,(HL/IX+n/IY+n)

parameter PLA_SHR_R	 	= 11'bz0100zzzzzz;			// 00 - RLC/RL/RRC/RR/SLA/SRA/SLL/SRL r
parameter PLA_BIT_R	 	= 11'bz0101zzzzzz;			// 40 - BIT n,r
parameter PLA_SET_R	 	= 11'bz0111zzzzzz;			// 80 - SET n,r
parameter PLA_RES_R	 	= 11'bz0110zzzzzz;			// C0 - RES n,r

parameter PLA_RLRD	 	= 11'b0100110z111;			// 67 - RRD/6F - RLD

// IO

parameter PLA_IO_R_C 	= 11'b01001zzz00z;			// 40 - IN R,(C)/41 - OUT (C),A (B,C,D,E,H,L,A) NOT (HL)
parameter PLA_IO_A_N 	= 11'bz001101z011;			// D3 - OUT (n),A/DB - IN A,(n)
parameter PLA_INIDR	 	= 11'b010101zz010;			// A2 - INI/INIR/IND/INDR
parameter PLA_OUTIDR 	= 11'b010101zz011;			// A3 - OUTI/OTIR/OUTD/OTDR

// Interrupt

parameter PLA_I1_NMI 	= 11'bz111111111z;			// FE - Special cycle for interrupt - EXTD prefix + $FF

parameter PLA_INT_1  	= 11'b011_0000_0000;
parameter PLA_NMI	 	= 11'b011_0000_0001;

`define _PLA
`endif