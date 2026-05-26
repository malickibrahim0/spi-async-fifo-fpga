# SPI Slave Receiver with Async FIFO (FPGA, SystemVerilog)

An SPI-slave receiver feeding an asynchronous (dual-clock) FIFO with
Gray-coded pointers, built in SystemVerilog for the Terasic DE10-Lite
(Intel MAX 10 10M50DAF484C7G). The top level turns the DE10-Lite into a
self-contained SPI bring-up rig: switches drive `MOSI` / `SS_N`, a
debounced push-button generates `S_CLK`, the FIFO buffers each received
byte, and on-board LEDs and 7-segment displays show the captured data,
empty / full flags, and a decoded ASCII view of the head of the FIFO.

## What this project demonstrates

- **SPI protocol implementation** &mdash; an SPI Mode 0 slave receiver
  with 3-stage synchronizers for `S_CLK`, `SS_N`, `MOSI`, a rising-edge
  detector for sampling, an 8-bit shift register, and a single-cycle
  `data_valid` strobe per byte.
- **Clock-domain crossing (the real lesson)** &mdash; an `Async_FIFO`
  parameterized on `DATA_WIDTH` and `ADDR_WIDTH`, with:
  - separate read and write pointers in **Gray code** so only one bit
    toggles per increment,
  - **double-flop synchronizers** carrying each pointer to the opposite
    clock domain,
  - full / empty flags computed against the synchronized opposite pointer
    on each clock,
  - guarded write / read so writes when `full` and reads when `empty` are
    silently dropped.
- **Real-world board bring-up plumbing** &mdash; a `clk_slow` divider
  (50 MHz &rarr; ~1 kHz), a 3-tap shift-register debouncer for the manual
  SPI clock key, and a two-stage asynchronous-assert / synchronous-deassert
  reset chain.
- **User interface on the DE10-Lite**:

  | Control       | Function                                          |
  |---------------|---------------------------------------------------|
  | `KEY[0]`      | Reset (active-low)                                |
  | `KEY[1]`      | Manual SPI clock (debounced &amp; edge-detected)  |
  | `SW[1]`       | `MOSI` data bit                                   |
  | `SW[2]`       | `SS_N` (flip up = active-low asserted)            |
  | `SW[8]`       | FIFO read strobe (rising edge advances read ptr)  |
  | `SW[7:5]`     | Display-mode select                               |
  | `LEDR[7:0]`   | Current FIFO read data                            |
  | `LEDR[8]`     | FIFO empty                                        |
  | `LEDR[9]`     | FIFO full                                         |
  | `HEX5..HEX0`  | Display modes: `IBRAHI`, ASCII char, hex byte, F/E flags |

## Architecture

```
   SW[1]  -->|MOSI |              clk_write = clk_read = 50 MHz
   SW[2]  -->|SS_N |   +------------------+              +-----------------+
   KEY[1] -->|S_CLK|-->|  SPI_Slave_Recv  |--rx_byte---->|                 |
                       |  (3-stage CDC,   |--data_valid->|   Async_FIFO    |--read_data--> HEX / LEDR
                       |   8-bit shift)   |              |  (Gray ptrs +   |
                       +------------------+              |   2x DFF sync)  |
                                                         +-----------------+
                                                              ^   ^
                                                  SW[8] edge  |   |  empty / full
                                                              +   +--> LEDR[8:9]
```

## Files

```
rtl/
  SPI.sv             SPI_Slave_Receiver (+ stub for a future SPI_Master)
  Async_FIFO.sv      Dual-clock FIFO with Gray-code pointers & 2-DFF sync
  SPI_FIFO_Top.sv    DE10-Lite top: clk divider, debounce, displays
tb/
  Async_FIFO_tb.sv   Async FIFO stand-alone testbench
  SPI_FIFO_Top_tb.sv System-level testbench (SPI in + FIFO read out)
quartus/
  SPI_FIFO_Top.qpf   Quartus project (target 10M50DAF484C7G)
  SPI_FIFO_Top.qsf   Pin assignments & file list
```

## Simulating

```tcl
vlog rtl/*.sv tb/*.sv
vsim -c -do "run -all; quit" work.SPI_FIFO_Top_tb
```

Drives a sequence of bytes over the SPI lines, expects them to land in
the FIFO in order, then reads them out and checks for `empty` /
underflow behavior.

## Building for DE10-Lite

Open `quartus/SPI_FIFO_Top.qpf`, set `SPI_FIFO_Top` as the top-level
entity, compile, and program the generated `.sof` to the board. With
the board running you can clock bytes in by hand: hold `SS_N` low
(`SW[2]` up), set `MOSI` (`SW[1]`), and tap `KEY[1]` eight times per
byte; LEDR / HEX update as bytes are committed to the FIFO.

## Notes

This is the same async-FIFO pattern (Gray-code pointers + double-flop
sync) commonly used in production designs that need to ferry data
between unrelated clock domains, written from scratch as a
parameterized module rather than reaching for a vendor IP block.
