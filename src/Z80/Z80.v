`timescale 1ns / 1ps

module ZX_Spectrum_Z80 (

	input						CLK,									// CPU master clock
	input						RESET,									// CPU reset signal (active high)

	inout  reg			[ 7: 0]	DATA_BUS,								// Data bus input
	output reg			[15: 0]	ADDRESS_BUS,							// Address bus	

	input  reg					WAIT,									// Wait signal from memory (active low)
	input  reg					INT,									// Interrupt request (active low)
	input  reg					NMI,									// Non-maskable interrupt (active low)
	output reg					M1,										// Machine cycle 1 (active low)
	output reg					MREQ,									// Memory request (active low)
	output reg					IORQ,									// I/O request (active low)
	output reg					RD,										// Read reqeust (active low)
	output reg					WR,										// Write request (active low)
	output reg					RFSH,									// Refresh signal (active low)
	output reg					HALT									// Halt signal (active low)
);

`include "..\\Global.vh"

`include "Z80_FSM.vh"
`include "Z80_REG.vh"
`include "Z80_ALU.vh"
`include "Z80_PLA.vh"
`include "Z80_INC.vh"

	FSM_REG 					FSM_STATE;								// CPU state

	reg	    					FSM_LAST_M;								// Indicates last cycle of instruction

	reg					[ 7: 0]	OPCODE_REG;								// Opcode read from memory

	reg							IX;				 						// Instruction prefixes
	reg							IY;
	reg							BITS;
	reg							EXTD;

	reg					[ 1: 0]	INT_MODE;								// Interrupt mode 0-2
	reg							IFF1;									// Interrupt enabled FF 1
	reg							IFF2;									// and 2
	reg							EXA;									// Selects AF or AF'
	reg							EXX;									// Selects ALT registers

	reg					[ 7: 0]	DATA_OUT;								// Data bus output reg

	REGS						REG;									// General purpose registers (indexed)

	REGISTER					REG_IR;									// Registers that don't require an index
	REGISTER					REG_PC;
	REGISTER					REG_WZ;

	assign DATA_BUS 			= WR ? 8'bz : DATA_OUT;					// Tri-state data bus based on WR (active low)

initial begin

	////////////////////////////////////////////////////////////////////////////
	// CPU Internal status control

	FSM_STATE					= STATE_M1T1H;
	FSM_LAST_M					= FALSE;

	HALT						= INACTIVE;

	INT_MODE					= 0;									// Interrupt mode 0-2

	IFF1						= FALSE;								// Interrupt enabled FF 1
	IFF2						= FALSE;								// and 2
	EXA							= FALSE;								// AF/AF'
	EXX							= FALSE;								// BC,DE,HL/BC',DE',HL'

	////////////////////////////////////////////////////////////////////////////
	// CPU Instruction prefixes

	IX							= FALSE;
	IY							= FALSE;
	BITS						= FALSE;
	EXTD						= FALSE;

	////////////////////////////////////////////////////////////////////////////
	// CPU External control signals

	M1							= INACTIVE;
	WR							= INACTIVE;
	RD							= INACTIVE;
	MREQ						= INACTIVE;
	IORQ						= INACTIVE;
	RFSH						= INACTIVE;

   `REG_PC						= 16'd0;					 			// Start execution here
end

	////////////////////////////////////////////////////////////////////////////
	// CPU Register decoder

	reg					[ 2: 0]	CPU_REG_NUM;							// Register decode bus
	reg					[ 4: 0]	REG8_INDEX;								// Decoded index for 8 bit regs
	reg					[ 3: 0]	REG16_INDEX;							// Decoded index for 16 bit regs

REG_DECODE ZREG(
	.IY(						IY),
	.IX(						IX),
	.EXX(						EXX),
	.EXA(						EXA),
	.REG_NUM(					CPU_REG_NUM),
	.REG8_INDEX(				REG8_INDEX),
	.REG16_INDEX(				REG16_INDEX)
);

	////////////////////////////////////////////////////////////////////////////
	// Arithmetic unit 

	reg					[ 4: 0]	ALU_OPCODE;								// ALU operation code
	reg					[ 7: 0]	ALU_OP1;								// 1st operand
	reg					[ 7: 0]	ALU_OP2;								// 2nd operand
	reg					[ 7: 0]	ALU_INFLAGS;							// Flags in
	reg					[ 7: 0]	ALU_RESULT;								// Result out
	reg					[ 7: 0]	ALU_OUTFLAGS;							// Flags out

Z80_ALU ZALU (
	.OPCODE(					ALU_OPCODE),
	.OP1(						ALU_OP1),
	.OP2(						ALU_OP2),
	.INFLAGS(					ALU_INFLAGS),
	.RESULT(					ALU_RESULT),
	.OUTFLAGS(					ALU_OUTFLAGS)
);

	////////////////////////////////////////////////////////////////////////////
	// Incrementer

	reg 	 			[ 1: 0]	INC_SET;								// Setting INC/DEC and 7/16 bits
	reg							INC_EQ0;								// Input value (ADDRESS_BUS) equals 0
	reg					[15: 0]	INC_OUT;								// Output from incrementer

Z80_INCREMENTER ZINC (
	.INC_SET(					INC_SET),
	.INC_EQ0(					INC_EQ0),
	.INC_IN(					ADDRESS_BUS),
	.INC_OUT(					INC_OUT)
);

	////////////////////////////////////////////////////////////////////////////
	// Condition code 

	reg					[ 2: 0]	CC_INDEX;								// CC index NZ,Z,NC,C,PO,PE,P,M
	reg					[ 7: 0]	CC_INFLAGS;								// Flags in
	wire 	 					CC_RESULT;								// Result out

Z80_CC ZCC (
	.INDEX(						CC_INDEX),
	.INFLAGS(					CC_INFLAGS),
	.RESULT(					CC_RESULT)
);

	////////////////////////////////////////////////////////////////////////////
	// Main CPU processing

