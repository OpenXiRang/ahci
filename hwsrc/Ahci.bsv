package Ahci;

import Vector::*;
import ConfigReg::*;
import RegIf::*;
import AhciRegs::*;

typedef struct {
  Bool dma;
} AhciCfg;

interface AhciIfc#(numeric type aw, numeric type dw, numeric type words);
  interface RegIf#(aw, dw)      regs;
  interface RegManager#(32, 32) dma;
  (* always_ready *) method Bool irq;
endinterface

typedef enum { AIdle, ARdCtba, ARdFisCmd, ARdFisLba, ARdPrdt, ADataXfer } ADmaSt deriving (Bits, Eq);

module mkAhci#(AhciCfg cfg)(AhciIfc#(aw, dw, words))
    provisos (Mul#(TDiv#(dw, 8), 8, dw), Add#(_a, 8, aw), Add#(_w0, 32, dw), Add#(_w1, 8, dw));

  AhciRegsIfc#(aw, dw) r <- mkAhciRegs(AhciRegsCfg { dma: cfg.dma });

  Integer nWords = valueOf(words);
  Vector#(words, Reg#(Bit#(32))) disk <- replicateM(mkConfigReg(0));
  Reg#(Bool)     aeR        <- mkConfigReg(False);
  Reg#(Bool)     ieR        <- mkConfigReg(False);
  Reg#(Bool)     irqR       <- mkConfigReg(False);
  Reg#(Bit#(32)) rdataR     <- mkConfigReg(0);
  Reg#(Bit#(32)) dmaCntR    <- mkConfigReg(0);
  Reg#(Bool)     setIrqP[2] <- mkCReg(2, False);
  Reg#(Bool)     clrIrqP[2] <- mkCReg(2, False);

  Wire#(Bool)            dmaRdy  <- mkDWire(False);
  Wire#(Bool)            dmaRspV <- mkDWire(False);
  Wire#(RegRsp#(32))     dmaRspX <- mkDWire(unpack(0));
  Reg#(ADmaSt)           dmaSt   <- mkConfigReg(AIdle);
  Reg#(Bool)             dmaBusy <- mkConfigReg(False);
  Reg#(Bool)             dmaSent <- mkConfigReg(False);
  Reg#(RegReq#(32, 32))  dmaReq  <- mkConfigReg(unpack(0));
  Reg#(Bool)             kickP[2] <- mkCReg(2, False);
  Reg#(Bit#(32))         dCtba   <- mkConfigReg(0);
  Reg#(Bit#(8))          dCmd    <- mkConfigReg(0);
  Reg#(Bit#(32))         dLba    <- mkConfigReg(0);
  Reg#(Bit#(32))         dDba    <- mkConfigReg(0);

  Reg#(Bool)     pioCmdP[2] <- mkCReg(2, False);
  Reg#(Bit#(8))  pioOpR[2]  <- mkCReg(2, 0);
  Reg#(Bit#(32)) pioLbaR[2] <- mkCReg(2, 0);
  Reg#(Bit#(32)) pioDatR[2] <- mkCReg(2, 0);

  (* no_implicit_conditions, fire_when_enabled *)
  rule drive_vol;
    r.hba_cap_in(32'h8000_0000);
    r.vs_in(32'h0001_0301);
    r.p0_sig_in(32'h0000_0101);
    r.p0_rdata_in(rdataR);
    r.p0_dma_cnt_in(cfg.dma ? dmaCntR : 0);
  endrule

  rule drive_hw_rw;
    r.ghc_in({ pack(aeR), 29'h0, pack(ieR), 1'b0 });
    r.is_in(irqR ? 32'h1 : 32'h0);
    r.p0_ci_in(dmaSt == AIdle ? 0 : 1);
  endrule

  rule drive_const;
    Bit#(16) nw16 = fromInteger(nWords);
    r.arch_id_in(32'h0600_0048);
    r.cap_in({ 15'b0, pack(cfg.dma), nw16 });
    r.version_in(32'h0001_0301);
  endrule

  rule step_disk;
    Bool nxIrq = irqR;
    if (clrIrqP[0]) begin clrIrqP[0] <= False; nxIrq = False; end
    if (setIrqP[0]) begin setIrqP[0] <= False; nxIrq = True; end

    if (pioCmdP[0]) begin
      pioCmdP[0] <= False;
      case (pioOpR[0])
        8'hEC: rdataR <= 32'h5852_444B;
        8'h35: if (pioLbaR[0] < fromInteger(nWords)) disk[pioLbaR[0]] <= pioDatR[0];
        8'h25: rdataR <= (pioLbaR[0] < fromInteger(nWords)) ? disk[pioLbaR[0]] : 0;
        default: noAction;
      endcase
      nxIrq = True;
    end else if (cfg.dma) begin
      if (!aeR && !dmaBusy) begin
        dmaSt <= AIdle;
      end else if (!dmaBusy) begin
        case (dmaSt)
          AIdle: if (kickP[0]) begin
            kickP[0] <= False;
            dmaReq  <= RegReq { addr: r.p0_clb + 8, write: False, wdata: 0, wstrb: 4'hF };
            dmaBusy <= True;
            dmaSent <= False;
            dmaSt   <= ARdCtba;
          end
          ARdFisCmd: begin
            dmaReq  <= RegReq { addr: dCtba, write: False, wdata: 0, wstrb: 4'hF };
            dmaBusy <= True;
            dmaSent <= False;
          end
          ARdFisLba: begin
            dmaReq  <= RegReq { addr: dCtba + 4, write: False, wdata: 0, wstrb: 4'hF };
            dmaBusy <= True;
            dmaSent <= False;
          end
          ARdPrdt: begin
            dmaReq  <= RegReq { addr: dCtba + 32, write: False, wdata: 0, wstrb: 4'hF };
            dmaBusy <= True;
            dmaSent <= False;
          end
          ADataXfer: begin
            if (dCmd == 8'h35) begin
              dmaReq  <= RegReq { addr: dDba, write: False, wdata: 0, wstrb: 4'hF };
              dmaBusy <= True;
              dmaSent <= False;
            end else begin
              Bit#(32) rv = (dCmd == 8'hEC) ? 32'h5852_444B : ((dLba < fromInteger(nWords)) ? disk[dLba] : 0);
              rdataR  <= rv;
              dmaReq  <= RegReq { addr: dDba, write: True, wdata: rv, wstrb: 4'hF };
              dmaBusy <= True;
              dmaSent <= False;
            end
          end
          default: noAction;
        endcase
      end else if (dmaRspV) begin
        dmaBusy <= False;
        dmaSent <= False;
        case (dmaSt)
          ARdCtba:   begin dCtba <= dmaRspX.rdata; dmaSt <= ARdFisCmd; end
          ARdFisCmd: begin dCmd <= dmaRspX.rdata[23:16]; dmaSt <= ARdFisLba; end
          ARdFisLba: begin dLba <= zeroExtend(dmaRspX.rdata[23:0]); dmaSt <= ARdPrdt; end
          ARdPrdt:   begin dDba <= dmaRspX.rdata; dmaSt <= ADataXfer; end
          ADataXfer: begin
            if (dCmd == 8'h35 && dLba < fromInteger(nWords)) disk[dLba] <= dmaRspX.rdata;
            dmaCntR <= dmaCntR + 1;
            nxIrq   = True;
            dmaSt   <= AIdle;
          end
          default: dmaSt <= AIdle;
        endcase
      end else if (!dmaSent && dmaRdy) begin
        dmaSent <= True;
      end
    end

    irqR <= nxIrq;
  endrule

  interface RegIf regs;
    method ActionValue#(RegRsp#(dw)) access(RegReq#(aw, dw) req);
      Bit#(8) a = truncate(req.addr);
      if (req.write) begin
        Bit#(32) v = truncate(req.wdata);
        if (a == 8'h08 && v[0] == 1'b1) begin
          clrIrqP[1] <= True;
        end else if (a == 8'h04) begin
          if (v[0] == 1'b1) begin
            aeR <= False; ieR <= False; clrIrqP[1] <= True;
          end else begin
            aeR <= (v[31] == 1'b1);
            ieR <= (v[1] == 1'b1);
          end
        end else if (a == 8'h14 && v[0] == 1'b1 && aeR) begin
          if (cfg.dma && r.p0_clb != 0) begin
            kickP[1] <= True;
          end else begin
            pioCmdP[1] <= True;
            pioOpR[1]  <= r.p0_cmd_op_op;
            pioLbaR[1] <= r.p0_lba;
            pioDatR[1] <= r.p0_wdata;
          end
        end
      end
      let rsp <- r.regs.access(req);
      return rsp;
    endmethod
  endinterface

  interface RegManager dma;
    method Bool valid = cfg.dma && dmaBusy && !dmaSent;
    method RegReq#(32, 32) req = dmaReq;
    method Action ready(Bool v); dmaRdy._write(v); endmethod
    method Action resp(Bool v, RegRsp#(32) x);
      dmaRspV._write(v);
      dmaRspX._write(x);
    endmethod
  endinterface

  method Bool irq = irqR && ieR;
endmodule

endpackage
