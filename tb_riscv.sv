`timescale 1ns/1ps
module tb_riscv;
    reg clk = 0, rst_n = 0;
    always #5 clk = ~clk;

    wire [31:0] iaddr, daddr, dwdata;
    wire dwe;
    reg [31:0] imem [0:63], dmem [0:63];

    riscv_core dut (.clk(clk), .rst_n(rst_n), .imem_addr(iaddr), .imem_rdata(imem[iaddr[7:2]]),
                    .dmem_addr(daddr), .dmem_wdata(dwdata), .dmem_we(dwe),
                    .dmem_rdata(dmem[daddr[7:2]]));

    always @(posedge clk) if (dwe) dmem[daddr[7:2]] <= dwdata;

    integer i, errors = 0;
    task check(input integer r, input [31:0] exp);
        if (dut.rf[r] !== exp) begin
            $display("FAIL x%0d = %0d, expected %0d", r, dut.rf[r], exp);
            errors++;
        end
    endtask

    initial begin
        for (i = 0; i < 64; i++) begin imem[i] = 32'h13; dmem[i] = 0; end
        imem[0]  = 32'h00500093; // addi x1,x0,5
        imem[1]  = 32'h00700113; // addi x2,x0,7
        imem[2]  = 32'h002081B3; // add  x3,x1,x2    (forwarding)
        imem[3]  = 32'h40118233; // sub  x4,x3,x1
        imem[4]  = 32'h00402023; // sw   x4,0(x0)
        imem[5]  = 32'h00002283; // lw   x5,0(x0)
        imem[6]  = 32'h00528333; // add  x6,x5,x5    (load-use stall)
        imem[7]  = 32'h00630463; // beq  x6,x6,+8    (taken)
        imem[8]  = 32'h06300393; // addi x7,x0,99    (flushed)
        imem[9]  = 32'h0080046F; // jal  x8,+8
        imem[10] = 32'h03700393; // addi x7,x0,55    (flushed)
        imem[11] = 32'h0020A4B3; // slt  x9,x1,x2
        imem[12] = 32'h0000006F; // jal  x0,0        (halt loop)

        #22 rst_n = 1;
        #600;
        check(3, 12); check(4, 7); check(5, 7); check(6, 14);
        check(7, 0);  check(8, 40); check(9, 1);
        if (dmem[0] !== 7) begin $display("FAIL dmem[0]"); errors++; end
        $display(errors == 0 ? "PASS" : "FAIL");
        $finish;
    end
endmodule
