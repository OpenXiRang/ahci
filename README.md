# ahci

SATA AHCI 1.3.1 Host Bus Adapter IP (`RegIf` APB4 slave + optional `RegManager` PxCLB DMA).

## Features

- Baseline (`dma: false`): PIO ATA commands (`0xEC` IDENTIFY, `0x25` READ, `0x35` WRITE), `GHC` reset, and W1C `IS` IRQ.
- Optional Port 0 DMA (`dma: true`): `RegManager#(32,32)` fetches Command Header from `p0_clb`, Command Table H2D FIS (`cmd`, `lba`), and PRDT `DBA` buffer for zero-copy SATA DMA + completion counter (`p0_dma_cnt`).
