`timescale 1ns/1ps

module SPI_FIFO_Top_tb();

// Top-Level Signals
logic       MAX10_CLK1_50;
logic [1:0] KEY;
logic [9:0] SW;
logic [9:0] LEDR;
logic [6:0] HEX5, HEX4, HEX3, HEX2, HEX1, HEX0;

// Instantiate the Physical Validation Wrapper
SPI_FIFO_Top TEST (
    .MAX10_CLK1_50(MAX10_CLK1_50),
    .KEY(KEY),
    .SW(SW),
    .LEDR(LEDR),
    .HEX5(HEX5), .HEX4(HEX4), .HEX3(HEX3), 
    .HEX2(HEX2), .HEX1(HEX1), .HEX0(HEX0)
);

// Clock Generation (50MHz)
initial begin
    MAX10_CLK1_50 = 1'b0;
    forever #10 MAX10_CLK1_50 = ~MAX10_CLK1_50; // 20ns period
end

// FIXED TASK: Matches the actual debouncer polarity
task press_manual_clock();
    begin
        KEY[1] = 1'b0; // Active-low press
        // FIXED: When pressed, key1_debounced goes to 1'b0
        wait(TEST.key1_debounced == 1'b0); 
        #500; 

        KEY[1] = 1'b1; // Release
        // FIXED: When released, key1_debounced returns to 1'b1
        wait(TEST.key1_debounced == 1'b1);
        #500;
    end
endtask

// Task: Simulate a master transmitting a full byte over SPI
task transmit_spi_byte(input [7:0] target_byte);
    begin
        $display("[%0t] [SPI MASTER] Commencing transmission of: %h", $time, target_byte);
        
        SW[2] = 1'b1; // Pull SS_N active (logic inverts this to 0)
        #1000;
        
        // Shift out 8 bits (MSB First)
        for (int i = 7; i >= 0; i--) begin
            SW[1] = target_byte[i]; // Set MOSI bit
            #500;
            press_manual_clock();   // Clock the bit in
            $display("      -> Shifted Bit [%0d]: %b", i, target_byte[i]);
        end
        
        SW[2] = 1'b0; // Release SS_N
        #1000;
    end
endtask

// Task: Trigger the Read Strobe
task trigger_fifo_read();
    begin
        $display("[%0t] [CPU CORE] Popping data from Async FIFO...", $time);
        SW[8] = 1'b1; // Flip read switch UP
        #500;
        SW[8] = 1'b0; // Flip read switch DOWN
        #500;
    end
endtask

// 3. Main Simulation Sequence
initial begin
    $display("==================================================");
    $display(" STARTING FULL-STACK PHYSICAL VALIDATION");
    $display("==================================================");

    // A. Initialization
    SW  = 10'b0;
    KEY = 2'b11; // Buttons not pressed
    
    // Assert Reset
    KEY[0] = 1'b0; 
    #100;
    KEY[0] = 1'b1;
    #1000;

    // B. Set UI to Hex Mode (SW[7:5] = 010)
    SW[7:5] = 3'b010;
    $display("[%0t] [UI] Switched to HEX Mode", $time);
    
    // C. Execute TSMC Easter Egg Test ('T' -> 0x54)
    $display("\n--- INITIATING TARGET TEST: TSMC (0x54) ---");
    transmit_spi_byte(8'h54);
    
    // D. Verify FIFO Full/Empty Flags
    #5000;
    $display("[%0t] [STATUS] FIFO Empty Flag: %b | Full Flag: %b", $time, LEDR[8], LEDR[9]);
    
    // E. Pop the FIFO
    trigger_fifo_read();
    #1000;
    
    $display("[%0t] [OUTPUT] LEDR Data: %h", $time, LEDR[7:0]);
    $display("[%0t] [OUTPUT] HEX Displays (Raw Code): %b %b", $time, HEX1, HEX0);

    // F. Switch UI to ASCII Decode Mode (SW[7:5] = 001)
    SW[7:5] = 3'b001;
    #1000;
    $display("[%0t] [UI] Switched to ASCII Decode Mode", $time);
    $display("[%0t] [OUTPUT] Target Display HEX0 (Raw Code): %b", $time, HEX0);

    $display("\n==================================================");
    $display(" SIMULATION COMPLETE");
    $display("==================================================");
    $stop;
end

endmodule