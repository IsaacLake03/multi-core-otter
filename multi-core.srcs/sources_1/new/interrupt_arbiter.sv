`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Module Name: interrupt_arbiter
//////////////////////////////////////////////////////////////////////////////////
module interrupt_arbiter(
    input  logic [1:0]   c0_intr_out,
    input  logic [1:0]   c1_intr_out,
    input  logic [1:0]   c2_intr_out,
    input  logic [1:0]   c3_intr_out,
    input  logic [31:0]  c0_intr_addr_out,
    input  logic [31:0]  c1_intr_addr_out,
    input  logic [31:0]  c2_intr_addr_out,
    input  logic [31:0]  c3_intr_addr_out,
    input  logic         c0_sleeping,
    input  logic         c1_sleeping,
    input  logic         c2_sleeping,
    input  logic         c3_sleeping,

    output logic [1:0]   c0_intr_in,
    output logic [1:0]   c1_intr_in,
    output logic [1:0]   c2_intr_in,
    output logic [1:0]   c3_intr_in,
    output logic [31:0]  c0_intr_addr_in,
    output logic [31:0]  c1_intr_addr_in,
    output logic [31:0]  c2_intr_addr_in,
    output logic [31:0]  c3_intr_addr_in
);

    //------------------PACK INPUTS----------------//
    logic [3:0][1:0]  req;
    logic [3:0][31:0] req_addr;
    logic [3:0]       sleeping;
    assign req      = {c3_intr_out,      c2_intr_out,      c1_intr_out,      c0_intr_out};
    assign req_addr = {c3_intr_addr_out, c2_intr_addr_out, c1_intr_addr_out, c0_intr_addr_out};
    assign sleeping = {c3_sleeping,      c2_sleeping,      c1_sleeping,      c0_sleeping};

    //------------------PICK REQUESTER----------------//
    logic        req_valid;
    logic [1:0]  req_id;
    logic [31:0] wake_pc;
    always_comb begin
        req_valid = 1'b0;
        req_id    = 2'd0;
        wake_pc   = 32'h0;
        for (int i = 0; i < 4; i++) begin
            if (!req_valid && req[i] == 2'b01) begin
                req_valid = 1'b1;
                req_id    = i[1:0];
                wake_pc   = req_addr[i];
            end
        end
    end

    //------------------PICK TARGET----------------//
    logic       tgt_valid;
    logic [1:0] tgt_id;
    always_comb begin
        tgt_valid = 1'b0;
        tgt_id    = 2'd0;
        if (req_valid) begin
            for (int i = 0; i < 4; i++) begin
                if (!tgt_valid && sleeping[i] && (i[1:0] != req_id)) begin
                    tgt_valid = 1'b1;
                    tgt_id    = i[1:0];
                end
            end
        end
    end

    //------------------DRIVE OUTPUTS----------------//
    logic [3:0][1:0]  intr_in_p;
    logic [3:0][31:0] intr_addr_in_p;
    always_comb begin
        for (int i = 0; i < 4; i++) begin
            intr_in_p[i]      = 2'b00;
            intr_addr_in_p[i] = 32'h0;
        end
        if (tgt_valid) begin
            intr_in_p[tgt_id]      = 2'b01;
            intr_addr_in_p[tgt_id] = wake_pc;
        end
    end

    assign {c3_intr_in,      c2_intr_in,      c1_intr_in,      c0_intr_in}      = intr_in_p;
    assign {c3_intr_addr_in, c2_intr_addr_in, c1_intr_addr_in, c0_intr_addr_in} = intr_addr_in_p;

endmodule
