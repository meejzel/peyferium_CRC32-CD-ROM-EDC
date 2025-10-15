/* verilator lint_off UNUSED      */
/* verilator lint_off UNDRIVEN    */
/* verilator lint_off MULTIDRIVEN */
/* verilator lint_off COMBDLY     */
`timescale 1ns/1ps

module gpioemu (
    input             n_reset,       // aktywny LOW reset
    input      [15:0] saddress,      // MMIO address
    input             srd,           // read strobe
    input             swr,           // write strobe
    input      [31:0] sdata_in,      // data from CPU
    output reg [31:0] sdata_out,     // data to CPU

    input      [31:0] gpio_in,       // GPIO inputs
    input             gpio_latch,    // latch GPIO
    output     [31:0] gpio_out,      // GPIO outputs
    output     [31:0] gpio_in_s_insp,// debug GPIO
    input             clk            // 1 kHz clock dla FSM
);

  // MMIO offsets
  localparam IN_ADDR     = 16'h0260;
  localparam STATE_ADDR  = 16'h0268;
  localparam RESULT_ADDR = 16'h0270;
  localparam CTRL_ADDR   = 16'h0278;

  // głębokość bufora 250 bajtów
  localparam DEPTH = 8'd250;

  // CRC-32/CD-ROM-EDC: POLY=0x8001801B
  // w trybie „odbitym”), INITVAL=0x00000000, XOROUT=0x00000000.
  localparam POLY    = 32'h8001801B;
  localparam INITVAL = 32'h00000000;
  localparam XOROUT  = 32'h00000000;

  // Pamięć i wskaźniki
  reg [7:0]  data_mem [0:DEPTH-1];  // tu trzymamy już odwrócone (reflect8) bajty
  reg [7:0]  write_ptr, read_ptr;

  // Rejestr CRC i flagi
  reg [31:0] crc_reg;
  reg        busy_flag, done_flag;

  // Stany FSM
  reg [1:0] fsm;
  localparam S_IDLE = 2'd0,
             S_BUSY = 2'd1,
             S_DONE = 2'd2;

  // FULL / EMPTY
  wire FULL  = (write_ptr == DEPTH);
  wire EMPTY = (write_ptr == 0);

  // GPIO
  reg [31:0] gpio_out_s, gpio_in_s;
  assign gpio_out       = gpio_out_s;
  assign gpio_in_s_insp = gpio_in_s;

  // Funkcja odbicia bitów
  function automatic [7:0] reflect8;
    input [7:0] x;
    integer i;
    reg [7:0] r;
    begin
      r = 8'b0;
      for (i = 0; i < 8; i = i + 1) begin
        if (x[i]) r[7 - i] = 1'b1;
      end
      reflect8 = r;
    end
  endfunction

  // Funkcja odbicia bitów w słowie 32-bit
  function automatic [31:0] reflect32;
    input [31:0] x;
    integer i;
    reg [31:0] r;
    begin
      r = 32'b0;
      for (i = 0; i < 32; i = i + 1) begin
        if (x[i]) r[31 - i] = 1'b1;
      end
      reflect32 = r;
    end
  endfunction

  // Asynchroniczny reset
  always @(negedge n_reset) begin
    write_ptr   <= 0;
    read_ptr    <= 0;
    crc_reg     <= INITVAL;
    busy_flag   <= 1'b0;
    done_flag   <= 1'b0;
    fsm         <= S_IDLE;
    sdata_out   <= 32'h0;
    gpio_out_s  <= 32'h0;
    gpio_in_s   <= 32'h0;
  end

  // Latch GPIO
  always @(posedge gpio_latch)
    gpio_in_s <= gpio_in;

  // Zapis CPU: IN i CTRL 
  always @(posedge swr) begin
    // 1) Zapis do IN_ADDR – tylko gdy IDLE lub DONE i jest miejsce w buforze
    if (saddress == IN_ADDR && (fsm == S_IDLE || fsm == S_DONE) && (write_ptr < DEPTH)) begin
      data_mem[write_ptr] <= reflect8(sdata_in[7:0]);  // od razu odbij bajt
      write_ptr           <= write_ptr + 1;
    end
    // 2) Obsługa CTRL
    else if (saddress == CTRL_ADDR) begin
      // CLR = bit[0]
      if (sdata_in[0]) begin
        write_ptr  <= 0;
        read_ptr   <= 0;
        crc_reg    <= INITVAL;
        busy_flag  <= 1'b0;
        done_flag  <= 1'b0;
        fsm        <= S_IDLE;
      end
      // SETPTR0 = bit[1]
      if (sdata_in[1]) begin
        read_ptr   <= 0;
        busy_flag  <= 1'b0;
        done_flag  <= 1'b0;
        fsm        <= S_IDLE;
      end
      // START = bit[2] – jeśli jest przynajmniej 1 bajt i nie jest busy
      if (sdata_in[2] && (write_ptr != 0) && !busy_flag) begin
        busy_flag  <= 1'b1;
        done_flag  <= 1'b0;
        read_ptr   <= 0;
        if (fsm == S_IDLE)
          crc_reg <= INITVAL;  // reset rejestru CRC, gdy IDLE
        fsm       <= S_BUSY;
      end
    end
  end

  // FSM: obliczenia MSB-first (ale dane w data_mem są już reflect8),
  // 8 cykli zegara na bajt.
  always @(posedge clk) begin
    if (fsm == S_BUSY) begin
      reg [31:0] c0, c1, c2, c3, c4, c5, c6, c7, c8;
      // c0: XOR aktualnego rejestru z następnym bajtem
      c0 = crc_reg ^ { data_mem[read_ptr], 24'h0 };
      c1 = (c0[31]) ? ((c0 << 1) ^ POLY) : (c0 << 1);
      c2 = (c1[31]) ? ((c1 << 1) ^ POLY) : (c1 << 1);
      c3 = (c2[31]) ? ((c2 << 1) ^ POLY) : (c2 << 1);
      c4 = (c3[31]) ? ((c3 << 1) ^ POLY) : (c3 << 1);
      c5 = (c4[31]) ? ((c4 << 1) ^ POLY) : (c4 << 1);
      c6 = (c5[31]) ? ((c5 << 1) ^ POLY) : (c5 << 1);
      c7 = (c6[31]) ? ((c6 << 1) ^ POLY) : (c6 << 1);
      c8 = (c7[31]) ? ((c7 << 1) ^ POLY) : (c7 << 1);

      // Jeśli to ostatni bajt (read_ptr+1 == write_ptr)
      if ((read_ptr + 1) == write_ptr) begin
        crc_reg   <= c8 ^ XOROUT;  // ostateczne CRC (MSB-first, bez odbicia)
        busy_flag <= 1'b0;
        done_flag <= 1'b1;
        fsm       <= S_DONE;
      end else begin
        crc_reg   <= c8;
        read_ptr  <= read_ptr + 1;
      end
    end
  end

  // Odczyt CPU: STATE i RESULT
  always @(posedge srd) begin
    case (saddress)
      STATE_ADDR: begin
        // (…, done, EMPTY, FULL, busy)
        sdata_out <= {28'd0, done_flag, EMPTY, FULL, busy_flag};
      end
      RESULT_ADDR: begin
        // Zwracamy reflect32(crc_reg), żeby bylo LSB-first
        sdata_out <= reflect32(crc_reg);
      end
      default: begin
        sdata_out <= 32'd0;
      end
    endcase
  end

endmodule
/* verilator lint_on COMBDLY     */
/* verilator lint_on MULTIDRIVEN */
/* verilator lint_on UNDRIVEN    */
/* verilator lint_on UNUSED      */
