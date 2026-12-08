# ahci

SATA AHCI 1.3.1 HBA (`ich9-ahci` / gem5) with GHC reset/enable, Port 0 FIS command issue (IDENTIFY/READ/WRITE), sector store, and IRQ.

## Registers

| Offset | Name | Description |
| :---: | :---: | :---: |
| 0x00 | `cap` | HBA capabilities (`0x00000000` + port count) |
| 0x04 | `ghc` | Global HBA control (`AE` bit31, `IE` bit1, `HR` bit0) |
| 0x08 | `is` | Interrupt status (W1C) |
| 0x0C | `vs` | AHCI version (`0x00010301`) |
| 0x10..0x24 | `p0_*` | Port 0 status, signature (`0x00000101`), `ci`, LBA, `cmd_op`, `data` |

