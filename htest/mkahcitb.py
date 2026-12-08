"""AHCI behavioral testbench: HBA reset, IDENTIFY, PIO WRITE/READ, optional PxCLB/PRDT DMA, and IRQ."""
import json
import pathlib
import sys

out = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else ".").resolve()
out.mkdir(parents=True, exist_ok=True)
cfg = json.loads(sys.argv[2]) if len(sys.argv) > 2 else {}
label = cfg.get("label", "")
k = cfg.get("knobs") or {}
words = int(k.get("words", 16))
dma_en = bool(k.get("dma", False))

(out / f"Ahci{label}Tb.bsv").write_text(f'''package Ahci{label}Tb;

import ConfigReg::*;
import RegFile::*;
import RegIf::*;
import Ahci::*;

(* synthesize *)
module mkAhci{label}Tb(Empty);
  AhciIfc#(8, 32, {words}) dut <- mkAhci(AhciCfg {{ dma: {str(dma_en).title()} }});
  RegFile#(Bit#(7), Bit#(32)) ram <- mkRegFileFull();
  Reg#(Bit#(12)) step <- mkConfigReg(0);
  Reg#(Bool) bad <- mkReg(False);
  Reg#(Bool) irqObs <- mkConfigReg(False);

  rule obs_irq;
    irqObs <= dut.irq;
  endrule

  rule dma_ram;
    let req = dut.dma.req;
    Bit#(7) idx = truncate(req.addr >> 2);
    Bit#(32) old = ram.sub(idx);
    Bool doInit = (step >= 1 && step <= 5);
    Bit#(7) ia = idx;
    Bit#(32) iv = req.wdata;
    case (step)
      1: begin ia = 7'h0A; iv = 32'h0000_0040; end // CLB(0x20)[2] -> CTBA = 0x40
      2: begin ia = 7'h10; iv = 32'h0035_8027; end // CTBA CFIS WRITE (cmd=0x35)
      3: begin ia = 7'h11; iv = 32'd5; end          // CTBA LBA = 5
      4: begin ia = 7'h18; iv = 32'h0000_0100; end // PRDT DBA = 0x100
      5: begin ia = 7'h40; iv = 32'h444D_4131; end // DMA buffer word
    endcase
    if (doInit || (dut.dma.valid && req.write)) ram.upd(ia, iv);
    dut.dma.ready(!doInit && dut.dma.valid);
    dut.dma.resp(!doInit && dut.dma.valid, RegRsp {{ rdata: old, err: False }});
  endrule

  rule run;
    Bool failNow = False;
    case (step)
      8: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h04, write: True, wdata: 32'h8000_0002, wstrb: 4'hF }});
      end
      9: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h1C, write: True, wdata: 32'hEC, wstrb: 4'hF }});
      end
      10: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h14, write: True, wdata: 1, wstrb: 4'hF }});
      end
      13: begin
        let rsp <- dut.regs.access(RegReq {{ addr: 8'h24, write: False, wdata: 0, wstrb: 4'hF }});
        if (!irqObs || rsp.rdata != 32'h5852_444B) begin $display("FAIL id=%08h irq=%b", rsp.rdata, irqObs); failNow = True; end
      end
      14: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h08, write: True, wdata: 1, wstrb: 4'hF }});
      end
      15: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h18, write: True, wdata: 3, wstrb: 4'hF }});
      end
      16: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h20, write: True, wdata: 32'hA5A5_5A5A, wstrb: 4'hF }});
      end
      17: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h1C, write: True, wdata: 32'h35, wstrb: 4'hF }});
      end
      18: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h14, write: True, wdata: 1, wstrb: 4'hF }});
      end
      20: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h08, write: True, wdata: 1, wstrb: 4'hF }});
      end
      21: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h1C, write: True, wdata: 32'h25, wstrb: 4'hF }});
      end
      22: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h14, write: True, wdata: 1, wstrb: 4'hF }});
      end
      25: begin
        let rsp <- dut.regs.access(RegReq {{ addr: 8'h24, write: False, wdata: 0, wstrb: 4'hF }});
        if (!irqObs || rsp.rdata != 32'hA5A5_5A5A) begin $display("FAIL rd=%08h irq=%b", rsp.rdata, irqObs); failNow = True; end
      end
      26: begin
        if ({str(dma_en).title()}) begin
          let _ <- dut.regs.access(RegReq {{ addr: 8'h08, write: True, wdata: 1, wstrb: 4'hF }});
        end
      end
      27: begin
        if ({str(dma_en).title()}) begin
          let _ <- dut.regs.access(RegReq {{ addr: 8'h28, write: True, wdata: 32'h0000_0020, wstrb: 4'hF }}); // p0_clb = 0x20
        end
      end
      28: begin
        if ({str(dma_en).title()}) begin
          let _ <- dut.regs.access(RegReq {{ addr: 8'h14, write: True, wdata: 1, wstrb: 4'hF }}); // kick DMA via CLB=0x20
        end
      end
      40: begin
        if ({str(dma_en).title()}) begin
          let rcnt <- dut.regs.access(RegReq {{ addr: 8'h2C, write: False, wdata: 0, wstrb: 4'hF }});
          if (!irqObs || rcnt.rdata != 1) begin
            $display("FAIL ahci dma irq=%b cnt=%0d", irqObs, rcnt.rdata);
            failNow = True;
          end
        end
      end
      41: begin
        if ({str(dma_en).title()}) begin
          let _ <- dut.regs.access(RegReq {{ addr: 8'h08, write: True, wdata: 1, wstrb: 4'hF }});
        end
      end
      42: begin
        if ({str(dma_en).title()}) begin
          let _ <- dut.regs.access(RegReq {{ addr: 8'h28, write: True, wdata: 0, wstrb: 4'hF }}); // back to PIO
        end
      end
      43: begin
        if ({str(dma_en).title()}) begin
          let _ <- dut.regs.access(RegReq {{ addr: 8'h18, write: True, wdata: 32'd5, wstrb: 4'hF }});
        end
      end
      44: begin
        if ({str(dma_en).title()}) begin
          let _ <- dut.regs.access(RegReq {{ addr: 8'h1C, write: True, wdata: 32'h25, wstrb: 4'hF }}); // PIO read LBA 5
        end
      end
      45: begin
        if ({str(dma_en).title()}) begin
          let _ <- dut.regs.access(RegReq {{ addr: 8'h14, write: True, wdata: 1, wstrb: 4'hF }});
        end
      end
      48: begin
        if ({str(dma_en).title()}) begin
          let rdv <- dut.regs.access(RegReq {{ addr: 8'h24, write: False, wdata: 0, wstrb: 4'hF }});
          if (rdv.rdata != 32'h444D_4131) begin
            $display("FAIL ahci dma data=%08h", rdv.rdata);
            failNow = True;
          end
        end
      end
      default: if (step >= 52) begin
        if (bad || failNow) $finish(1);
        else begin $display("PASS ahci"); $finish(0); end
      end
    endcase
    if (failNow) bad <= True;
    step <= step + 1;
  endrule
endmodule

endpackage
''', encoding="utf-8")
