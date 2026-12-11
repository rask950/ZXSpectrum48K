
`timescale 1ns / 1ps

module top (
	input sys_clk
);

`include "..\\Global.vh"

	reg				[ 1: 0]	INC_SET;									// Incrementer direction
	reg						INC_EQ1;									// Number of bits (0=7, 1=16)
	reg				[15: 0]	INC_IN;										// Input to incrementer
	wire			[15: 0]	INC_OUT;									// Output from incrementer

	initial begin
		INC_SET = 2'b10;
		INC_IN = 16'h007F;

		#0 $monitor("direction %b bits %b input %h output %h eq1 %b", INC_SET[0], INC_SET[1], INC_IN, INC_OUT, INC_EQ1 );
		#0 $display("direction %b bits %b input %h output %h eq1 %b", INC_SET[0], INC_SET[1], INC_IN, INC_OUT, INC_EQ1 );
	end

	Z80_INCREMENTER ZINC (
		.INC_SET(		INC_SET),
		.INC_EQ1(		INC_EQ1),
		.INC_IN(		INC_IN),
		.INC_OUT(		INC_OUT)
	);

	always @(posedge sys_clk) begin
		INC_IN <= INC_OUT;
	end

endmodule