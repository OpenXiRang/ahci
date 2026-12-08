"""AHCI behavioral testbench: HBA reset, IDENTIFY, WRITE/READ round-trip, and IRQ."""
import pathlib
import sys

out = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else ".")
out.mkdir(parents=True, exist_ok=True)

(out / "AhciTb.bsv").write_text('''package AhciTb;

import RegIf::*;
import Ahci::*;

(* synthesize *)
module mkAhciTb(Empty);
  AhciIfc#(8, 32, 16) dut <- mkAhci(AhciCfg { reserved: 0 });
  Reg#(Bit#(8)) step <- mkReg(0);
  Reg#(Bool) bad <- mkReg(False);

  rule run;
    case (step)
      0: noAction;
      1: begin
        let _ <- dut.regs.access(RegReq { addr: 8'h04, write: True, wdata: 32'h8000_0002, wstrb: 4'hF });
      end
      2: begin
        let _ <- dut.regs.access(RegReq { addr: 8'h1C, write: True, wdata: 32'hEC, wstrb: 4'hF });
      end
      3: begin
        let _ <- dut.regs.access(RegReq { addr: 8'h14, write: True, wdata: 1, wstrb: 4'hF });
      end
      5: begin
        let rsp <- dut.regs.access(RegReq { addr: 8'h24, write: False, wdata: 0, wstrb: 4'hF });
        if (!dut.irq || rsp.rdata != 32'h5852_444B) begin $display("FAIL id=%08h irq=%b", rsp.rdata, dut.irq); bad <= True; end
        let _ <- dut.regs.access(RegReq { addr: 8'h08, write: True, wdata: 1, wstrb: 4'hF });
      end
      6: begin
        let _ <- dut.regs.access(RegReq { addr: 8'h18, write: True, wdata: 3, wstrb: 4'hF });
      end
      7: begin
        let _ <- dut.regs.access(RegReq { addr: 8'h20, write: True, wdata: 32'hA5A5_5A5A, wstrb: 4'hF });
      end
      8: begin
        let _ <- dut.regs.access(RegReq { addr: 8'h1C, write: True, wdata: 32'h35, wstrb: 4'hF });
      end
      9: begin
        let _ <- dut.regs.access(RegReq { addr: 8'h14, write: True, wdata: 1, wstrb: 4'hF });
      end
      10: begin
        let _ <- dut.regs.access(RegReq { addr: 8'h08, write: True, wdata: 1, wstrb: 4'hF });
      end
      11: begin
        let _ <- dut.regs.access(RegReq { addr: 8'h1C, write: True, wdata: 32'h25, wstrb: 4'hF });
      end
      12: begin
        let _ <- dut.regs.access(RegReq { addr: 8'h14, write: True, wdata: 1, wstrb: 4'hF });
      end
      14: begin
        let rsp <- dut.regs.access(RegReq { addr: 8'h24, write: False, wdata: 0, wstrb: 4'hF });
        if (!dut.irq || rsp.rdata != 32'hA5A5_5A5A) begin $display("FAIL rd=%08h irq=%b", rsp.rdata, dut.irq); bad <= True; end
      end
      default: if (step >= 15) begin
        if (bad) $finish(1);
        else begin $display("PASS AhciTb"); $finish(0); end
      end
    endcase
    step <= step + 1;
  endrule
endmodule

endpackage
''', encoding="utf-8")
