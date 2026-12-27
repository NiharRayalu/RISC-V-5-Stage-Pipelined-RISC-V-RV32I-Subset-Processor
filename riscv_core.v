// 5-stage pipelined RV32I subset:
// add sub slt xor or and addi slti xori ori andi lw sw beq bne jal lui
module riscv_core (
    input             clk, rst_n,
    output     [31:0] imem_addr,
    input      [31:0] imem_rdata,
    output     [31:0] dmem_addr, dmem_wdata,
    output            dmem_we,
    input      [31:0] dmem_rdata
);
    reg [31:0] pc;
    reg [31:0] rf [0:31];
    // IF/ID
    reg [31:0] d_pc, d_ins;
    // ID/EX
    reg [31:0] e_pc, e_a, e_b, e_imm;
    reg [4:0]  e_rs1, e_rs2, e_rd;
    reg [2:0]  e_f3;
    reg        e_regwe, e_memwe, e_load, e_br, e_jal, e_lui, e_useimm, e_sub;
    // EX/MEM
    reg [31:0] m_res, m_sdata;
    reg [4:0]  m_rd;
    reg        m_regwe, m_memwe, m_load;
    // MEM/WB
    reg [31:0] w_val;
    reg [4:0]  w_rd;
    reg        w_regwe;

    // ---------------- Decode ----------------
    wire [6:0] op  = d_ins[6:0];
    wire [2:0] f3  = d_ins[14:12];
    wire [4:0] rs1 = d_ins[19:15], rs2 = d_ins[24:20], rd = d_ins[11:7];

    wire is_r = (op == 7'b0110011), is_i   = (op == 7'b0010011);
    wire is_l = (op == 7'b0000011), is_s   = (op == 7'b0100011);
    wire is_b = (op == 7'b1100011), is_jal = (op == 7'b1101111);
    wire is_lui = (op == 7'b0110111);
    wire alu_ok = (f3 != 3'b001) && (f3 != 3'b011) && (f3 != 3'b101);

    wire [31:0] imm =
        is_s   ? {{20{d_ins[31]}}, d_ins[31:25], d_ins[11:7]} :
        is_b   ? {{19{d_ins[31]}}, d_ins[31], d_ins[7], d_ins[30:25], d_ins[11:8], 1'b0} :
        is_jal ? {{11{d_ins[31]}}, d_ins[31], d_ins[19:12], d_ins[20], d_ins[30:21], 1'b0} :
        is_lui ? {d_ins[31:12], 12'b0} :
                 {{20{d_ins[31]}}, d_ins[31:20]};

    // register read with write-back bypass
    wire [31:0] ra = (rs1 == 0) ? 32'd0 : (w_regwe && w_rd == rs1) ? w_val : rf[rs1];
    wire [31:0] rb = (rs2 == 0) ? 32'd0 : (w_regwe && w_rd == rs2) ? w_val : rf[rs2];

    // ---------------- Hazards ----------------
    wire stall = e_load && e_rd != 0 && (e_rd == rs1 || e_rd == rs2);

    // ---------------- Execute ----------------
    wire [31:0] fa = (m_regwe && m_rd != 0 && m_rd == e_rs1) ? m_res :
                     (w_regwe && w_rd != 0 && w_rd == e_rs1) ? w_val : e_a;
    wire [31:0] fb = (m_regwe && m_rd != 0 && m_rd == e_rs2) ? m_res :
                     (w_regwe && w_rd != 0 && w_rd == e_rs2) ? w_val : e_b;
    wire [31:0] src2 = e_useimm ? e_imm : fb;

    reg [31:0] alu;
    always @(*)
        case (e_f3)
            3'b010:  alu = {31'b0, $signed(fa) < $signed(src2)};
            3'b100:  alu = fa ^ src2;
            3'b110:  alu = fa | src2;
            3'b111:  alu = fa & src2;
            default: alu = e_sub ? fa - src2 : fa + src2;
        endcase

    wire [31:0] ex_res = e_jal ? e_pc + 4 : e_lui ? e_imm : alu;
    // e_f3[0]: 0 = beq, 1 = bne
    wire taken = e_jal || (e_br && ((fa == fb) ^ e_f3[0]));
    wire [31:0] target = e_pc + e_imm;

    assign imem_addr  = pc;
    assign dmem_addr  = m_res;
    assign dmem_wdata = m_sdata;
    assign dmem_we    = m_memwe;

    integer i;
    always @(posedge clk or negedge rst_n)
        if (!rst_n) begin
            pc <= 0; d_pc <= 0; d_ins <= 32'h13;
            {e_regwe, e_memwe, e_load, e_br, e_jal, e_lui, e_useimm, e_sub} <= 0;
            {e_pc, e_a, e_b, e_imm, e_rs1, e_rs2, e_rd, e_f3} <= 0;
            {m_res, m_sdata, m_rd, m_regwe, m_memwe, m_load} <= 0;
            {w_val, w_rd, w_regwe} <= 0;
            for (i = 0; i < 32; i = i + 1) rf[i] <= 0;
        end else begin
            // IF
            if (taken) begin
                pc <= target; d_ins <= 32'h13;          // flush
            end else if (!stall) begin
                pc <= pc + 4; d_pc <= pc; d_ins <= imem_rdata;
            end
            // ID -> EX
            if (taken || stall) begin                   // bubble
                {e_regwe, e_memwe, e_load, e_br, e_jal} <= 0;
                e_rd <= 0;
            end else begin
                e_pc <= d_pc; e_a <= ra; e_b <= rb; e_imm <= imm;
                e_rs1 <= rs1; e_rs2 <= rs2; e_rd <= rd;
                e_f3 <= (is_l || is_s) ? 3'b000 : f3;
                e_regwe  <= ((is_r || is_i) && alu_ok) || is_l || is_jal || is_lui;
                e_memwe  <= is_s;  e_load <= is_l;  e_br <= is_b;
                e_jal    <= is_jal; e_lui <= is_lui;
                e_useimm <= is_i || is_l || is_s;
                e_sub    <= is_r && f3 == 3'b000 && d_ins[30];
            end
            // EX -> MEM
            m_res <= ex_res; m_sdata <= fb; m_rd <= e_rd;
            m_regwe <= e_regwe; m_memwe <= e_memwe; m_load <= e_load;
            // MEM -> WB
            w_val <= m_load ? dmem_rdata : m_res; w_rd <= m_rd; w_regwe <= m_regwe;
            // WB
            if (w_regwe && w_rd != 0) rf[w_rd] <= w_val;
        end
endmodule
