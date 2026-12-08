package Ahci;

import Vector::*;
import RegIf::*;
import AhciRegs::*;

typedef struct {
  Bit#(1) reserved;
} AhciCfg;

interface AhciIfc#(numeric type aw, numeric type dw, numeric type words);
  interface RegIf#(aw, dw) regs;
  (* always_ready *) method Bool irq;
endinterface

module mkAhci#(AhciCfg cfg)(AhciIfc#(aw, dw, words))
    provisos (Mul#(TDiv#(dw, 8), 8, dw), Add#(_a, 8, aw), Add#(_w0, 32, dw), Add#(_w1, 8, dw));

  AhciRegsIfc#(aw, dw) r <- mkAhciRegs;

  Integer nWords = valueOf(words);
  Vector#(words, Reg#(Bit#(32))) disk <- replicateM(mkReg(0));
  Reg#(Bool)     aeR     <- mkReg(False);
  Reg#(Bool)     ieR     <- mkReg(False);
  Reg#(Bool)     irqR    <- mkReg(False);
  Reg#(Bit#(32)) rdataR  <- mkReg(0);

  rule drive_id;
    r.arch_id_in(32'h0600_0048);
    r.cap_in(fromInteger(nWords));
    r.version_in(32'h0001_0301);
    r.hba_cap_in(32'h8000_0000);
    r.vs_in(32'h0001_0301);
    r.p0_sig_in(32'h0000_0101);
    r.ghc_in({ pack(aeR), 29'h0, pack(ieR), 1'b0 });
    r.is_in(irqR ? 32'h1 : 32'h0);
    r.p0_ci_in(0);
    r.p0_rdata_in(rdataR);
  endrule

  interface RegIf regs;
    method ActionValue#(RegRsp#(dw)) access(RegReq#(aw, dw) req);
      Bit#(8) a = truncate(req.addr);
      if (req.write) begin
        Bit#(32) v = truncate(req.wdata);
        if (a == 8'h08 && v[0] == 1'b1) begin
          irqR <= False;
        end else if (a == 8'h04) begin
          if (v[0] == 1'b1) begin
            aeR <= False; ieR <= False; irqR <= False;
          end else begin
            aeR <= (v[31] == 1'b1);
            ieR <= (v[1] == 1'b1);
          end
        end else if (a == 8'h14 && v[0] == 1'b1 && aeR) begin
          Bit#(32) lba = r.p0_lba;
          case (r.p0_cmd_op_op)
            8'hEC: rdataR <= 32'h5852_444B;
            8'h35: if (lba < fromInteger(nWords)) disk[lba] <= r.p0_wdata;
            8'h25: rdataR <= (lba < fromInteger(nWords)) ? disk[lba] : 0;
            default: noAction;
          endcase
          irqR <= True;
        end
      end
      let rsp <- r.regs.access(req);
      return rsp;
    endmethod
  endinterface

  method Bool irq = irqR && ieR;
endmodule

endpackage
