module SPI_FIFO_Top (
input  logic       MAX10_CLK1_50,                    // 50MHz System Clock
// Terasic DE10-Lite Physical Inputs
input  logic [1:0] KEY,                               // KEY[0]: Reset | KEY[1]: Manual S_CLK
input  logic [9:0] SW,                                // SW[9]: Mode | SW[8]: Read | SW[7:5]: UI Select | SW[2:1]: SPI
// Physical Outputs
output logic [9:0] LEDR,                              // LEDR[7:0]: Read Data | LEDR[8]: Empty | LEDR[9]: Full
output logic [6:0] HEX5, HEX4, HEX3, HEX2, HEX1, HEX0 // 7-Segment Displays
);


// Clock Divider & Mechanical Debouncer 
logic [14:0] counter;
logic        clk_slow; // ~1kHz
logic [2:0]  key1_shift;
logic        key1_debounced;
logic        manual_sclk_pulse;

// 50MHz to ~1kHz Clock Divider
always_ff @(posedge MAX10_CLK1_50) begin
    if (~KEY[0]) begin // KEY[0] is active-low reset
        counter  <= 15'd0;
        clk_slow <= 1'b0;
    end else if (counter >= 15'd24999) begin
        counter  <= 15'd0;
        clk_slow <= ~clk_slow; 
    end else begin
        counter  <= counter + 1'd1;
    end
end

// Debouncer for KEY[1] (Manual SPI Clock) sampled at 1kHz
always_ff @(posedge clk_slow or negedge KEY[0]) begin
    if (~KEY[0]) begin
        key1_shift     <= 3'b111; 
        key1_debounced <= 1'b1;
    end else begin
        key1_shift <= {key1_shift[1:0], KEY[1]}; // KEY is active-low natively
        if (key1_shift == 3'b111)      
            key1_debounced <= 1'b1;
        else if (key1_shift == 3'b000) 
            key1_debounced <= 1'b0;
    end
end

logic human_spi_clk;
assign human_spi_clk = ~key1_debounced;


// SPI & Async FIFO Instantiations
logic       manual_ss_n, manual_mosi;
logic [7:0] spi_rx_byte;
logic       spi_rx_valid;

assign manual_ss_n = ~SW[2]; // Flip SW[2] UP to drive SS_N LOW (Active)
assign manual_mosi = SW[1];  // Data bit

SPI_Slave_Receiver SPI_CORE (
    .clk(MAX10_CLK1_50),       
    .rst_n(KEY[0]),            
    .S_CLK(human_spi_clk), 
    .SS_N(manual_ss_n),        
    .MOSI(manual_mosi),        
    .received_data(spi_rx_byte), 
    .data_valid(spi_rx_valid)
);

logic [7:0] fifo_read_data;
logic       fifo_empty, fifo_full, read_strobe;
logic [2:0] read_shift;


// Clear Edge Detector with Synchronous Reset
always_ff @(posedge MAX10_CLK1_50) begin
    if (synchronous_reset) begin
        read_shift <= 3'b000; // Force shift register to zero on reset
    end else begin
        read_shift <= {read_shift[1:0], SW[8]};
    end
end
assign read_strobe = (read_shift[2:1] == 2'b01);

// Async FIFO Instantiation
Async_FIFO #(.DATA_WIDTH(8), .ADDR_WIDTH(4)) CDC_FIFO (
    .clk_write(MAX10_CLK1_50),   
    .write_reset(synchronous_reset), 
    .write_inc(spi_rx_valid),    
    .write_data(spi_rx_byte), 
    .write_full(fifo_full),
    
    .clk_read(MAX10_CLK1_50), 
    .read_reset(synchronous_reset), 
    .read_inc(read_strobe), 
    .read_data(fifo_read_data), 
    .read_empty(fifo_empty)
);

// LEDs for raw hardware status
assign LEDR[7:0] = fifo_read_data; 
assign LEDR[8]   = fifo_empty;     
assign LEDR[9]   = fifo_full;      


// 3. 7-Segment Multiplexer UI
logic [7:0] SevSeg_Display [5:0];  
logic [2:0] Display_Select;
assign Display_Select = SW[7:5];

// Hex to ASCII converter function
function automatic logic [7:0] get_7SEG_value(input [3:0] value);
    if (value <= 4'h9)
        return 8'h30 + value; 
    else              
        return 8'h41 + (value - 4'hA); 
endfunction

always_comb begin
    SevSeg_Display = '{default: 8'h00}; // Default to Blank
    
    case (Display_Select)  
        3'b000 : begin 
            // MODE 0: ("IBRAHI")
            SevSeg_Display[5] = 8'h49; // I
            SevSeg_Display[4] = 8'h42; // B
            SevSeg_Display[3] = 8'h52; // R
            SevSeg_Display[2] = 8'h41; // A
            SevSeg_Display[1] = 8'h48; // H
            SevSeg_Display[0] = 8'h49; // I
        end
        3'b001 : begin 
            // MODE 1: ASCII Character Decode (The TSMC/MediaTek Easter Egg)
            SevSeg_Display[0] = fifo_read_data;
        end
        3'b010 : begin 
            // MODE 2: Raw Hex Value (e.g., "54" for 'T')
            SevSeg_Display[1] = get_7SEG_value(fifo_read_data[7:4]);
            SevSeg_Display[0] = get_7SEG_value(fifo_read_data[3:0]);
        end
        3'b011 : begin
            // MODE 3: FIFO Flags ("F" for Full, "E" for Empty)
            if (fifo_full)       
                SevSeg_Display[5] = 8'h46; // 'F'
            else if (fifo_empty) 
                SevSeg_Display[5] = 8'h45; // 'E'
        end
        default : ;
    endcase
end

logic rst_stage1, rst_stage2;
    
    always_ff @(posedge MAX10_CLK1_50 or negedge KEY[0]) begin
        if (~KEY[0]) begin
            rst_stage1 <= 1'b1; // Instantly assert reset when button is pressed
            rst_stage2 <= 1'b1;
        end else begin
            rst_stage1 <= 1'b0; // Deassert cleanly synchronized to the 50MHz clock
            rst_stage2 <= rst_stage1;
        end
    end

    logic synchronous_reset;
    assign synchronous_reset = rst_stage2; // Safe, active-high synchronized reset


// ASCII Decoders
ASCII27Seg SEG_5 (.AsciiCode(SevSeg_Display[5]), .HexSeg(HEX5));
ASCII27Seg SEG_4 (.AsciiCode(SevSeg_Display[4]), .HexSeg(HEX4));
ASCII27Seg SEG_3 (.AsciiCode(SevSeg_Display[3]), .HexSeg(HEX3));
ASCII27Seg SEG_2 (.AsciiCode(SevSeg_Display[2]), .HexSeg(HEX2));
ASCII27Seg SEG_1 (.AsciiCode(SevSeg_Display[1]), .HexSeg(HEX1));
ASCII27Seg SEG_0 (.AsciiCode(SevSeg_Display[0]), .HexSeg(HEX0));

endmodule