`timescale 1ns/1ps

module Async_FIFO_tb();

// Parameters
parameter DATA_WIDTH = 8;
parameter ADDR_WIDTH = 4; // Depth = 16

// Write Domain Signals
logic clk_write;
logic write_reset;
logic write_inc;
logic [DATA_WIDTH-1:0] write_data;
logic write_full;

// Read Domain Signals
logic clk_read;
logic read_reset;
logic read_inc;
logic [DATA_WIDTH-1:0] read_data;
logic read_empty;

// Instantiate Async FIFO
Async_FIFO #(
    .DATA_WIDTH(DATA_WIDTH),
    .ADDR_WIDTH(ADDR_WIDTH)
) TEST (
    .clk_write(clk_write),
    .write_reset(write_reset),
    .write_inc(write_inc),
    .write_data(write_data),
    .write_full(write_full),
    .clk_read(clk_read),
    .read_reset(read_reset),
    .read_inc(read_inc),
    .read_data(read_data),
    .read_empty(read_empty)
);


// Asynchronous Clock Generation (Prime Ratios)
// Read Clock: 50 MHz (20ns period)
initial begin
    clk_read = 1'b0;
    forever #10 clk_read = ~clk_read; 
end

// Write Clock: ~37 MHz (27ns period) 
// Note: the write clock Drifts against the 50MHz clock
initial begin
    clk_write = 1'b0;
    forever #13.5 clk_write = ~clk_write; 
end


// Main Test Sequence

initial begin
    $display("==================================================");
    $display(" STARTING ASYNC FIFO CDC STRESS TEST");
    $display(" Write Clock: ~37MHz | Read Clock: 50MHz");
    $display("==================================================");

    // Initialize & Reset
    write_inc = 1'b0;
    write_data = '0;
    read_inc = 1'b0;
    write_reset = 1'b1;
    read_reset = 1'b1;
    #50;
    
    // Release resets asynchronously
    write_reset = 1'b0;  #15;
    read_reset =  1'b0;  #50;

    // Write Burst (Fill the FIFO completely)
    $display("\n--- 1: FILLING THE FIFO ---");
    @(posedge clk_write);
    // Write 16 entries to fill the FIFO (Depth = 16)
    for (int i = 0; i < 16; i++) begin
        write_inc = 1'b1    ;
        write_data = 8'hA0 + i; // Write A0, A1, A2...
        @(posedge clk_write);
        $display("[WRITE] Data: %h | Full: %b", write_data, write_full);
    end
    write_inc = 1'b0;
    
    // Wait a few cycles for the Gray pointers to cross domains
    #100;
    $display("-> FIFO Full Flag State: %b (Expected: 1)", write_full);

    // Read Burst (Empty the FIFO completely)
    $display("\n--- 2: EMPTYING THE FIFO ---");
    @(posedge clk_read);
    for (int i = 0; i < 16; i++) begin
        // Read the data currently sitting on the fall-through bus FIRST
        $display("[READ]  Data: %h | Empty: %b", read_data, read_empty);
        // Then tell the FIFO to advance to the next word
            read_inc = 1'b1;
            @(posedge clk_read);
    end
    read_inc = 1'b0;
    
    #100;
    $display("-> FIFO Empty Flag State: %b (Expected: 1)", read_empty);

    // Simultaneous Read and Write (The CDC Torture Test)
    $display("\n--- 3: Simultaneous READ/WRITE STRESS ---");
    
    // Fork allows two parallel threads to run simultaneously
    fork
        // Thread 1: Write fast
        begin
            for (int i = 0; i < 20; i++) begin
                @(posedge clk_write);
                if (!write_full) begin
                    write_inc = 1'b1;
                    write_data = 8'hC0 + i;
                    $display("[%0t] [STRESS WRITE] Pushed: %h", $time, write_data);
                end else begin
                    write_inc = 1'b0;
                end
            end
            write_inc = 1'b0;
        end
        
        // Thread 2: Read fast
        begin
            for (int j = 0; j < 20; j++) begin
                @(posedge clk_read);
                if (!read_empty) begin
                    read_inc = 1'b1;
                    $display("[%0t] [STRESS READ] Popped: %h", $time, read_data);
                end else begin
                    read_inc = 1'b0;
                end
            end
            read_inc = 1'b0;
        end
    join

    $display("\n==================================================");
    $display(" SIMULATION COMPLETE");
    $display("==================================================");
    $stop;
end

endmodule