always @(posedge CLK) begin												// Sequential logic for main processor operation

	if (RESET) begin

		FSM_STATE				<= STATE_M1T1H;							// Initial state of the FSM
		FSM_LAST_M				<= FALSE;

		INT_MODE				<= 0;									// Interrupt mode 0-2
		IFF1					<= FALSE;								// Interrupt enabled FF 1
		IFF2					<= FALSE;								// and 2
		EXA						<= FALSE;								// AF/AF'
		EXX						<= FALSE;								// BC,DE,HL/BC',DE',HL'

		IX	 					<= FALSE;								// Clear prefixes
		IY						<= FALSE;
		BITS					<= FALSE;
		EXTD					<= FALSE;

		HALT					<= INACTIVE;

	   `REG_PC					<= 0;									// Execution restarts here

    end

	casez(FSM_STATE)													// Beginning of the CPU state machine

	///////////////////////////////////////////////////////////////////////////
	// M1 Machine Cycle 1 - Read opcode and refresh

	STATE_M1T1H: begin										    		// T1 - Prepare to read opcode
		ADDRESS_BUS 			<=`REG_PC;								// PC -> Address bus (and incrementer)
		M1			    		<= ACTIVE;							   	// M1 active
		INC_SET					<= INC_ADD16;							// Set incrementer to add 16 bits
		FSM_STATE.T				<= STATE_T1L;
	end

	STATE_M1T1L: begin													// One half-cycle later ...
	   `REG_PC					<= INC_OUT;								// Update PC
		MREQ					<= ACTIVE;
		RD						<= ACTIVE;								//	MREQ and RD go active
		FSM_STATE.T				<= STATE_T2H;
	end

	STATE_M1T2H: begin											    	// T2 - Process WAIT signal
		FSM_STATE.T				<= STATE_T2L;
	end

	STATE_M1T2L: begin													// Execute T2 again if WAIT is active
		FSM_STATE.T 			<= WAIT ? STATE_T3H	: STATE_T2H;		// If wait is active, redo T2H else continue to T3H
	end

	STATE_M1T3H: begin													// T3 - Prepare to refresh & Instruction decode
        OPCODE_REG				<= DATA_BUS;							// Read opcode from data bus
 		ADDRESS_BUS				<=`REG_IR;								// The OPCODE can be used from the next cycle (T3L) onwards
		M1			 			<= INACTIVE;
		RD			 			<= INACTIVE;
		MREQ					<= INACTIVE;
		RFSH					<= ACTIVE;
		INC_SET					<= INC_ADD7;							// Set incrementer to add 7 bits
		FSM_STATE.T				<= STATE_T3L;
	end

	STATE_M1T3L: begin
		MREQ					<= ACTIVE;								// MREQ active for refresh
	   `REG_IR					<= INC_OUT;								// Update IR reg
		FSM_STATE.T				<= STATE_T4H;
	end

	STATE_M1T4H: begin
		FSM_STATE.T				<= STATE_T4L;
	end

	STATE_M1T4L: begin													// MREQ & RFSH inactive
		RFSH					<= INACTIVE;
		MREQ					<= INACTIVE;
	end																	// Instruction defines next state

	STATE_M1T5H: begin													// T5 - a few instructions need this
		FSM_STATE.T				<= STATE_T5L;
	end

	STATE_M1T6H: begin											  		// T6 - even fewer need this
		FSM_STATE.T				<= STATE_T6L;
	end

	///////////////////////////////////////////////////////////////////////////
	// M1 Pseudo cycle for NMI/INT1/HALT that does NOT pick up a new opcode

	STATE_NIT1H: begin											    	// T1
		ADDRESS_BUS 			<=`REG_PC;								// PC -> Address bus and incrementer (not used)
		M1			    		<= ACTIVE;							    // M1 active
		INC_SET					<= INC_ADD16;							// Set incrementer to add 16 bits
		FSM_STATE.T				<= STATE_T1L;
	end

	STATE_NIT1L: begin											    	// One half-cycle later ...
		MREQ					<= ACTIVE;
		RD						<= ACTIVE;								// MREQ and RD go active
		FSM_STATE.T				<= STATE_T2H;							// PC NOT updated
	end

	STATE_NIT2H: begin										    		// T2 - Process WAIT signal
		FSM_STATE.T				<= STATE_T2L;
	end

	STATE_NIT2L: begin													// Execute T2 again if WAIT is active
		FSM_STATE.T				<= WAIT ? STATE_T3H : STATE_T2H;
	end

	STATE_NIT3H: begin													// T3 - Prepare to refresh  NO INSTRUCTION READ
		ADDRESS_BUS				<=`REG_IR;
		M1			 			<= INACTIVE;
		RD			 			<= INACTIVE;
		MREQ					<= INACTIVE;
		RFSH					<= ACTIVE;
		INC_SET					<= INC_ADD7;							// Set incrementer to add 7 bits
		FSM_STATE				<= STATE_M1T3L;							// Remainder follows the usual M1
	end

	///////////////////////////////////////////////////////////////////////////
	// MR Machine Cycle - Memory Read

	STATE_MRT1H: begin													// T1 - Address bus initialized elsewhere
		FSM_STATE.T				<= STATE_T1L;
	end

	STATE_MRT1L: begin													// MREQ and RD active
		MREQ					<= ACTIVE;
		RD						<= ACTIVE;
		FSM_STATE.T				<= STATE_T2H;
	end

	STATE_MRT2H: begin								 					// T2 - Process WAIT signal
		FSM_STATE.T				<= STATE_T2L;
	end

	STATE_MRT2L: begin													// Execute T2 again if WAIT is active
		FSM_STATE.T				<= WAIT ? STATE_T3H : STATE_T2H;
	end

	STATE_MRT3H: begin													// [Data can be read here]
		FSM_STATE.T				<= STATE_T3L;
	end

	STATE_MRT3L: begin													// RD, MREQ inactive
		RD			 			<= INACTIVE;				 			// Instruction defines next state
		MREQ					<= INACTIVE;
	end

	STATE_MRT4H: begin
		FSM_STATE.T				<= STATE_T4L;
	end

	STATE_MRT5H: begin
		FSM_STATE.T				<= STATE_T5L;
	end

	///////////////////////////////////////////////////////////////////////////
	// MW Machine Cycle - Memory Write

	STATE_MWT1H: begin													// Address bus initialized elsewhere
		FSM_STATE.T				<= STATE_T1L;
	end

	STATE_MWT1L: begin													// MREQ active
		MREQ					<= ACTIVE;								// Data bus initialized elsewhere
		FSM_STATE.T				<= STATE_T2H;
	end

	STATE_MWT2H: begin													// T2 - Process WAIT signal
		FSM_STATE.T				<= STATE_T2L;
	end

	STATE_MWT2L: begin													// Execute T2 again if WAIT is active
		WR						<= ~WAIT;								// WR becomes active when wait becomes inactive
		FSM_STATE.T				<=  WAIT ? STATE_T3H : STATE_T2H;
	end

	STATE_MWT3H: begin
		FSM_STATE.T				<= STATE_T3L;
	end

	STATE_MWT3L: begin													// WR, MREQ inactive
		WR						<= INACTIVE;							// Instruction defines next state
		MREQ					<= INACTIVE;
	end

	STATE_MWT4H: begin
		FSM_STATE.T				<= STATE_T4L;
	end

	STATE_MWT5H: begin
		FSM_STATE.T				<= STATE_T5L;
	end

	///////////////////////////////////////////////////////////////////////////
	// IR Machine Cycle - IO Read

	STATE_IRT1H: begin													// IO port address initialized elsewhere
		FSM_STATE.T				<= STATE_T1L;
	end

	STATE_IRT1L: begin
		FSM_STATE.T				<= STATE_T2H;
	end

	STATE_IRT2H: begin													// IORQ and RD active
		RD						<= ACTIVE;
		IORQ					<= ACTIVE;
		FSM_STATE.T				<= STATE_T2L;
	end

	STATE_IRT2L: begin													// A wait cycle is inserted here
		FSM_STATE.T				<= STATE_T3H;
	end

	STATE_IRT3H: begin													// T3 - Extra WAIT cycle
		FSM_STATE.T				<= STATE_T3L;
	end

	STATE_IRT3L: begin													// Execute T3 again if WAIT is active
		FSM_STATE.T				<= WAIT ? STATE_T4H : STATE_T3H;
	end

	STATE_IRT4H: begin
		FSM_STATE.T				<= STATE_T4L;
	end

	STATE_IRT4L: begin													// IORQ and RD inactive
		IORQ					<= INACTIVE;							// Instruction defines next state
		RD						<= INACTIVE;
	end

	////////////////////////////////////////////////////////////////////////
	// IW Machine Cycle - IO Write

	STATE_IWT1H: begin													// IO port address initialized elsewhere
		FSM_STATE.T				<= STATE_T1L;
	end

	STATE_IWT1L: begin													// Insert wait state extra
		FSM_STATE.T				<= STATE_T2H;							// Data bus initialized elsewhere
	end

	STATE_IWT2H: begin													// IORQ and WR active
		WR						<= ACTIVE;
		IORQ					<= ACTIVE;
		FSM_STATE.T				<= STATE_T2L;
	end

	STATE_IWT2L: begin													// Insert extra wait here
		FSM_STATE.T				<= STATE_T3H;
	end

	STATE_IWT3H: begin													// TW - Extra WAIT signal
		FSM_STATE.T				<= STATE_T3L;
	end

	STATE_IWT3L: begin													// Execute TW again if WAIT is active
		FSM_STATE.T				<= WAIT ? STATE_T4H : STATE_T3H;
	end

	STATE_IWT4H: begin
		FSM_STATE.T				<= STATE_T4L;
	end

	STATE_IWT4L: begin													// IORQ and WR inactive
		IORQ					<= INACTIVE;							// Instruction defines MIWT3L
		WR						<= INACTIVE;
	end

	////////////////////////////////////////////////////////////////////////
	// General Machine Cycle - misc operations
	
	STATE_GNT1H:														// For each general H, move on to L
		FSM_STATE.T				<= STATE_T1L;

	STATE_GNT2H:
		FSM_STATE.T				<= STATE_T2L;

	STATE_GNT3H:
		FSM_STATE.T				<= STATE_T3L;

	STATE_GNT4H:
		FSM_STATE.T				<= STATE_T4L;

	STATE_GNT5H:
		FSM_STATE.T				<= STATE_T5L;

	endcase

	////////////////////////////////////////////////////////////////////////////
	// First check for last M cycle and process NMI/INT requests
	
	if (FSM_LAST_M) begin												// Current instrution complete

		IX						<= FALSE;								// Clear prefixes
		IY			 			<= FALSE;
		BITS					<= FALSE;

		FSM_LAST_M				<= FALSE;

		if (~NMI) begin

            EXTD           		<= TRUE;								// STATE for interrupt cycle
			OPCODE_REG 			<= 8'hFF;
		   `REG_WZ				<= 16'h0066;							// NMI handler address
			FSM_STATE			<= STATE_NIT1H;							// NMI ack cycle
			HALT				<= INACTIVE;

		end else if (~INT & IFF1) begin

            EXTD           		<= TRUE;								// STATE for interrupt cycle
			OPCODE_REG			<= 8'hFE;
		   `REG_WZ				<= 16'h0038;							// INT 1 handler address
			FSM_STATE			<= STATE_NIT1H;							// INT 1 ack cycle
			HALT				<= INACTIVE;
            IFF1           		<= FALSE;

		end else begin

            EXTD				<= FALSE;								// Clear the EXTD flag for next instruction
			FSM_STATE			<= HALT	? STATE_M1T1H : STATE_NIT1H;							// Continue M1 cycle

		end

	end

	////////////////////////////////////////////////////////////////////////////
	// Main instruction decode and execution
	
	casez({ IY|IX, EXTD, BITS, OPCODE_REG })

	////////////////////////////////////////////////////////////////////////////
	// Instruction prefixes

	PLA_PF_IXIY: begin													// M1(4) 				IX Prefix				000_1101_1101
		if (FSM_STATE == STATE_M1T4L) begin								//		 				IY Prefix				000_1111_1101
		  { IX, IY }			<= { ~OPCODE_REG[5], OPCODE_REG[5] };	// Set either IX or IY but not both
			FSM_STATE.T 		<= STATE_T1H;							// Move next to M1 WITHOUT checking for interrupts
		end
	end

	PLA_PF_EXTD: begin													// M1(4)				EXTD					000_1110_1101
		if (FSM_STATE == STATE_M1T4L) begin
			EXTD				<= TRUE;								// Set the flag and get next opcode
			FSM_STATE.T			<= STATE_T1H;							// Move next to M1 WITHOUT checking for interrupts
		end
	end

	PLA_PF_BITS: begin													// M1(4)				BITS only				000_1100_1011
		if (FSM_STATE == STATE_M1T4L) begin
			BITS				<= TRUE;								// Set the flag and get next opcode
			FSM_STATE.T			<= STATE_T1H;							// Move next to M1 WITHOUT checking for interrupts
		end
	end

	PLA_PF_BTXY: begin													// M1(4,3)				BITS IX/IY				100_1100_1011
		
		casez(FSM_STATE)

		STATE_M1T4L: begin												// M1 that read the CB prefix
			FSM_STATE			<= STATE_MR1T1H;
		end



		STATE_MR1T1H: begin												// MR(3) Prepare to read displacement
			ADDRESS_BUS			<=`REG_PC;
		  	INC_SET				<= INC_ADD16;							// Set incrementer to add 16 bits
		end

		STATE_MR1T3L: begin
		   `REG_PC				<= INC_OUT;								// PC + 1
			ALU_OP2				<= DATA_BUS;							// Pick up the displacement into ALU
			BITS				<= TRUE;								// Set the BITS flag
			FSM_STATE			<= STATE_M1T1H;							// Go directly to another M1 for opcode
		end

		endcase

	end

	////////////////////////////////////////////////////////////////////////////
	// Special case HALT - MUST go BEFORE LD r,(HL)/LD (HL),r

	PLA_HALT: begin														// M1(4)				HALT					z00_0111_0110

		casez(FSM_STATE)

		STATE_M1T3L: begin
			HALT				<= ACTIVE;								// HALT signal active
		end

		STATE_M1T4H: begin
			FSM_LAST_M			<= TRUE;								// Indicate HALT instruction complete
		end

		endcase

	end

	////////////////////////////////////////////////////////////////////////////
	// 8-Bit load group
	
	PLA_LDR_HXY: begin													// M1([4],4,3,[5,3])	LD r,(HL/IX+n/IY+n)		z00_01xx_x110

		casez(FSM_STATE)

		STATE_M1T4L: begin
		   `REG_WZ				<= `CUR_HL;								// M1(4) Base address to WZ
			FSM_STATE			<= (IX|IY)  ? STATE_MR1T1H : STATE_MR2T1H;
		end



		STATE_MR1T1H: begin												// MR(3) Read displacement
			ADDRESS_BUS			<=`REG_PC;
			INC_SET				<= INC_ADD16;							// Set incrementer to add 16 bits
		end

		STATE_MR1T3L: begin
		   `REG_PC				<= INC_OUT;
			ALU_OP2				<= DATA_BUS;							// Pick up displacement byte
			FSM_STATE			<= STATE_GN1T1H;						// Now start a new cycle for calculation
		end



		STATE_GN1T1H: begin												// MG(5) For displacement and timing purposes
			ALU_OPCODE			<= ALU_ADC;								// Prepare to add displacement
			ALU_OP1				<=`REG_Z;								// To temp reg
			ALU_INFLAGS			<= 8'd0;								// Clear carry
		end

		STATE_GN1T1L: begin
		   `REG_Z				<= ALU_RESULT;							// Low byte result to Z
			FSM_STATE.T			<= STATE_T2H;
		end

		STATE_GN1T2H: begin
			ALU_OP1				<=`REG_W;
			ALU_OP2				<= { 8{ ALU_OP2[7] }};					// This is 255 or 0 depending on the sign of OP2
			ALU_INFLAGS			<= ALU_OUTFLAGS;						// Also need the flags for any carry
		end

		STATE_GN1T2L: begin
		   `REG_W				<= ALU_RESULT;							// High byte result to W - Ignore flags
		  { IX, IY }			<= { FALSE, FALSE };					// Cancel IX and IY prefix so H and L are correct
			FSM_STATE.T			<= STATE_T3H;
		end

		STATE_GN1T3L:
			FSM_STATE.T			<= STATE_T4H;							// Timing

		STATE_GN1T4L:
			FSM_STATE.T			<= STATE_T5H;

		STATE_GN1T5L:
			FSM_STATE			<= STATE_MR2T1H;						// Move on to memory read



		STATE_MR2T1H: begin												// MR(3) Read byte
			ADDRESS_BUS			<=`REG_WZ;								// Read address to bus
			CPU_REG_NUM			<= OPCODE_REG[5:3];						// Decode the destination reg
		end

		STATE_MR2T3H: begin
			FSM_LAST_M			<= TRUE;
		end

		STATE_MR2T3L: begin
			REG.R8[REG8_INDEX]	<= DATA_BUS;							// The actual date read and load
		end

		endcase
	end

	PLA_LDHXY_R: begin													// M1([4],4,3,[5,3])	LD (HL/IX+n/IY+n),r		z00_0111_0xxx

		casez(FSM_STATE)

		STATE_M1T4L: begin
		   `REG_WZ 				<= `CUR_HL;								// Base address to WZ
			FSM_STATE			<= (IX|IY)	? STATE_MR1T1H : STATE_MW1T1H;
		end



		STATE_MR1T1H: begin												// MR(3)
			ADDRESS_BUS			<=`REG_PC;			 					// Read displacement
			INC_SET				<= INC_ADD16;							// Set incrementer to add 16 bits
		end

		STATE_MR1T3L: begin												// Add displacement
		   `REG_PC				<= INC_OUT;
			ALU_OP2				<= DATA_BUS;
			FSM_STATE			<= STATE_GN1T1H;						// Now start a new cycle for calculation
		end



		STATE_GN1T1H: begin												// MG(5) For displacement and timing purposes
			ALU_OPCODE			<= ALU_ADC;								// Prepare to add displacement
			ALU_OP1				<=`REG_Z;								// To temp reg
			ALU_INFLAGS			<= 8'd0;								// Clear carry
		end

		STATE_GN1T1L: begin
		   `REG_Z				<= ALU_RESULT;							// Low byte result to Z
			FSM_STATE.T			<= STATE_T2H;
		end

		STATE_GN1T2H: begin
			ALU_OP1				<=`REG_W;
			ALU_OP2				<= { 8{ ALU_OP2[7] }};					// This is 255 or 0 depending on the sign of OP2
			ALU_INFLAGS			<= ALU_OUTFLAGS;						// Also need the flags for any carry
		end

		STATE_GN1T2L: begin
		   `REG_W				<= ALU_RESULT;							// High byte result to W - Ignore flags
		  { IX, IY }			<= { FALSE, FALSE };					// Cancel IX and IY prefix so H and L are correct
			FSM_STATE.T			<= STATE_T3H;
		end

		STATE_GN1T3L:
			FSM_STATE.T			<= STATE_T4H;							// Timing

		STATE_GN1T4L:
			FSM_STATE.T			<= STATE_T5H;

		STATE_GN1T5L:
			FSM_STATE			<= STATE_MW1T1H;



		STATE_MW1T1H: begin												// MW(3) Write byte
			ADDRESS_BUS			<=`REG_WZ;								// Address to bus
			CPU_REG_NUM			<= OPCODE_REG[2:0];						// Decode the source reg
		end

		STATE_MW1T1L: begin												// Value to data bus
			DATA_OUT			<= REG.R8[REG8_INDEX];
		end

		STATE_MW1T3H: begin
			FSM_LAST_M			<= TRUE;
		end

		endcase
	end

	PLA_LDR_R: begin													// M1(4) 				LD r,r					z00_01xx_xyyy

		casez(FSM_STATE)

		STATE_M1T3L: begin												// Decode source register
			CPU_REG_NUM			<= OPCODE_REG[2:0];
		end

		STATE_M1T4H: begin												// Read source register to data bus
		   `REG_Z				<= REG.R8[REG8_INDEX];					// Temp save source value
			CPU_REG_NUM			<= OPCODE_REG[5:3];						// Decode destination register
			FSM_LAST_M			<= TRUE;								// Complete
		end

		STATE_M1T4L: begin
			REG.R8[REG8_INDEX]	<=`REG_Z;								// Set value of destination register
		end

		endcase
	end

	PLA_LDHXY_N: begin													// M1([4],4,3,[5],3)	LD (HL/IX+n/IY+n),n		z00_0011_0110

		casez(FSM_STATE)

		STATE_M1T4L: begin												// M1(4)
		   `REG_WZ				<= `CUR_HL;								// Base address to WZ
			FSM_STATE			<= (IX|IY)	? STATE_MR1T1H : STATE_MR2T1H;
		end



		STATE_MR1T1H: begin												// MR(5) - Should be next M cycle but isn't
			ADDRESS_BUS			<=`REG_PC;								// Read displacement
			INC_SET				<= INC_ADD16;							// Set incrementer to add 16 bits
		end

		STATE_MR1T3L: begin												// Add displacement
		   `REG_PC				<= INC_OUT;
			ALU_OP2				<= DATA_BUS;							// Displacement to ALU
			FSM_STATE.T			<= STATE_T4H;							// Now add 2 extra cycles T4 and T5
		end

		STATE_MR1T4H: begin
			ALU_OPCODE			<= ALU_ADC;								// Prepare to add displacement
			ALU_OP1				<=`REG_Z;								// To temp reg
			ALU_INFLAGS			<= 8'd0;								// Clear carry
		end

		STATE_MR1T4L: begin
		   `REG_Z				<= ALU_RESULT;							// Low byte result to Z
			FSM_STATE.T			<= STATE_T5H;
		end

		STATE_MR1T5H: begin
			ALU_OP1				<=`REG_W;
			ALU_OP2				<= {8{ ALU_OP2[7] }};					// This is 255 or 0 depending on the sign of OP2
			ALU_INFLAGS			<= ALU_OUTFLAGS;						// Also need the flags for any carry
		end

		STATE_MR1T5L: begin
		   `REG_W				<= ALU_RESULT;							// High byte result to W - Ignore flags
			FSM_STATE			<= STATE_MR2T1H;
		end



		STATE_MR2T1H: begin												// MR(3) - Read immediate value n
			ADDRESS_BUS			<=`REG_PC;								// Read address to bus
			INC_SET				<= INC_ADD16;							// Set incrementer to add 16 bits
		end

		STATE_MR2T3L: begin												// Data read, proceed to write
		   `REG_PC				<= INC_OUT;
			DATA_OUT			<= DATA_BUS;							// Data IN goes to OUT
			FSM_STATE			<= STATE_MW1T1H;						// Proceed to write value
		end



		STATE_MW1T1H: begin												// MW(3)
			ADDRESS_BUS			<=`REG_WZ;								// Address to bus
		end

		STATE_MW1T3H: begin												// Instruction complete
			FSM_LAST_M			<= TRUE;
		end

		endcase
	end

	PLA_LDR_N: begin													// M1(4,3) 				LD r,n					z00_00xx_x110

		casez(FSM_STATE)

		STATE_M1T4L: begin								 				// Begin read cycle for immediate value
			FSM_STATE			<= STATE_MR1T1H;
		end


		STATE_MR1T1H: begin												// MR(3)
			ADDRESS_BUS			<=`REG_PC;								// PC to address bus
			INC_SET				<= INC_ADD16;							// Set incrementer to add 16 bits
			CPU_REG_NUM			<= OPCODE_REG[5:3];						// Decode destination register
		end

		STATE_MR1T3H: begin
		   `REG_PC				<= INC_OUT;								// Move past immediate byte
			FSM_LAST_M			<= TRUE;								// Instruction complete
		end

		STATE_MR1T3L: begin
			REG.R8[REG8_INDEX]	<= DATA_BUS;							// Make the assignment
		end

		endcase
	end

	PLA_LDA_MM: begin													// M1(4,3,3,3)			LD A,(nn)/LD (nn),A		z00_0011_x010

		casez(FSM_STATE)

		STATE_M1T4L: begin							 					// M1(4) Begin read cycle for immediate low byte
			FSM_STATE			<= STATE_MR1T1H;
		end



		STATE_MR1T1H: begin												// MR(3) Read immediate low
			ADDRESS_BUS			<=`REG_PC;								// PC to address bus
			INC_SET				<= INC_ADD16;							// Set incrementer to add 16 bits
		end	

		STATE_MR1T3L: begin												// Prepare to read high byte
		   `REG_Z				<= DATA_BUS;
			FSM_STATE			<= STATE_MR2T1H;
		end



		STATE_MR2T1H:begin												// MR(3) Read immediate high byte
			ADDRESS_BUS			<= INC_OUT;								// PC + 1
		end
		
		STATE_MR2T3L: begin												// Now read/write depending on opcode
		   `REG_PC				<= INC_OUT;								// PC + 2
		   `REG_W				<= DATA_BUS;
			FSM_STATE			<= OPCODE_REG[3] ? STATE_MR3T1H			// Read from memory or
												 : STATE_MW1T1H;		// Write to memory
		end



		STATE_MR3T1H: begin												// MR(3) Read from memory
			ADDRESS_BUS			<=`REG_WZ;								// Address to bus
		end

		STATE_MR3T3H: begin												// Next cycle is last
			FSM_LAST_M			<= TRUE;
		end

		STATE_MR3T3L: begin												// Read data and load into A
		   `CUR_A				<= DATA_BUS;
		end



		STATE_MW1T1H: begin												// MW(3) Write to memory
			ADDRESS_BUS			<=`REG_WZ;								// Address to bus
		end

		STATE_MW1T1L: begin												// MW(3) Write byte in A
		   DATA_OUT				<=`CUR_A;
		end

		STATE_MW1T3H: begin												// Instruction complete
			FSM_LAST_M			<= TRUE;
		end

		endcase
	end

	PLA_LDA_RR: begin													// M1(4,3) 				LD A,(BC/DE)			z00_000x_1010
																		//						LD (BC/DE),A			z00_000x_0010
		casez(FSM_STATE)

		STATE_M1T4H: begin
			CPU_REG_NUM			<= { 2'b0, OPCODE_REG[4] };				// Select BC or DE
		end

		STATE_M1T4L: begin
			FSM_STATE			<= OPCODE_REG[3] ? STATE_MR1T1H 		// Read from memory or
												 : STATE_MW1T1H;		// Write to memory
		end



		STATE_MR1T1H: begin												// MR(3) Read from memory
			ADDRESS_BUS			<= REG.R16[REG16_INDEX];				// BC/DE to address bus
		end	

		STATE_MR1T3H: begin												// Next cycle is last
			FSM_LAST_M			<= TRUE;
		end

		STATE_MR1T3L: begin												// Read data and load into A
			`CUR_A				<= DATA_BUS;
		end



		STATE_MW1T1H: begin												// MW(3) Write byte in A
			ADDRESS_BUS			<= REG.R16[REG16_INDEX];				// BC/DE to address bus
		end

		STATE_MW1T1L: begin
		   DATA_OUT				<=`CUR_A;
		end

		STATE_MW1T3H: begin												// Next cycle is last
			FSM_LAST_M			<= TRUE;
		end

		endcase
	end

	PLA_LDRIA: begin													// M1([4],5)			LD I/R,A				010_0100_x111

		casez(FSM_STATE)

		STATE_M1T4H: begin

			if (OPCODE_REG[3]) begin
				 `REG_R			<= `CUR_A;
			end else begin
				 `REG_I			<= `CUR_A;
			end

        end

        STATE_M1T4L: begin												// Timing
            FSM_STATE.T			<= STATE_T5H;
        end

        STATE_M1T5H: begin
            FSM_LAST_M			<= TRUE;
        end

		endcase
	end

	PLA_LDARI: begin													// M1([4],5) 			LD A,I/R				010_0101_x111

		casez(FSM_STATE)

		STATE_M1T4H: begin
			`CUR_A				<= OPCODE_REG[3] ? `REG_R : `REG_I;		// Set A from I/R regs
		end

		STATE_M1T4L: begin												// Extra cycle to set P
			ALU_OPCODE			<= ALU_FLG;                             // Use ALU to set flags
			ALU_OP1				<=`CUR_A;
			ALU_INFLAGS			<=`CUR_F;
			FSM_STATE.T			<= STATE_T5H;
		end

		STATE_M1T5H: begin
		   `CUR_F		 		<= { `CUR_F[7:6], 3'b0, IFF2, 1'b0, `CUR_F[FLAG_C] };
			FSM_LAST_M			<= TRUE;								//	Complete
		end

		endcase
	end

		////////////////////////////////////////////////////////////////////////////
		// 16-Bit load group

	PLA_LDRR_NN: begin													// M1([4],4,3,3)		LD BC/DE/XY/HL/SP,nn	z00_00xx_0001

		casez(FSM_STATE)

		STATE_M1T4L: begin							 					// Begin read cycle for immediate low byte
			FSM_STATE			<= STATE_MR1T1H;
		end



		STATE_MR1T1H: begin												// MR(3)
			ADDRESS_BUS			<=`REG_PC;								// PC to address bus
			INC_SET				<= INC_ADD16;							// Set incrementer to add 16 bits
		end

		STATE_MR1T3L: begin
		   `REG_Z				<= DATA_BUS;							// Low byte stored in temp register
			FSM_STATE			<= STATE_MR2T1H;						// Prepare to read high byte
		end



		STATE_MR2T1H: begin												// MR(3) Read high byte
			ADDRESS_BUS			<= INC_OUT;								// PC + 1
			CPU_REG_NUM			<= OPCODE_REG[6:4];						// 16 bit reg set 0 - BC-SP (NB bit 6 always 0)
		end

		STATE_MR2T3H: begin												// Update PC and write to reg
		   `REG_PC				<= INC_OUT;								// PC + 2
			FSM_LAST_M			<= TRUE;								// Next cycle is last
		end

		STATE_MR2T3L: begin	
		   	REG.R16[REG16_INDEX] <= { DATA_BUS, `REG_Z };				// Byte read is high, temp is low
		end

		endcase
	end

	PLA_LDHL_MM,														// M1(	  4,3,3)		LD HL,(nn)				0010_y010
	PLA_LDRR_MM: begin													// M1([4],4,3,3)		LD (nn),rr/rr,(nn)		00xx_y011

		casez(FSM_STATE)

		STATE_M1T4L: begin							 					// Begin read cycle for immediate low byte
			FSM_STATE			<= STATE_MR1T1H;
		end



		STATE_MR1T1H: begin												// MR(3) Read immediate low byte
			ADDRESS_BUS			<=`REG_PC;								// PC to address bus
			INC_SET				<= INC_ADD16;							// Set incrementer to add 16 bits
		end

		STATE_MR1T3L: begin												// Prepare to read high byte
		   `REG_Z				<= DATA_BUS;							// Read low byte to temp register
			FSM_STATE			<= STATE_MR2T1H;
		end



		STATE_MR2T1H: begin												// MR(3) Read high byte to temp reg
			ADDRESS_BUS			<= INC_OUT;								// PC + 1
		end

		STATE_MR2T3L: begin												// MR(3) Read high byte to temp reg
		   `REG_PC				<= INC_OUT;								// PC + 2
		   `REG_W				<= DATA_BUS;
			CPU_REG_NUM			<= OPCODE_REG[6:4];						// Start decode - 16 bit reg set 0 (BC/DE/XY/HL/SP)
			FSM_STATE			<= OPCODE_REG[3] ? STATE_MR3T1H			// LD rr,(nn) - Read
											 	 : STATE_MW1T1H;		// LD (nn),rr - Write
		end



		STATE_MR3T1H: begin												// MR(3) Read low byte to temp reg
			ADDRESS_BUS			<=`REG_WZ;								// Address to address bus
		end

		STATE_MR3T3L: begin
		   `REG_Z				<= DATA_BUS;							// Store in temp reg
			FSM_STATE			<= STATE_MR4T1H;
		end



		STATE_MR4T1H: begin												// MR(3) Read high byte and set R16 value
			ADDRESS_BUS			<= INC_OUT;								// Address + 1 to address bus
		end

		STATE_MR4T3H: begin		
			FSM_LAST_M			<= TRUE;								// Next cycle is last
		end

		STATE_MR4T3L: begin
		   	REG.R16[REG16_INDEX] <= { DATA_BUS, `REG_Z };				// Read high byte and set value of register
		end



		STATE_MW1T1H: begin												// MW(3) Write low byte
			ADDRESS_BUS			<=`REG_WZ;								// Address to address bus
		   `REG_WZ				<= REG.R16[REG16_INDEX];				// Temp reg holds the value to write
		end

		STATE_MW1T1L: begin
		   DATA_OUT				<=`REG_Z;								// Write low byte
		end

		STATE_MW1T3L: begin												// Prepare to write high byte
			FSM_STATE			<= STATE_MW2T1H;
		end



		STATE_MW2T1H: begin												// MW(3) Write high byte
			ADDRESS_BUS			<= INC_OUT;								// Address + 1 to address bus
		end

		STATE_MW2T1L: begin
			DATA_OUT			<=`REG_W;								// Write high byte
		end

		STATE_MW2T3H: begin
			FSM_LAST_M			<= TRUE;								// Next cycle is last
		end

		endcase
	end

	PLA_LDSP_HL: begin													// M1(6) 				LD SP,HL				z00_1111_1001

		casez(FSM_STATE)

		STATE_M1T4L:
			FSM_STATE.T			<= STATE_T5H;							// Insert 2 extra cycles

		STATE_M1T5L:
			FSM_STATE.T			<= STATE_T6H;

		STATE_M1T6H: begin
		   `REG_SP				<= `CUR_HL;
			FSM_LAST_M			<= TRUE;
		end

		endcase

	end
	
	PLA_POP: begin														// M1([4],4,3,3)		POP BC/DE/HL/IX/IY/AF	z00_11xx_0001

		casez(FSM_STATE)

			STATE_M1T4L: begin
				CPU_REG_NUM		<= OPCODE_REG[6:4];						// Reg 16 bit set 1 (BC/DE/HL/IX/IY/AF)
				FSM_STATE		<= STATE_MR1T1H;
			end



			STATE_MR1T1H: begin											// MR(3) This is the POP cycle - read low byte from stack
				ADDRESS_BUS		<=`REG_SP;								// Stack pointer to address bus
				INC_SET			<= INC_ADD16;							// Set incrementer to add
			end

			STATE_MR1T3L: begin
			   `REG_Z			<= DATA_BUS;							// Read low byte to temp reg
				FSM_STATE		<= STATE_MR2T1H;						// Move to read high byte from stack
			end



			STATE_MR2T1H: begin											// MR(3) Read high byte
				ADDRESS_BUS		<= INC_OUT;								// SP + 1
			end

			STATE_MR2T3H: begin
			   `REG_SP			<= INC_OUT;								// SP + 2
				FSM_LAST_M		<= TRUE;								// Next cycle is last
			end

			STATE_MR2T3L: begin
				REG.R16[REG16_INDEX] <= { DATA_BUS, `REG_Z };			// Read high byte and set R16 value
			end

		endcase

	end

	PLA_PUSH: begin														// M1([4],5,3,3)		PUSH BC/DE/HL/IX/IY/AF	z00_11xx_0101

		casez(FSM_STATE)

			STATE_M1T4L: begin
				CPU_REG_NUM		<= OPCODE_REG[6:4];						// Reg 16 bit set 1 (BC/DE/HL/IX/IY/AF)
				FSM_STATE		<= STATE_M1T5H;							// PUSH needs an extra cycle
			end

			STATE_M1T5L: begin
			   `REG_WZ			<= REG.R16[REG16_INDEX];				// Value to write to temp reg
				ADDRESS_BUS		<=`REG_SP;								// Stack pointer to address bus & incrementer
				INC_SET			<= INC_SUB16;							// Set incrementer to sub as first byte written to SP - 1
				FSM_STATE		<= STATE_MW1T1H;						// PUSH Takes an extra cycle for some reason
			end



			STATE_MW1T1H: begin											// MW(3) This is PUSH - write high byte
			   ADDRESS_BUS		<= INC_OUT;								// SP - 1 NB BEFORE Write
			end

			STATE_MW1T1L: begin
			   DATA_OUT			<=`REG_W;								// Write high byte
			end

			STATE_MW1T3L: begin
				FSM_STATE		<= STATE_MW2T1H;
			end



			STATE_MW2T1H: begin											// MW(3) Write low byte
				ADDRESS_BUS		<= INC_OUT;								// SP - 2
			end

			STATE_MW2T1L: begin											// MW(3) Write low byte
				DATA_OUT		<=`REG_Z;
			   `REG_SP			<= ADDRESS_BUS;							// Set stack pointer
			end

			STATE_MW2T3H: begin
				FSM_LAST_M		<= TRUE;								// Next cycle is last
			end

		endcase

	end

	////////////////////////////////////////////////////////////////////////////
	// Exchange, block transfer and search group

	PLA_EXX: begin														// M1(4)				EXX						z00_1101_1001
		if (FSM_STATE == STATE_M1T4H) begin								// Invert EXX
			EXX					<= ~EXX;
			FSM_LAST_M			<= TRUE;
		end
	end

	PLA_EX_AFAF: begin													// M1(4)				EX AF,AF'				z00_0000_1000
		if (FSM_STATE == STATE_M1T4H) begin								// Invert EXA
			EXA					<= ~EXA;
			FSM_LAST_M			<= TRUE;
		end
	end

	PLA_EX_DEHL: begin													// M1(4)				EX DE,HL				z00_1110_1011
		if (FSM_STATE == STATE_M1T4H) begin
		   `CUR_HL				<=`CUR_DE;								// This one swaps the actual values
		   `CUR_DE				<=`CUR_HL;
			FSM_LAST_M			<= TRUE;
		end
	end

	PLA_EX_SPHL: begin													// M1([4],4,3,4,3,5)	EX (SP),HL/IX/IY		z00_1110_0011

		casez(FSM_STATE)
		
		STATE_M1T4L: begin												// Begin read low byte
			FSM_STATE			<= STATE_MR1T1H;
		end



		STATE_MR1T1H: begin												// MR(3) - Read low byte to temp reg
			ADDRESS_BUS			<=`REG_SP;								// SP to address bus NB value of SP doesn't change
			INC_SET				<= INC_ADD16;							// Set incrementer to add 16 bits
		end

		STATE_MR1T3L: begin												// Prepare to read high byte
		   `REG_Z				<= DATA_BUS;
			FSM_STATE			<= STATE_MR2T1H;
		end



		STATE_MR2T1H: begin												// MR(4) - Read high byte to temp reg
			ADDRESS_BUS			<= INC_OUT;								// SP + 1 to address bus
		end

		STATE_MR2T3L: begin
		   `REG_W				<= DATA_BUS;
			FSM_STATE.T			<= STATE_T4H;							// Extra cycle to do the exchange
		end

		STATE_MR2T4L: begin
		   `CUR_HL				<=`REG_WZ;								// The actual swap
		   `REG_WZ				<=`CUR_HL;
			FSM_STATE			<= STATE_MW1T1H;					
		end



		STATE_MW1T1L: begin												// MW(3) Write back value
			DATA_OUT			<=`REG_W;								// High byte first ADDRESS_BUS still at SP + 1
			INC_SET				<= INC_SUB16;							// Set incrementer to sub 16 bits
		end

		STATE_MW1T3L: begin	
			FSM_STATE			<= STATE_MW2T1H;
		end



		STATE_MW2T1H: begin												// MW(5) ?
			ADDRESS_BUS			<= INC_OUT;								// This is now the original value of SP
		end

		STATE_MW2T1L: begin
			DATA_OUT			<=`REG_Z;								// Write the low byte
		end

		STATE_MW2T3L:
			FSM_STATE.T			<= STATE_T4H;							// 2 extra cycles - timing

		STATE_MW2T4L: 
			FSM_STATE.T			<= STATE_T5H;

		STATE_MW2T5H: begin												// Instruction complete
			FSM_LAST_M			<= TRUE;
		end

		endcase
	end

	PLA_LDDIR:begin														// M1([4],4,3,5,[5])	LDI/LDIR/LDD/LDDR		z00_101x_y000

		casez(FSM_STATE)

			STATE_M1T4L: begin											// Begin a read cycle for (HL)
				INC_SET			<= { TRUE, OPCODE_REG[3] };				// Set incrementer to add/sub 16 for LDI/LDD
				FSM_STATE		<= STATE_MR1T1H;
			end



			STATE_MR1T1H: begin											// MR(3)
				ADDRESS_BUS		<=`CUR_HL;								// HL to address bus
			end

			STATE_MR1T3L: begin
			   `CUR_HL			<= INC_OUT;								// HL +/- 1
				FSM_STATE		<= STATE_MW1T1H;						// Now begin the write cycle for (DE)
			end



			STATE_MW1T1H: begin											// MW(5)
				ADDRESS_BUS		<= `CUR_DE;								// DE to address bus
			end

			STATE_MW1T1L: begin
				DATA_OUT		<= DATA_BUS;							// Data read is now written
			end

			STATE_MW1T3L:begin
			   `CUR_DE			<= INC_OUT;								// DE +/- 1
				FSM_STATE.T		<= STATE_T4H;							// Use a couple of extra cycles
			end

			STATE_MW1T4L:begin
			   	ADDRESS_BUS		<= `CUR_BC;								// Update BC
				INC_SET[0]		<= TRUE;								// Set incrementer to sub for BC count
				FSM_STATE.T		<= STATE_T5H;	
			end

			STATE_MW1T5H: begin
			   `CUR_F[FLAG_P]	<= INC_EQ0;								// Set parity/overflow if BC is 0
			   `CUR_BC			<= INC_OUT;								// Update BC - 1 count

				FSM_LAST_M		<= ~OPCODE_REG[4] | INC_EQ0;			// Last cycle if LDD/LDI or BC has reached 0
			end

			STATE_MW1T5L: begin
				if (!FSM_LAST_M)	FSM_STATE <= STATE_GN1T1H;			// If instruction is not complete, repeat the instruction
			end



			STATE_GN1T1H: begin
				ADDRESS_BUS		<= `REG_PC;								// Step back and do the instruction again
			end

			STATE_GN1T1L: begin
				ADDRESS_BUS		<= INC_OUT;								// PC - 1
				FSM_STATE.T		<= STATE_T2H;
			end

			STATE_GN1T2L: begin
			   `REG_PC			<= INC_OUT;								// PC - 2
				FSM_STATE.T		<= STATE_T3H;
			end

			STATE_GN1T3L: begin
				FSM_STATE.T		<= STATE_T4H;
			end 

			STATE_GN1T4L:
				FSM_STATE.T		<= STATE_T5H;

			STATE_GN1T5H:
				FSM_LAST_M		<= TRUE;								// Next cycle (T5L) is last

		endcase
	end

	PLA_CPDIR: begin													// M1([4],4,3,5,[5])	CPI/CPIR/CPD/CPDR		z00_101x_x001

		casez(FSM_STATE)

			STATE_M1T4L: begin											// M1(4) Begin a read cycle for (HL)
				INC_SET			<= { TRUE, OPCODE_REG[3] };				// Set incrementer to add/sub for CPI/CPD
				FSM_STATE		<= STATE_MR1T1H;
			end



			STATE_MR1T1H: begin											// MR(3)
				ADDRESS_BUS		<= `CUR_HL;								// HL to address bus (and INCREMENTER)
			end

			STATE_MR1T3L: begin											// Now begin the comparison cycle for A
				ALU_OP2   		<= DATA_BUS;							// Data to ALU for comparison
			   `CUR_HL			<= INC_OUT;								// HL +/- 1
				FSM_STATE		<= STATE_GN1T1H;
			end



			STATE_GN1T1H:begin											// MG(5)
				ALU_OPCODE		<= ALU_CP;								// Intialize ALU for Compare
				ALU_OP1			<= `CUR_A;								// Compare with A
				ALU_INFLAGS		<= `CUR_F;
			end

			STATE_GN1T1L:begin
			   `CUR_F[7:1]		<= ALU_OUTFLAGS[7:1];					// Set flags except C
				FSM_STATE.T		<= STATE_T2H;	
			end

			STATE_GN1T2H: begin
			   	ADDRESS_BUS		<= `CUR_BC;								// BC to address bus for INCREMENTER
				INC_SET[0]		<= TRUE;								// Set incrementer to sub for BC count
			end

			STATE_GN1T2L: begin
			   `CUR_F[FLAG_P]	<= INC_EQ0;								// Set parity/overflow if BC is now 0
			   `CUR_BC			<= INC_OUT;								// BC - 1
				FSM_STATE.T		<= STATE_T3H;
			end

			STATE_GN1T3L:
				FSM_STATE.T 	<= STATE_T4H;

			STATE_GN1T4L: begin
				FSM_STATE.T		<= STATE_T5H;
			end

			STATE_GN1T5H: begin											// We are NOT doing a REPEAT (ie next cycle (T5L) is last) if:
				FSM_LAST_M		<= ~OPCODE_REG[4] | 					// The opcode is CPI/CPD
									INC_EQ0 |							// The BC register has reached 0
								   `CUR_F[FLAG_Z];						// The zero flag is set (Match found)
			end

			STATE_GN1T5L:begin											// If we are doing a REPEAT, move on to next cycle
				if (!FSM_LAST_M)	FSM_STATE <= STATE_GN2T1H;
			end



			STATE_GN2T1H: begin											// MG(5) for repeat
				ADDRESS_BUS		<= `REG_PC;								// Step back and do the instruction again
			end

			STATE_GN2T1L: begin
				ADDRESS_BUS		<= INC_OUT;								// PC - 1
				FSM_STATE.T		<= STATE_T2H;
			end

			STATE_GN2T2L: begin
			   `REG_PC			<= INC_OUT;								// PC - 2
				FSM_STATE.T		<= STATE_T3H;
			end

			STATE_GN2T3L:
				FSM_STATE.T		<= STATE_T4H;							// Timing

			STATE_GN2T4L:
				FSM_STATE.T		<= STATE_T5H;

			STATE_GN2T5H:
				FSM_LAST_M		<= TRUE;								// Instruction complete

		endcase
	end

		////////////////////////////////////////////////////////////////////////////
		// 8-Bit arithmetic group

	PLA_ARI_HXY: begin													// M1([4],4,[3])		ARI (HL/IX+n/IY+n)		z00_10xx_x110
		
		casez(FSM_STATE)
		
		STATE_M1T4L: begin							 					// Base address to WZ
		   `REG_WZ				<= `CUR_HL;
			FSM_STATE			<= (IX|IY)	? STATE_MR1T1H				// Select state for IX/IY prefix
											: STATE_MR2T1H;				// or not
		end



		STATE_MR1T1H: begin												// MR(3) PC to address bus to read displacement
			ADDRESS_BUS			<=`REG_PC;
		  	INC_SET				<= INC_ADD16;							// Set incrementer to add 16 bits
		end

		STATE_MR1T3L: begin
		   `REG_PC				<= INC_OUT;								// Add (sign extended) displacement to base
			ALU_OP2				<= DATA_BUS;							// Pick up displacement byte
			FSM_STATE			<= STATE_GN1T1H;						// Now start a new cycle for calculation
		end



		STATE_GN1T1H: begin												// MG(5) For displacement and timing purposes
			ALU_OPCODE			<= ALU_ADC;								// Prepare to add displacement
			ALU_OP1				<=`REG_Z;								// To temp reg
			ALU_INFLAGS			<= 8'd0;								// Clear carry
		end

		STATE_GN1T1L: begin
		   `REG_Z				<= ALU_RESULT;							// Low byte result to Z
			FSM_STATE.T			<= STATE_T2H;
		end

		STATE_GN1T2H: begin
			ALU_OP1				<=`REG_W;
			ALU_OP2				<= { 8{ ALU_OP2[7] }};					// This is 255 or 0 depending on the sign of OP2
			ALU_INFLAGS			<= ALU_OUTFLAGS;						// Also need the flags for any carry
		end

		STATE_GN1T2L: begin
		   `REG_W				<= ALU_RESULT;							// High byte result to W - Ignore flags
			FSM_STATE.T			<= STATE_T3H;
		end

		STATE_GN1T3L:
			FSM_STATE.T			<= STATE_T4H;							// Timing

		STATE_GN1T4L:
			FSM_STATE.T			<= STATE_T5H;

		STATE_GN1T5L:
			FSM_STATE			<= STATE_MR2T1H;



		STATE_MR2T1H: begin
			ADDRESS_BUS			<=`REG_WZ;								// MR(3) Read address to bus
		end

		STATE_MR2T3H: begin								 				// Initialize ALU
			ALU_OPCODE 			<= { ALU_ARI, OPCODE_REG[5:3] };
			ALU_OP1				<=`CUR_A;
			ALU_OP2				<= DATA_BUS;
			ALU_INFLAGS			<=`CUR_F;
			FSM_LAST_M			<= TRUE;
		end

		STATE_MR2T3L: begin												// Instruction complete
		   `CUR_A				<= ALU_RESULT;							// Save result and flags
		   `CUR_F				<= ALU_OUTFLAGS;
		end

		endcase
	end

	PLA_ARI_N: begin													// M1(4,3)				ARI r,n					z00_11xx_x110
		
		casez(FSM_STATE)

		STATE_M1T4L: begin												// Begin read cycle for immediate value
			FSM_STATE			<= STATE_MR1T1H;
		end



		STATE_MR1T1H: begin												// MR(3) PC to address bus
			ADDRESS_BUS			<=`REG_PC;
			INC_SET				<= INC_ADD16;							// Set incrementer to add 16 bits

			ALU_OPCODE  		<= { ALU_ARI, OPCODE_REG[5:3] };		// Initialise ALU for arithmetic operation
			ALU_OP1				<=`CUR_A;
			ALU_INFLAGS			<=`CUR_F;
		end

		STATE_MR1T3L: begin												// Update PC and initialize ALU
		   `REG_PC				<= INC_OUT;								// PC + 1
			ALU_OP2				<= DATA_BUS;
			FSM_LAST_M			<= TRUE;								// Instruction complete
		end



		STATE_MNT1H: begin												// Store result and flags in parallel with next M1/NI cycle
		   `CUR_A				<= ALU_RESULT;							// NB OPCODE not overwritten until T3H
		   `CUR_F				<= ALU_OUTFLAGS;
		end

		endcase
	end

	PLA_ARI_R: begin													// M1(4)				ARI r,r					z00_10xx_xyyy

		casez(FSM_STATE)

		STATE_M1T3L: begin
			CPU_REG_NUM			<= OPCODE_REG[2:0];
		end

        STATE_M1T4H: begin
			ALU_OPCODE 			<= { ALU_ARI, OPCODE_REG[5:3] };		// Initialize ALU
			ALU_OP1				<=`CUR_A;
			ALU_OP2				<= REG.R8[REG8_INDEX];
			ALU_INFLAGS			<=`CUR_F;
			FSM_LAST_M			<= TRUE;								// Instruction complete
		end

		STATE_M1T4L: begin												// Store result and flags back in AF
		   `CUR_A				<= ALU_RESULT;
		   `CUR_F				<= ALU_OUTFLAGS;
		end

		endcase
	end

	PLA_IDC_HXY: begin													// M1(4) 				INC/DEC (HL/IX+n/IY+n)	z00_0011_010x

		casez(FSM_STATE)
		
		STATE_M1T4L: begin												// Base address to WZ
		   `REG_WZ				<= `CUR_HL;
			FSM_STATE			<= (IX|IY)	? STATE_MR1T1H				// MR1 reads displacement for IX/IY
											: STATE_MR2T1H;				// MR2 reads memory location to inc/dec
		end



		STATE_MR1T1H: begin												// MR(3) Read displacement
			ADDRESS_BUS			<=`REG_PC;
			INC_SET				<= INC_ADD16;							// Set incrementer to add 16 bits
		end

		STATE_MR1T3L: begin
		   `REG_PC				<= INC_OUT;								// PC + 1 move past displacement
			ALU_OP2				<= DATA_BUS;							// Write it directly to the ALU
			FSM_STATE			<= STATE_GN1T1H;						// Now start a new cycle for calculation
		end



		STATE_GN1T1H: begin												// MG(5) For displacement and timing purposes
			ALU_OPCODE			<= ALU_ADC;								// Prepare to add displacement
			ALU_OP1				<=`REG_Z;								// To temp reg
			ALU_INFLAGS			<= 8'd0;								// Clear carry
		end

		STATE_GN1T1L: begin
		   `REG_Z				<= ALU_RESULT;							// Low byte result to Z
			FSM_STATE.T			<= STATE_T2H;
		end

		STATE_GN1T2H: begin
			ALU_OP1				<=`REG_W;
			ALU_OP2				<= {8{ ALU_OP2[7] }};					// This is 255 or 0 depending on the sign of OP2
			ALU_INFLAGS			<= ALU_OUTFLAGS;						// Also need the flags for any carry
		end

		STATE_GN1T2L: begin
		   `REG_W				<= ALU_RESULT;							// High byte result to W - Ignore flags
			FSM_STATE.T			<= STATE_T3H;
		end

		STATE_GN1T3L:
			FSM_STATE.T			<= STATE_T4H;							// Timing

		STATE_GN1T4L: 
			FSM_STATE.T			<= STATE_T5H;

		STATE_GN1T5L:
			FSM_STATE			<= STATE_MR2T1H;



		STATE_MR2T1H: begin												// MR(4)
			ADDRESS_BUS			<=`REG_WZ;					 			// Read address to bus
		end

		STATE_MR2T3L: begin								 				// Initialize ALU
			ALU_OPCODE			<= OPCODE_REG[0] ? ALU_SUB
												 : ALU_ADD;
			ALU_OP1				<= DATA_BUS;
			ALU_OP2				<= 8'h01;								// Value to add/sub
			ALU_INFLAGS			<=`CUR_F;
			FSM_STATE			<= STATE_MW1T1H;
		end



		STATE_MW1T1L: begin												// Now write back the result
			DATA_OUT			<= ALU_RESULT;
		   `CUR_F[7:1]			<= ALU_OUTFLAGS[7:1];					// Set flags except C
		end

		STATE_MW1T3H: begin												// MW(3) Write back result
			FSM_LAST_M			<= TRUE;								// Next cycle (T3L) is last
		end

		endcase
	end

	PLA_IDC_R: begin													// M1(4) 				INC/DEC r				z00_00xx_x10y


		casez(FSM_STATE)

		STATE_M1T3L: begin												// Decode register
			CPU_REG_NUM			<= OPCODE_REG[5:3];
		end
		
		STATE_M1T4H: begin
			ALU_OPCODE			<= OPCODE_REG[0] ? ALU_SUB				// Bit 0 indicates DEC or INC
												 : ALU_ADD;
			ALU_OP1				<= REG.R8[REG8_INDEX];
			ALU_OP2				<= 8'h01;								// Value to add/sub
			ALU_INFLAGS			<=`CUR_F;
			FSM_LAST_M			<= TRUE;
		end

		STATE_M1T4L: begin												// Now write back the result
			REG.R8[REG8_INDEX]	<= ALU_RESULT;
		   `CUR_F[7:1]			<= ALU_OUTFLAGS[7:1];					// Set flags except C
		end

		endcase
	end

	////////////////////////////////////////////////////////////////////////////
	// General purpose group

	PLA_DI: begin														// M1(4) 				DI						z00_1111_0011

		if (FSM_STATE == STATE_M1T4H) begin
		  { IFF1, IFF2 }		<= { FALSE, FALSE };					// Reset interrupt enable FFs
			FSM_LAST_M			<= TRUE;								// Next cycle (T4L) will be last
		end
	end

	PLA_EI: begin														// M1(4) 				EI						z00_1111_1011
		if (FSM_STATE == STATE_M1T4L) begin
		  { IFF1, IFF2 }		<= { TRUE, TRUE };
			FSM_STATE			<= STATE_M1T1H;							// Do not execute LAST_M, just start the next instruction
		end																// So there will be no check for an interrupt until AFTER the next one
	end

	PLA_CCF: begin														// M1(4) 				CCF						z00_0011_1111
		if (FSM_STATE == STATE_M1T4H) begin
		   `CUR_F[FLAG_C]		<= ~`CUR_F[FLAG_C];						// Invert the carry
			FSM_LAST_M			<= TRUE;
		end
	end

	PLA_SCF: begin														// M1(4) 				SCF						z00_0011_0111
		if (FSM_STATE == STATE_M1T4H) begin
		   `CUR_F[FLAG_C]		<= TRUE;								// Set the carry
			FSM_LAST_M			<= TRUE;
		end
	end

	PLA_CPL: begin														// M1(4) 				CPL						z00_0010_1111
		if (FSM_STATE == STATE_M1T4H) begin
		   `CUR_A				<= ~`CUR_A;								// Invert A
		   `CUR_F[FLAG_H]		<= TRUE;								// Set H and N
		   `CUR_F[FLAG_N]		<= TRUE;
			FSM_LAST_M			<= TRUE;
		end
	end

	PLA_DAA: begin														// M1(4)				DAA						z00_0010_0111

        casez(FSM_STATE)

		STATE_M1T3L: begin

			ALU_OPCODE			<= ALU_ADD;								// Prepare to add to A
			ALU_OP1				<= `CUR_A;
			ALU_OP2				<= 8'h00;

		end

		STATE_M1T4H: begin
            if (`CUR_F[FLAG_H] || `CUR_A[3:0] > 4'd9) begin
                `CUR_F[FLAG_H] 	<= TRUE;
                ALU_OP2[3:0]	<= 4'h6;
            end
            if (`CUR_F[FLAG_C] || `CUR_A[7:4] > 4'd9) begin				// Test upper nibble of A
                `CUR_F[FLAG_C]	<= TRUE;
                ALU_OP2[7:4]	<= 4'h6;
            end
 			FSM_LAST_M			<= TRUE;
		end

		STATE_M1T4L: begin
           `CUR_A				<= ALU_RESULT;
		end
		
		endcase
	end

	PLA_IM: begin														// M1(4)				IM n					010_01zx_x110
		if (FSM_STATE == STATE_M1T4H) begin
			INT_MODE			<= OPCODE_REG[4:3];						// This is 00-IM 0, 10-IM1, 11-IM2
			FSM_LAST_M			<= TRUE;
		end
	end

	PLA_NEG: begin														// M1(4) 				NEG						010_01zz_z100

		casez(FSM_STATE)
		
		STATE_M1T4H: begin
			ALU_OPCODE			<= ALU_ADD;								// NEG is CPL then +1
			ALU_OP1				<=~`CUR_A;								// CPL A
			ALU_OP2				<= 8'd1;
			ALU_INFLAGS			<= `CUR_F;
			FSM_LAST_M			<= TRUE;
		end

		STATE_M1T4L: begin
		   `CUR_A				<= ALU_RESULT;
		   `CUR_F				<= ALU_OUTFLAGS | 2;					// Flags + n set
		end

		endcase
	end

		////////////////////////////////////////////////////////////////////////////
		// 16-Bit arithmetic group

	PLA_ADHL_RR: begin													// M1(4,4,3) 			ADD HL,rr				z00_00xx_1001

		casez(FSM_STATE)

		STATE_M1T4L: begin
			FSM_STATE			<= STATE_GN1T1H;						// Start general purpose cycle for addition
		end



		STATE_GN1T1L: begin												// MG(4)
			CPU_REG_NUM			<= OPCODE_REG[6:4];						// Decode reg set 0 - BC/DE/HL/IX/IY/SP
			FSM_STATE.T			<= STATE_T2H;
		end

		STATE_GN1T2L: begin
		   `REG_WZ				<= REG.R16[REG16_INDEX];				// Value to add
			FSM_STATE.T			<= STATE_T3H;
		end

		STATE_GN1T3L: begin
			ALU_OPCODE			<= ALU_ADC;								//Add low bytes
			ALU_OP1				<= `CUR_L;
			ALU_OP2				<= `REG_Z;
			ALU_INFLAGS			<= 8'd0;
			FSM_STATE.T			<= STATE_T4H;
		end

		STATE_GN1T4L: begin
			`CUR_L				<= ALU_RESULT;							// Save low byte result
			FSM_STATE			<= STATE_GN2T1H;
		end



		STATE_GN2T1L: begin												// MG(3)
			ALU_OP1				<= `CUR_H;
			ALU_OP2				<= `REG_W;
			ALU_INFLAGS			<= ALU_OUTFLAGS;
			FSM_STATE.T			<= STATE_T2H;
		end

		STATE_GN2T2L: begin
		   `CUR_H				<= ALU_RESULT;
		   `CUR_F[FLAG_H]		<= ALU_OUTFLAGS[FLAG_H];				// Only these flags affected
		   `CUR_F[FLAG_N]		<= ALU_OUTFLAGS[FLAG_N];
		   `CUR_F[FLAG_C]		<= ALU_OUTFLAGS[FLAG_C];
			FSM_STATE.T			<= STATE_T3H;
		end

		STATE_GN2T3H: begin
			FSM_LAST_M			<= TRUE;
		end

		endcase
	end

	PLA_ASHL_RR: begin													// M1([4],4,4,3) 		ADC/SBC HL,rr			z00_01xx_y010
		
		casez(FSM_STATE)

		STATE_M1T4L: begin
			FSM_STATE			<= STATE_GN1T1H;						// Start general purpose cycle for addition
		end



		STATE_GN1T1L: begin												// MG(4)
			CPU_REG_NUM			<= { 1'b0, OPCODE_REG[5:4] };			// Decode reg set 0 - BC/DE/HL/IX/IY/SP
			FSM_STATE.T			<= STATE_T2H;
		end

		STATE_GN1T2L: begin
			`REG_WZ				<= REG.R16[REG16_INDEX];				// Save value in temp reg
			FSM_STATE.T			<= STATE_T3H;
		end

		STATE_GN1T3L: begin
			ALU_OPCODE			<= OPCODE_REG[3] ? ALU_ADC
												 : ALU_SBC;
			ALU_OP1				<= `CUR_L;
			ALU_OP2				<= `REG_Z;
			ALU_INFLAGS			<= `CUR_F;
			FSM_STATE.T			<= STATE_T4H;
		end

		STATE_GN1T4L: begin
			`CUR_L				<= ALU_RESULT;							// Save low byte result
			FSM_STATE			<= STATE_GN2T1H;
		end



		STATE_GN2T1L: begin												// MG(3)
			ALU_OP1				<= `CUR_H;								// Now the high byte - same opcode
			ALU_OP2				<= `REG_W;
			ALU_INFLAGS			<= ALU_OUTFLAGS;
			FSM_STATE.T			<= STATE_T2H;
		end

		STATE_GN2T2L: begin
		   `CUR_H				<= ALU_RESULT;
		   `CUR_F				<= { ALU_OUTFLAGS[7], ALU_OUTFLAGS[6] & ALU_INFLAGS[6], ALU_OUTFLAGS[5:0] };
			FSM_STATE.T			<= STATE_T3H;
		end

		STATE_GN2T3H: begin
			FSM_LAST_M			<= TRUE;
		end

		endcase
		
		end

	PLA_IDC_RR: begin													// M1([4],6) 			INC/DEC BC/DE/HL/SP		z00_00xx_y011

		casez(FSM_STATE)

		STATE_M1T4L: begin												// This takes 6 T states
			CPU_REG_NUM			<= OPCODE_REG[6:4];						// Decode reg set 0 (BC/DE/HL/IX/IY/SP)
			FSM_STATE.T			<= STATE_T5H;
		end

		STATE_M1T5L: begin												// As the Z80's incrementer is in use T1-T4
			ADDRESS_BUS			<= REG.R16[REG16_INDEX];
			INC_SET				<= { TRUE, OPCODE_REG[3] };				// Set incrementer add/sub for INC/DEC
			FSM_STATE.T			<= STATE_T6H;
		end

		STATE_M1T6H: begin
			REG.R16[REG16_INDEX]<= INC_OUT;
			FSM_LAST_M			<= TRUE;
		end

		endcase
	end

		////////////////////////////////////////////////////////////////////////////
		// Jump group

	PLA_JP_HXY: begin													// M1([4],4)			JP (HL/IX/IY)			z00_1110_1001

		casez(FSM_STATE)
		
		STATE_M1T4H: begin
			FSM_LAST_M			<= TRUE;								// Next cycle (T4L) is last
		end
		
		STATE_M1T4L: begin
		   `REG_PC	  			<= `CUR_HL;
		end

		endcase
	
	end

	PLA_JP_NN,															// M1(4) 				JP nn					z00_1100_0011
	PLA_JPCC_NN: begin													// M1(4) 				JP cc,nn				z00_11xx_x010

		casez(FSM_STATE)

		STATE_M1T4L: begin
			CC_INDEX			<= OPCODE_REG[5:3];						// Begin decoding CC
			CC_INFLAGS			<= `CUR_F;
			FSM_STATE			<= STATE_MR1T1H;						// We need to pick up the 2 byte address
		end



		STATE_MR1T1H: begin												// MR(3) Read immediate low byte
			ADDRESS_BUS			<=`REG_PC;
			INC_SET				<= INC_ADD16;							// Set incrementer add
		end

		STATE_MR1T3L: begin
		   `REG_Z				<= DATA_BUS;							// Store in temp reg
			FSM_STATE			<= STATE_MR2T1H;						// Another read for the high byte
		end



		STATE_MR2T1H: begin												// MR(3) Read immediate high byte
			ADDRESS_BUS			<= INC_OUT;								// PC + 1
		end

		STATE_MR2T3H: begin												// MR(3) Temp reg now holds address
			FSM_LAST_M			<= TRUE;								// Next cycle (T3L) is last
		end

		STATE_MR2T3L: begin												// Take the jump : continue
		   `REG_PC 				<= OPCODE_REG[0] | CC_RESULT ? { DATA_BUS, `REG_Z } : INC_OUT;
		end

		endcase
	end

	PLA_DJNZ_N: begin													// M1(5,3,[5])			DJNZ n					z00_0001_0000

		casez(FSM_STATE)

		STATE_M1T4L: begin
			FSM_STATE.T			<= STATE_T5H;							// We need to pick up the 1 byte displacement
		end

		STATE_M1T5H: begin												// Prepare for DEC B
			ALU_OPCODE			<= ALU_SUB;
			ALU_OP1				<= `CUR_B;								// Value of B reg
			ALU_OP2				<= 1;									// Subtract 1
		end

		STATE_M1T5L: begin
		   `CUR_B				<= ALU_RESULT;							// Result back to B
			FSM_STATE			<= STATE_MR1T1H;						// We need to pick up the 1 byte displacement
		end



		STATE_MR1T1H: begin												// MR(3) Read the displacement
			ADDRESS_BUS			<= `REG_PC;
			INC_SET				<= INC_ADD16;							// Set incrementer add
		end

		STATE_MR1T3H: begin
			FSM_LAST_M			<= ALU_OUTFLAGS[FLAG_Z];				// If Z then B = 0 so instruction is complete
		end

		STATE_MR1T3L: begin												// Take jump if NZ, do not save flags
		   `REG_PC				<= INC_OUT;								// PC + 1
		   `REG_Z				<= DATA_BUS;							// And read displacement into temp reg
		   
			if (!FSM_LAST_M)	FSM_STATE <= STATE_GN1T1H;				// Start a general cycle to do calculation
		end



		STATE_GN1T1H:begin												// MG(5) Add displacement to PC
			ALU_OPCODE			<= ALU_ADC;								// Initialize ALU for addition
			ALU_OP1				<=`REG_PCL;
			ALU_OP2				<=`REG_Z;
			ALU_INFLAGS			<= 8'd0;
		end

		STATE_GN1T1L: begin
		   `REG_PCL				<= ALU_RESULT;							// Low byte result
			FSM_STATE.T			<= STATE_T2H;
		end

		STATE_GN1T2H: begin
			ALU_OP1				<=`REG_PCH;
			ALU_OP2				<= {8{ ALU_OP2[7] }};					// This is 255 or 0 depending on the sign of OP2
			ALU_INFLAGS			<= ALU_OUTFLAGS;						// Also need the flags for any carry
		end

		STATE_GN1T2L: begin
		   `REG_PCH				<= ALU_RESULT;							// High byte result to PC - Ignore flags
			FSM_STATE.T			<= STATE_T3H;
		end

		STATE_GN1T3L:
			FSM_STATE.T			<= STATE_T4H;							// Timing

		STATE_GN1T4L:
			FSM_STATE.T			<= STATE_T5H;

		STATE_GN1T5H:
		   FSM_LAST_M			<= TRUE;

		endcase
	end

	PLA_JR_N,															// M1(4) 				JR n					0001_1000
	PLA_JRCC_N: begin													// M1(4) 				JR cc,n					001x_x000

		casez(FSM_STATE)

		STATE_M1T4L: begin
			CC_INDEX			<= { 1'b0, OPCODE_REG[4:3] };			// Begin decoding CC
			CC_INFLAGS			<= `CUR_F;
			FSM_STATE			<= STATE_MR1T1H;						// We need to pick up the 1 byte displacement
		end



		STATE_MR1T1H: begin												// MR(3) Read data byte
			ADDRESS_BUS			<= `REG_PC;
			INC_SET				<= INC_ADD16;							// Set incrementer add 16 bits
		end

		STATE_MR1T3H: begin
		   `REG_PC				<= INC_OUT;								// PC + 1
			FSM_LAST_M			<= OPCODE_REG[5] & ~CC_RESULT;			// Next cycle is last if jump NOT taken
		end

		STATE_MR1T3L: begin
		   `REG_Z 				<= DATA_BUS;							// Save displacement in temp reg
			if (!FSM_LAST_M)	FSM_STATE <= STATE_GN1T1H;				// Start a general cycle if taking jump (ie NOT last cycle)
		end



		STATE_GN1T1H:begin												// MG(5) Add displacement to PC
			ALU_OPCODE			<= ALU_ADC;								// Initialize ALU for addition
			ALU_OP1				<=`REG_PCL;
			ALU_OP2				<=`REG_Z;
			ALU_INFLAGS			<= 8'd0;
		end

		STATE_GN1T1L: begin
		   `REG_PCL				<= ALU_RESULT;							// Low byte result
			FSM_STATE.T			<= STATE_T2H;
		end

		STATE_GN1T2H: begin
			ALU_OP1				<=`REG_PCH;
			ALU_OP2				<= {8{ ALU_OP2[7] }};					// This is 255 or 0 depending on the sign of OP2
			ALU_INFLAGS			<= ALU_OUTFLAGS;						// Also need the flags for any carry
		end

		STATE_GN1T2L: begin
		   `REG_PCH				<= ALU_RESULT;							// High byte result to W - Ignore flags
			FSM_STATE.T			<= STATE_T3H;
		end

		STATE_GN1T3L:
			FSM_STATE.T			<= STATE_T4H;

		STATE_GN1T4L:
			FSM_STATE.T			<= STATE_T5H;

		STATE_GN1T5H:
		   FSM_LAST_M			<= TRUE;								// Next cycle is last

		endcase
	end

	////////////////////////////////////////////////////////////////////////////
	// Call/Return group

	PLA_CALL_NN,														// M1(4,3,4,3,3)		CALL nn					1100_1101
	PLA_CLCC_NN: begin													// M1(4,3,[4],[3],3)	CALL cc,nn				11xx_x100

		casez(FSM_STATE)

		STATE_M1T4L: begin
			CC_INDEX			<= OPCODE_REG[5:3];						// Begin decoding CC
			CC_INFLAGS			<= `CUR_F;
			FSM_STATE			<= STATE_MR1T1H;						// We need to pick up the 2 byte address
		end



		STATE_MR1T1H: begin												// MR(3) Read immediate low byte
			ADDRESS_BUS			<= `REG_PC;
			INC_SET				<= INC_ADD16;							// Set incrementer add 16 bits
		end

		STATE_MR1T3L: begin
		   `REG_Z				<= DATA_BUS;							// Store in temp reg
			FSM_STATE			<= STATE_MR2T1H;						// Another read for the high byte
		end



		STATE_MR2T1H: begin												// MR(3/4) Read immediate high byte
			ADDRESS_BUS			<= INC_OUT;								// PC + 1
		end

		STATE_MR2T3H: begin												// Temp reg now holds address
		   `REG_PC				<= INC_OUT;								// PC + 2
			FSM_LAST_M			<= OPCODE_REG[0] & ~CC_RESULT;			// Next cycle (T3L) is last if NOT taking jump
		end

		STATE_MR2T3L: begin												// Take jump, move on to stack return address
		   `REG_W				<= DATA_BUS;
			if (!FSM_LAST_M)	FSM_STATE.T <= STATE_T4H;				// One more cycle if taking jump for timing
		end

		STATE_MR2T4L: begin
			ADDRESS_BUS			<= `REG_SP;								// Stack pointer to incrementer
			INC_SET[0]			<= TRUE;								// Set to SUB as we write to SP - 1
			FSM_STATE			<= STATE_MW1T1H;						// Now begin stacking the return address
		end



		STATE_MW1T1H: begin												// MW(3)
			ADDRESS_BUS			<= INC_OUT;								// SP - 1
		end

		STATE_MW1T1L: begin
			DATA_OUT			<= `REG_PCH;							// Stack high byte
		end

		STATE_MW1T3L: begin												// Now write the high byte
			FSM_STATE			<= STATE_MW2T1H;
		end		



		STATE_MW2T1H: begin												// MW(3)
			ADDRESS_BUS			<= INC_OUT;								// PC - 2
		end

		STATE_MW2T1L: begin
			DATA_OUT			<= `REG_PCL;							// Stack low byte
		end

		STATE_MW2T3H: begin												// Now write the high byte
		   `REG_SP				<= ADDRESS_BUS;
		   `REG_PC				<= `REG_WZ;								// Take the jump
			FSM_LAST_M			<= TRUE;
		end

		endcase
	end

	PLA_RET,															// M1(4,3,3) 			RET 					1100_1001
	PLA_RET_CC,															// M1(4,3,3) 			RETI					0100_1101
	PLA_RET_NI: begin													// M1(4,3,3)			RETN					0100_0101
																		// M1(5,3,3) 			RET cc					11xx_x000
		casez(FSM_STATE)

		STATE_M1T4L: begin												// If no condition, return immediately else start extra cycle
			CC_INDEX			<= OPCODE_REG[5:3];						// Begin decoding CC
			CC_INFLAGS			<=`CUR_F;
			FSM_STATE			<= OPCODE_REG[0] ? STATE_MR1T1H			// Unconditional RET
												 : STATE_M1T5H;			// Evaluate condition
		end

		STATE_M1T5H: begin												// This cycle only executed if conditional RET
			FSM_LAST_M			<= ~CC_RESULT;							// NOT taking the return
		end

		STATE_M1T5L: begin
			if (!FSM_LAST_M)	FSM_STATE <= STATE_MR1T1H;				// Take the return if not last cycle
		end



		STATE_MR1T1H: begin												// MR(3) Read low byte
			ADDRESS_BUS			<=`REG_SP;								// SP to address bus
			INC_SET				<= INC_ADD16;							// Set incrementer add 16 bits
		end

		STATE_MR1T3L: begin
		   `REG_PCL				<= DATA_BUS;							// Read low byte from stack
			FSM_STATE			<= STATE_MR2T1H;						// Another read for the high byte
		end



		STATE_MR2T1H: begin												// MR(3)
			ADDRESS_BUS			<= INC_OUT;								// SP + 1
		end

		STATE_MR2T3H: begin
		   `REG_SP				<= INC_OUT;								// SP + 2
			FSM_LAST_M			<= TRUE;								// Next cycle (T3L) is last
		end

		STATE_MR2T3L: begin
		   `REG_PCH				<= DATA_BUS;							// Read high byte
			if (OPCODE_REG[3:2] == 2'b01)	IFF1 <= IFF2;				// Restore INT enable state for RETN ONLY
		end

		endcase
	end

	PLA_RST_N: begin													// M1(5) 				RST n					z00_11xx_x111

		casez(FSM_STATE)

		STATE_M1T4L: begin
			FSM_STATE			<= STATE_M1T5H;							// Extra cycle to calc the address
		end

		STATE_M1T5L: begin
		   `REG_WZ				<= { 10'b0, OPCODE_REG[5:3], 3'b0 };	// Calculate the RST address based on opcode bits
			ADDRESS_BUS			<= `REG_SP;								// Prepare to stack high byte
			INC_SET				<= INC_SUB16;							// Set incrementer to sub
			FSM_STATE			<= STATE_MW1T1H;						// Now stack the return address
		end



		STATE_MW1T1H: begin												// MW(3)
			ADDRESS_BUS			<= INC_OUT;								// SP - 1
		end

		STATE_MW1T1L: begin
			DATA_OUT			<= `REG_PCH;							// PC High byte
		end

		STATE_MW1T3L: begin												// Now write the high byte
			FSM_STATE			<= STATE_MW2T1H;
		end		



		STATE_MW2T1H: begin												// MW(3)
			ADDRESS_BUS			<= INC_OUT;								// SP - 2
		end

		STATE_MW2T1L: begin
			DATA_OUT			<= `REG_PCL;
		end

		STATE_MW2T3H: begin												// Now write the high byte
		   `REG_SP				<= ADDRESS_BUS;							// Update SP
		   `REG_PC				<=`REG_WZ;								// Take the jump
			FSM_LAST_M			<= TRUE;
		end		

		endcase
	end

////////////////////////////////////////////////////////////////////////////
		// Shift/Rotate and BIT/SET/RES group

	PLA_RRLC_A: begin													// M1(4) 				RLCA/RLA/RRCA/RRA		z00_000z_z111

		casez(FSM_STATE)

		STATE_M1T4H: begin
			ALU_OPCODE			<= { ALU_SHR, OPCODE_REG[5:3] };		// Shift/rotate opcodes 10zzz
			ALU_OP1				<= `CUR_A;
			ALU_INFLAGS			<= `CUR_F;
			FSM_LAST_M			<= TRUE;
		end
		
		STATE_M1T4L: begin
		   `CUR_A				<= ALU_RESULT;							// Store result and flags
		   `CUR_F[1:0]			<= ALU_OUTFLAGS[1:0];					// Set only N and C
		end

		endcase		
	end

	PLA_SHR_HXY: begin													// M1([4],4,[3],4/5,4,3)SH/RO (HL/IX+n/IY+n)	z01_00zz_z110

		casez(FSM_STATE)

		STATE_M1T3L: begin
		   `REG_WZ				<= `CUR_HL;								// Base address to temp reg
		end
		
		STATE_M1T4H: begin
			ALU_OPCODE			<= ALU_ADC;								// Prepare to add displacement (already in OP2)
			ALU_OP1				<=`REG_Z;								// To temp reg
			ALU_INFLAGS			<= 8'd0;								// Clear carry
		end

		STATE_M1T4L: begin
			FSM_STATE			<= (IX|IY)	? STATE_M1T5H
											: STATE_MR1T1H;
		end

		STATE_M1T5H: begin
		   `REG_Z				<= ALU_RESULT;							// Low byte result to Z
			ALU_OP1				<=`REG_W;
			ALU_OP2				<= {8{ ALU_OP2[7] }};					// This is 255 or 0 depending on the sign of OP2
			ALU_INFLAGS			<= ALU_OUTFLAGS;						// Also need the flags for any carry
		end

		STATE_M1T5L: begin												// Extra cycle to add displacement
		   `REG_W				<= ALU_RESULT;							// High byte result to W - Ignore flags
			FSM_STATE			<= STATE_MR1T1H;
		end



		STATE_MR1T1H: begin												// MR(4)
			ADDRESS_BUS			<= `REG_WZ;
		end

		STATE_MR1T3L: begin
			ALU_OP1				<= DATA_BUS;							// Byte read from DATA_BUS into ALU
			ALU_OPCODE			<= { ALU_SHR, OPCODE_REG[5:3] };
			ALU_INFLAGS			<= `CUR_F;
			FSM_STATE.T			<= STATE_T4H;							// Extra cycle for timing
		end

		STATE_MR1T4L: begin
			FSM_STATE			<= STATE_MW1T1H;						// Begin write back
		end



		STATE_MW1T1L: begin												// MW(3) ADDRESS_BUS still holds correct address
			DATA_OUT			<= ALU_RESULT;
		   `CUR_F				<= ALU_OUTFLAGS;
		end

		STATE_MW1T3H: begin
			FSM_LAST_M			<= TRUE;
		end

		endcase
	end

	PLA_BIT_HXY: begin													// M1([4],4,[3],4/5,4) 	BIT n,(HL/IX+n/IY+n)	z01_01xx_x110

		casez(FSM_STATE)

		STATE_M1T3L: begin
		   `REG_WZ				<= `CUR_HL;								// Base address to temp reg
		end
		
		STATE_M1T4H: begin
			ALU_OPCODE			<= ALU_ADC;								// Prepare to add displacement (already in OP2)
			ALU_OP1				<=`REG_Z;								// To temp reg
			ALU_INFLAGS			<= 8'd0;								// Clear carry
		end

		STATE_M1T4L: begin
			FSM_STATE 			<= (IX|IY)	? STATE_M1T5H				// If using IX/IY, add cycle for addition
											: STATE_MR1T1H;
		end

		STATE_M1T5H: begin
	       `REG_Z				<= ALU_RESULT;							// Low byte result to Z
			ALU_OP1				<=`REG_W;
			ALU_OP2				<= {8{ ALU_OP2[7] }};					// This is 255 or 0 depending on the sign of OP2
			ALU_INFLAGS			<= ALU_OUTFLAGS;						// Also need the flags for any carry
		end

		STATE_M1T5L: begin												// Extra cycle to add displacement
		   `REG_W				<= ALU_RESULT;							// High byte result to W - Ignore flags
			FSM_STATE			<= STATE_MR1T1H;
		end



		STATE_MR1T1H: begin												// MR(4)
			ADDRESS_BUS			<= `REG_WZ;
		end

		STATE_MR1T3H: begin
			ALU_OP2				<= 8'd0;								// Clear OP2 to receive the test bit
			ALU_OPCODE			<= ALU_AND;
		end

		STATE_MR1T3L: begin
			ALU_OP1					<= DATA_BUS;
			ALU_OP2[OPCODE_REG[5:3]]<= TRUE;							// Test the bit
			FSM_STATE.T 			<= STATE_T4H;						// Extra cycle to set flags
		end
		
		STATE_MR1T4H: begin
		   `CUR_F[7:1]			<= ALU_OUTFLAGS[7:1];					// Set flags except C
			FSM_LAST_M			<= TRUE;								// All done
		end

		endcase
	end

	PLA_SET_HXY,														// M1([4],4,[3],4/5,4,3) SET n,(HL/IX+n/IY+n)	z01_11xx_x110
	PLA_RES_HXY: begin													// M1([4],4,[3],4/5,4,3) RES n,(HL/IX+n/IY+n)	z01_10xx_x110

		casez(FSM_STATE)

		STATE_M1T3L: begin
		   `REG_WZ				<= `CUR_HL;								// Base address to temp reg
		end
		
		STATE_M1T4H: begin
			ALU_OPCODE			<= ALU_ADC;								// Prepare to add displacement (already in OP2)
			ALU_OP1				<=`REG_Z;								// To temp reg
			ALU_INFLAGS			<= 8'd0;								// Clear carry
		end

		STATE_M1T4L: begin
			FSM_STATE			<= (IX|IY)	? STATE_M1T5H
											: STATE_MR1T1H;
		end

		STATE_M1T5H: begin
		   `REG_Z				<= ALU_RESULT;							// Low byte result to Z
			ALU_OP1				<=`REG_W;
			ALU_OP2				<= {8{ ALU_OP2[7] }};					// This is 255 or 0 depending on the sign of OP2
			ALU_INFLAGS			<= ALU_OUTFLAGS;						// Also need the flags for any carry
		end

		STATE_M1T5L: begin												// Extra cycle to add displacement
		   `REG_W				<= ALU_RESULT;							// High byte result to W - Ignore flags
			FSM_STATE			<= STATE_MR1T1H;	
		end



		STATE_MR1T1H: begin												// MR(4)
			ADDRESS_BUS			<= `REG_WZ;
		end

		STATE_MR1T3L: begin
			DATA_OUT			<= DATA_BUS;							// Read byte then write back
			FSM_STATE			<= STATE_MR1T4H;						// Extra cycle to set/res bit
		end

		STATE_MR1T4L: begin
			DATA_OUT[OPCODE_REG[5:3]]<= OPCODE_REG[6];					// Set/Clear the bit
			FSM_STATE			<= STATE_MW1T1H;						// Write back value
		end



		STATE_MW1T3H: begin												// MW(3)
			FSM_LAST_M			<= TRUE;
		end
		
		endcase
	end

	PLA_SHR_R: begin													// M1(4,4) 				SH/RO r					z01_00xx_xyyy

		casez(FSM_STATE)

		STATE_M1T3L: begin
			CPU_REG_NUM			<= OPCODE_REG[2:0];						// Decode reg
		end

		STATE_M1T4H: begin
			ALU_OPCODE			<= { ALU_SHR, OPCODE_REG[5:3] };		// Shift/rotate opcodes 01zzz
			ALU_OP1				<= REG.R8[REG8_INDEX];
			ALU_INFLAGS			<=`CUR_F;
			FSM_LAST_M			<= TRUE;
		end

		STATE_M1T4L: begin
			REG.R8[REG8_INDEX]	<= ALU_RESULT;							// Store result and flags
		   `CUR_F				<= ALU_OUTFLAGS;
		end
		endcase
	end

	PLA_BIT_R: begin													// M1(4,4)				BIT n,r					z01_01xx_xyyy

		casez(FSM_STATE)													// M1 (4) - Opcode

		STATE_M1T3L: begin
			CPU_REG_NUM			<= OPCODE_REG[2:0];						// Decode reg
			ALU_OP2				<= 0;									// This will hold the one bit mask
		end

		STATE_M1T4H: begin												// Set Z flag
			ALU_OPCODE					<= ALU_AND;						// Do an AND to test the bit
			ALU_OP1						<= REG.R8[REG8_INDEX];
			ALU_OP2[OPCODE_REG[5:3]]	<= TRUE;						// Set the mask bit
			FSM_LAST_M					<= TRUE;
		end

		STATE_M1T4L: begin
		   `CUR_F[7:1]			<= ALU_OUTFLAGS[7:1];					// Set flags except C
		end

		endcase
	end

		// SET/RES n, r - (4, 4) (BITS, OP)

	PLA_SET_R,															// M1(4,4)				SET n,r					z01_11xx_xyyy
	PLA_RES_R: begin													// M1(4,4)				RES n,r					z01_10xx_xyyy

		casez(FSM_STATE)													// M1 (4) - Opcode

		STATE_M1T3L: begin
			CPU_REG_NUM			<= OPCODE_REG[2:0];						// Decode reg
		end

		STATE_M1T4H: begin												// Set bit in reg
			REG.R8[REG8_INDEX][OPCODE_REG[5:3]]<= OPCODE_REG[6];
			FSM_LAST_M			<= TRUE;
		end

		endcase
	end
	
		// RLD/RRD - (4, 4, 3, 4, 3) (EXTD, OP, RD, GEN, WR)

	PLA_RLRD: begin														// M1(4,4)				RLD						010_0110_1111
																		// M1(4,4)				RRD						010_0110_0111
		casez(FSM_STATE)
	
		STATE_M1T4L: begin												// M1 (4) - Opcode
			FSM_STATE			<= STATE_MR1T1H;						// Begin memory read cycle
		end



		STATE_MR1T1H: begin												// MR(3)
			ADDRESS_BUS			<= `CUR_HL;								// Read from HL
		end

		STATE_MR1T3L: begin												// Read to temp reg
		   `REG_Z				<= DATA_BUS;
			FSM_STATE			<= STATE_GN1T1H;						// General cycle for manipulation
		end



		STATE_GN1T1H: begin												// MG(4)
			if (OPCODE_REG[3]) begin
			   `CUR_A[3:0] 		<= `REG_Z[7:4];							// RLD
				DATA_OUT[7:4]	<= `REG_Z[3:0];
				DATA_OUT[3:0]	<= `CUR_A[3:0];
			end else begin
			   `CUR_A[3:0] 		<= `REG_Z[3:0];							// RRD
				DATA_OUT[3:0]	<= `REG_Z[7:4];
				DATA_OUT[7:4]	<= `CUR_A[3:0];
			end
		end

		STATE_GN1T1L: begin	
			ALU_OPCODE			<= ALU_FLG;								// Now use the ALU to set the flags
			ALU_OP1				<=`CUR_A;
			ALU_INFLAGS			<=`CUR_F;
			FSM_STATE.T			<= STATE_T2H;
		end

		STATE_GN1T2L: begin
		   `CUR_F				<= ALU_OUTFLAGS;						// Set flags except C (pass thru)
			FSM_STATE.T			<= STATE_T3H;
		end

		STATE_GN1T3L:
			FSM_STATE.T			<= STATE_T4H;							// Timing 4 cycles

		STATE_GN1T4L:
			FSM_STATE			<= STATE_MW1T1H;



		STATE_MW1T3H:													// MW (3) Write DATA_OUT to memory
			FSM_LAST_M			<= TRUE;

		endcase
	end

	////////////////////////////////////////////////////////////////////////////
	// I/O group

	PLA_IO_A_N: begin													// M1(4) 				IN A,(n)/OUT (n),A		z00_1101_x011

		casez(FSM_STATE)

			STATE_M1T4L: begin				
				FSM_STATE		<= STATE_MR1T1H;						// Begin read cycle for immediate
			end



			STATE_MR1T1H: begin											// MR(3)
				ADDRESS_BUS		<= `REG_PC;								// Read from this address
				INC_SET			<= INC_ADD16;							// Set incrementer add 16 bits
			end

			STATE_MR1T3H: begin
				`REG_PC			<= INC_OUT;								// Step past immediate
			end

			STATE_MR1T3L: begin
				ADDRESS_BUS		<= { `CUR_A, DATA_BUS };				// Set IO port address
				FSM_STATE		<= OPCODE_REG[3] ? STATE_IRT1H : STATE_IWT1H;
			end



			STATE_IRT4H: begin											// IR(4)
			   FSM_LAST_M		<= TRUE;								// Next cycle (T4L) is last
			end

			STATE_IRT4L: begin
			  `CUR_A			<= DATA_BUS;							// Read value to A
			end



			STATE_IWT1L: begin											// IW(4)
				DATA_OUT		<= `CUR_A;								// Write value in A
			end

			STATE_IWT4H: begin
				FSM_LAST_M		<= TRUE;								// Next cycle (T4L) is last
			end

		endcase
	end

	PLA_IO_R_C: begin													// M1([4],4,4)			IN r,(c)				010_01xx_x000
																		// M1([4],4,4)			OUT (c),r				010_01xx_x001
		casez(FSM_STATE)

			STATE_M1T4L: begin
				ADDRESS_BUS		<=`CUR_BC;
				CPU_REG_NUM		<= OPCODE_REG[5:3];						// Reg decode
				FSM_STATE		<= OPCODE_REG[0] ? STATE_IWT1H : STATE_IRT1H;
			end


			STATE_IRT4H: begin											// IR(4)
				ALU_OPCODE		<= ALU_FLG;								// Set flags only
				ALU_OP1			<= DATA_BUS;
				ALU_INFLAGS		<=`CUR_F;
				FSM_LAST_M		<= TRUE;								// Next cycle (T4L) is last
			end

			STATE_IRT4L: begin
				REG.R8[REG8_INDEX] <= ALU_OP1;
			   `CUR_F			<= ALU_OUTFLAGS;						// Set flags except C (passed thru from inflags)
			end



			STATE_IWT1L: begin											// IW(4)
				DATA_OUT		<= REG.R8[REG8_INDEX];
			end

			STATE_IWT4H: begin
			   FSM_LAST_M		<= TRUE;								// Next cycle (T4L) is last
			end

		endcase
	end

	PLA_INIDR: begin													// M1(4,4) 				INI/INIR/IND/INDR		010_101y_x010

		casez(FSM_STATE)
		
		STATE_M1T4L: begin
			FSM_STATE.T			<= STATE_T5H;							// Extra M1 cycle for something
		end
		
		STATE_M1T5L: begin												// Begin IO read
			FSM_STATE			<= STATE_IRT1H;
		end



		STATE_IRT1H: begin												// IR(4)
			ADDRESS_BUS			<= `CUR_BC;								// IO port address
		end

		STATE_IRT4H: begin
			DATA_OUT			<= DATA_BUS;
		end

		STATE_IRT4L: begin
			FSM_STATE			<= STATE_MW1T1H;						// Now write the byte to memory
		end



		STATE_MW1T1H: begin												// MW(3)
			ADDRESS_BUS			<= `CUR_HL;								// Write at address held in HL
			INC_SET				<= { TRUE, OPCODE_REG[3] };				// Set incrementer add/sub 16 bits
			ALU_OPCODE			<= ALU_SUB;
			ALU_OP1				<=`CUR_B;								// Value of B reg
			ALU_OP2				<= 1;									// Subtract 1
		end

		STATE_MW1T3H: begin
		  `CUR_B				<= ALU_RESULT;
		  `CUR_F[7:1]			<= ALU_OUTFLAGS[7:1];					// Set flags except C
		  `CUR_HL				<= INC_OUT;								// Update HL
		   FSM_LAST_M			<= ~OPCODE_REG[4] | `CUR_F[FLAG_Z];		// Last cycle if no repeat or Zero flag set
		end

		STATE_MW1T3L: begin
			if (!FSM_LAST_M)	FSM_STATE <= STATE_GN1T1H;				// If instruction not complete, start general cycle
		end



		STATE_GN1T1L: begin
			ADDRESS_BUS			<=`REG_PC;								// Step back and do the instruction again
			INC_SET[0]			<= TRUE;								// Set to SUB
			FSM_STATE.T			<= STATE_T2H;
		end

		STATE_GN1T2L: begin
			ADDRESS_BUS			<= INC_OUT;								// PC - 1
			FSM_STATE.T			<= STATE_T3H;
		end

		STATE_GN1T3L: begin
		   `REG_PC				<= INC_OUT;								// PC - 2
			FSM_STATE.T			<= STATE_T4H;
		end 

		STATE_GN1T4L:
			FSM_STATE.T			<= STATE_T5H;

		STATE_GN1T5H:
			FSM_LAST_M			<= TRUE;								// Instruction complete

		endcase
	end

	PLA_OUTIDR: begin													// M1(5) OUTI/OTIR/OUTD/OTDR

		casez(FSM_STATE)
		
		STATE_M1T4L: begin
			FSM_STATE.T			<= STATE_T5H;							// Extra M1 cycle for something
		end
		
		STATE_M1T5L: begin												// Begin memory read
			FSM_STATE			<= STATE_MR1T1H;
		end



		STATE_MR1T1H: begin												// MR(3)
			ADDRESS_BUS			<= `CUR_HL;								// HL to address bus
			INC_SET				<= { TRUE, OPCODE_REG[3]};				// Set incrementer add/sub 16 bits
		end

		STATE_MR1T3H: begin
			DATA_OUT			<= DATA_BUS;							// Data read is output
			ALU_OPCODE			<= ALU_SUB;
			ALU_OP1				<=`CUR_B;								// Value of B reg
			ALU_OP2				<= 1;									// Subtract 1
		end

		STATE_MR1T3L: begin
		   `CUR_B				<= ALU_RESULT;
		   `CUR_F[7:1]			<= ALU_OUTFLAGS[7:1];					// Set flags except C
		   `CUR_HL				<= INC_OUT;								// Need to update HL before address bus used for IO
			FSM_STATE			<= STATE_IWT1H;							// Now write the byte to IO
		end



		STATE_IWT1H: begin												// IW(4)
			ADDRESS_BUS			<=`CUR_BC;								// IO Port address
			FSM_LAST_M			<= ~OPCODE_REG[4] | `CUR_F[FLAG_Z];		// Set last machine cycle if not repeating or if zero flag set
		end

		STATE_IWT4L: begin
			if (!FSM_LAST_M)	FSM_STATE	<= STATE_GN1T1H;
		end

		

		STATE_GN1T1L: begin
			ADDRESS_BUS			<= `REG_PC;								// Step back and do the instruction again
			INC_SET[0]			<= TRUE;								// Set to SUB
			FSM_STATE.T			<= STATE_T2H;
		end

		STATE_GN1T2L: begin
			ADDRESS_BUS			<= INC_OUT;								// PC - 1
			FSM_STATE.T			<= STATE_T3H;
		end

		STATE_GN1T3L: begin
		   `REG_PC				<= INC_OUT;								// PC - 2
			FSM_STATE.T			<= STATE_T4H;
		end

		STATE_GN1T4L:
			FSM_STATE.T			<= STATE_T5H;

		STATE_GN1T5H:
			FSM_LAST_M			<= TRUE;								// Instruction complete

		endcase
	end

		////////////////////////////////////////////////////////////////////////////
		// Interrupt acknowledge

	PLA_I1_NMI: begin													// Interrupt acknowledge NMI/INT1

		casez(FSM_STATE)

		STATE_M1T4L: begin												// Pseudo M1 Cycle complete. Begin stacking PC
			ADDRESS_BUS			<=`REG_SP;
			INC_SET				<= INC_SUB16;							// Set incrementer sub 16 bits
			FSM_STATE			<= STATE_MW1T1H;
		end



		STATE_MW1T1H: begin												// MW(4)
			ADDRESS_BUS			<= INC_OUT;								// SP - 1
		end

		STATE_MW1T1L: begin
			DATA_OUT			<=`REG_PCH;								// Stack PC high byte
		end

		STATE_MW1T3L: begin
			FSM_STATE			<= STATE_MW2T1H;
		end		



		STATE_MW2T1H: begin												// MW(4)
			ADDRESS_BUS			<= INC_OUT;								// SP - 2
		end

		STATE_MW2T1L: begin												// MW(4)
			DATA_OUT			<=`REG_PCL;								// Stack low byte
		end

		STATE_MW2T3H: begin
		   `REG_SP				<= ADDRESS_BUS;							// Update SP
		   `REG_PC				<=`REG_WZ;								// Take the jump
			FSM_LAST_M			<= TRUE;
		end	

		endcase
	end

	default: begin														// NOP etc - start a new instruction
		if ( FSM_STATE == STATE_M1T4H) begin
			FSM_LAST_M			<= TRUE;
		end
	end

	endcase

	end

endmodule