
`timescale 1ns / 1ps

module top (
	input sys_clk
);

`include "..\\Global.vh"

	typedef struct packed {
			reg   [ 7: 0]H;
			reg   [ 7: 0]L;
    } REGISTER;

	REGISTER AF;

	initial begin

		AF.L = 8'hCB;
		AF.H = 8'h11;


		#0 $display("A %h AH %h AL %h", AF, AF.H, AF.L);
	end

endmodule