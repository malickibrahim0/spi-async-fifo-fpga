module Async_FIFO #(
parameter DATA_WIDTH = 8,
parameter ADDR_WIDTH = 4  // FIFO Depth = 2^ADDR_WIDTH (16 entries)
)(
// Write Domain
input  logic clk_write, write_reset, write_inc, 
input  logic [DATA_WIDTH-1:0] write_data, 
output logic write_full,

// Read Domain
input  logic clk_read, read_reset, read_inc,
output logic [DATA_WIDTH-1:0] read_data,
output logic read_empty
);

// FIFO storage (Dual-port Memory Array)
logic [DATA_WIDTH-1:0] fifo_mem [0:(1<<ADDR_WIDTH)-1]; 

// Write and Read Pointers
logic [ADDR_WIDTH:0] write_ptr_bin, write_ptr_gray;
logic [ADDR_WIDTH:0] read_ptr_bin, read_ptr_gray;

// Next-State Wires
logic [ADDR_WIDTH:0] write_ptr_bin_next, write_ptr_gray_next;
logic [ADDR_WIDTH:0] read_ptr_bin_next, read_ptr_gray_next;
logic write_full_next, read_empty_next;

// Synchronous Registers 
logic [ADDR_WIDTH:0] sync_read_ptr_1, sync_read_ptr_2;       // Holds read pointer in write clock domain
logic [ADDR_WIDTH:0] sync_write_ptr_1, sync_write_ptr_2;     // Holds write pointer in read clock domain


// WRITE DOMAIN LOGIC (clk_write)

// Next State Pointer Math
assign write_ptr_bin_next  = write_ptr_bin + (write_inc & ~write_full);
assign write_ptr_gray_next = write_ptr_bin_next ^ (write_ptr_bin_next >> 1);

// Core Write Pointer, Memory, & Flag Logic
always_ff @(posedge clk_write or posedge write_reset) begin
    if (write_reset) begin
        write_ptr_bin  <= '0;
        write_ptr_gray <= '0;
        write_full     <= 1'b0; 
    end else begin
        write_ptr_bin  <= write_ptr_bin_next;
        write_ptr_gray <= write_ptr_gray_next;
        write_full     <= write_full_next;        // Update full flag on clock edge
        
        if (write_inc && !write_full) begin
            fifo_mem[write_ptr_bin[ADDR_WIDTH-1:0]] <= write_data;
        end
    end
end

// Synchronizers (Read Pointer -> Write Domain)
DReg #(.N(ADDR_WIDTH + 1)) read_sync_FF1 (
    .clk(clk_write), .reset(write_reset), .enable(1'b1), 
    .D(read_ptr_gray), .Q(sync_read_ptr_1)
);

DReg #(.N(ADDR_WIDTH + 1)) read_sync_FF2 (
    .clk(clk_write), .reset(write_reset), .enable(1'b1), 
    .D(sync_read_ptr_1), .Q(sync_read_ptr_2)
);

// Full Flag Next-State Logic
assign write_full_next = (write_ptr_gray_next == {~sync_read_ptr_2[ADDR_WIDTH:ADDR_WIDTH-1], 
                                                   sync_read_ptr_2[ADDR_WIDTH-2:0]});

// READ DOMAIN LOGIC (clk_read)

// Next State Pointer Math
assign read_ptr_bin_next  = read_ptr_bin + (read_inc & ~read_empty);
assign read_ptr_gray_next = read_ptr_bin_next ^ (read_ptr_bin_next >> 1);

// Core Read Pointer & Flag Logic
always_ff @(posedge clk_read or posedge read_reset) begin
    if (read_reset) begin
        read_ptr_bin  <= '0;
        read_ptr_gray <= '0;
        read_empty    <= 1'b1;
    end else begin
        read_ptr_bin  <= read_ptr_bin_next;
        read_ptr_gray <= read_ptr_gray_next;
        read_empty    <= read_empty_next;       // Update empty flag on clock edge
    end
end

// Asynchronous Read Output
assign read_data = fifo_mem[read_ptr_bin[ADDR_WIDTH-1:0]];

// Synchronizers (Write Pointer -> Read Domain)
DReg #(.N(ADDR_WIDTH + 1)) write_sync_FF1 (
    .clk(clk_read), .reset(read_reset), .enable(1'b1), 
    .D(write_ptr_gray), .Q(sync_write_ptr_1)
);

DReg #(.N(ADDR_WIDTH + 1)) write_sync_FF2 (
    .clk(clk_read), .reset(read_reset), .enable(1'b1), 
    .D(sync_write_ptr_1), .Q(sync_write_ptr_2)
);

// Empty Flag Next-State Logic
assign read_empty_next = (read_ptr_gray_next == sync_write_ptr_2);
endmodule

