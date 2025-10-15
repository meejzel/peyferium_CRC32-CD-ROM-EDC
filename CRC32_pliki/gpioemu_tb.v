/* verilator lint_off UNUSED UNDRIVEN MULTIDRIVEN COMBDLY */
`timescale 1ns/1ps

module gpioemu_tb;
  reg  clk = 0, n_reset, srd, swr;
  reg  [15:0] saddress;
  reg  [31:0] sdata_in;
  wire [31:0] sdata_out;
  reg  [31:0] gpio_in = 0;
  reg         gpio_latch = 0;
  wire [31:0] gpio_out, gpio_in_s_insp;

  localparam IN_ADDR     = 16'h0260;
  localparam STATE_ADDR  = 16'h0268;
  localparam RESULT_ADDR = 16'h0270;
  localparam CTRL_ADDR   = 16'h0278;

  always #10 clk = ~clk;

  task write_mmio(input [15:0] a, input [31:0] d);
  begin
    @(posedge clk);
      saddress = a;
      sdata_in = d;
      swr      = 1;
    @(posedge clk);
      swr      = 0;
    @(posedge clk);
    end
  endtask

  task read_mmio(input [15:0] a, output [31:0] d);
  begin
    @(posedge clk);
      saddress = a;
      srd      = 1;
    @(posedge clk);
      srd      = 0;
    @(posedge clk);
      d = sdata_out;
    end
  endtask

  integer i;
  reg [31:0] state, crc;

  localparam EXP1   = 32'h6EC2EDC4;
  localparam EXP2   = 32'h01093BD9;
  localparam EXP3   = 32'hD365D7A3;
  localparam EXP3b  = 32'hED12654D;
  localparam EXP4a  = 32'h913B39A3;
  localparam EXP5   = 32'hEEF8DDF7;
  localparam EXP6   = 32'h00000000;
  localparam EXP7   = 32'h642D3D4D;

  initial begin
    $dumpfile("gpioemu.vcd");
    $dumpvars(0, gpioemu_tb, gpioemu_tb.UUT);

    n_reset   = 1;
    srd       = 0;
    swr       = 0;
    saddress  = 16'h0000;
    sdata_in  = 0;
    #50 n_reset = 0; #20 n_reset = 1; #20;

    // TEST 1
    $display("\n--- TEST 1: \"123456789\" ---");
    write_mmio(IN_ADDR, "1"); write_mmio(IN_ADDR, "2"); write_mmio(IN_ADDR, "3");
    write_mmio(IN_ADDR, "4"); write_mmio(IN_ADDR, "5"); write_mmio(IN_ADDR, "6");
    write_mmio(IN_ADDR, "7"); write_mmio(IN_ADDR, "8"); write_mmio(IN_ADDR, "9");
    write_mmio(CTRL_ADDR, 32'h4);
    repeat (15) @(posedge clk);
    read_mmio(STATE_ADDR, state);
    read_mmio(RESULT_ADDR, crc);
    $display("STATE=0x%08h, CRC=0x%08h  (EXP=0x%08h)", state, crc, EXP1);
    if (crc !== EXP1) $fatal(1);

    // TEST 2
    $display("\n--- TEST 2: CLR + \"XYZ\" ---");
    write_mmio(CTRL_ADDR, 32'h1);
    write_mmio(IN_ADDR, "X"); write_mmio(IN_ADDR, "Y"); write_mmio(IN_ADDR, "Z");
    write_mmio(CTRL_ADDR, 32'h4);
    repeat (5) @(posedge clk);
    read_mmio(STATE_ADDR, state);
    read_mmio(RESULT_ADDR, crc);
    $display("STATE=0x%08h, CRC=0x%08h  (EXP=0x%08h)", state, crc, EXP2);
    if (crc !== EXP2) $fatal(1);

    // TEST 3
    $display("\n--- TEST 3: overflow 251 bajtow ---");
    write_mmio(CTRL_ADDR, 32'h1);
    for (i = 0; i < 251; i = i + 1)
      write_mmio(IN_ADDR, i[7:0]);
    write_mmio(CTRL_ADDR, 32'h4);
    repeat (300) @(posedge clk);
    read_mmio(STATE_ADDR, state);
    read_mmio(RESULT_ADDR, crc);
    $display("STATE=0x%08h, CRC=0x%08h  (EXP=0x%08h)", state, crc, EXP3);
    if (crc !== EXP3) $fatal(1);

    // TEST 4
    $display("\n--- TEST 4: \"123\" -> CLR -> \"123456789\" ---");

    // faza 4a: "123"
    write_mmio(CTRL_ADDR, 32'h1);
    write_mmio(IN_ADDR, 8'h31);
    write_mmio(IN_ADDR, 8'h32);
    write_mmio(IN_ADDR, 8'h33);
    write_mmio(CTRL_ADDR, 32'h4);
    repeat (10) @(posedge clk);
    read_mmio(RESULT_ADDR, crc);
    $display("CRC(\"123\") = 0x%08h  (EXP=0x%08h)", crc, EXP4a);
    if (crc !== EXP4a) $fatal(1);

    // faza 4b: CLR + "123456789"
    write_mmio(CTRL_ADDR, 32'h1);
    for (i = 0; i < 9; i = i + 1)
      write_mmio(IN_ADDR, 8'h31 + i);
    write_mmio(CTRL_ADDR, 32'h4);
    repeat (15) @(posedge clk);
    read_mmio(RESULT_ADDR, crc);
    $display("CRC(\"123456789\") = 0x%08h  (EXP=0x%08h)", crc, EXP1);
    if (crc !== EXP1) $fatal(1);

    // TEST 5
    $display("\n--- TEST 5: busy-write podczas liczenia ---");
    write_mmio(CTRL_ADDR, 32'h1);
    for (i = 0; i < 20; i = i + 1)
      write_mmio(IN_ADDR, i[7:0]);
    write_mmio(CTRL_ADDR, 32'h4);
    write_mmio(IN_ADDR, 8'hFF);
    repeat (30) @(posedge clk);
    read_mmio(STATE_ADDR, state);
    read_mmio(RESULT_ADDR, crc);
    $display("STATE=0x%08h, CRC=0x%08h  (EXP=0x%08h)", state, crc, EXP5);
    if (crc !== EXP5) $fatal(1);

    // TEST 6
    $display("\n--- TEST 6: pusty bufor ---");
    write_mmio(CTRL_ADDR, 32'h1);
    write_mmio(CTRL_ADDR, 32'h4);
    repeat (5) @(posedge clk);
    read_mmio(STATE_ADDR, state);
    read_mmio(RESULT_ADDR, crc);
    $display("STATE=0x%08h, CRC=0x%08h  (EXP=0x%08h)", state, crc, EXP6);
    if (crc !== EXP6) $fatal(1);

    // TEST 7
    $display("\n--- TEST 7: wrap-around nadpisanie ---");
    write_mmio(CTRL_ADDR, 32'h1);
    write_mmio(IN_ADDR, 8'hAA); write_mmio(IN_ADDR, 8'hBB);
    write_mmio(IN_ADDR, 8'hCC); write_mmio(IN_ADDR, 8'hDD);
    write_mmio(CTRL_ADDR, 32'h2);
    write_mmio(IN_ADDR, 8'h11); write_mmio(IN_ADDR, 8'h22);
    write_mmio(CTRL_ADDR, 32'h4);
    repeat (10) @(posedge clk);
    read_mmio(RESULT_ADDR, crc);
    $display("CRC after wrap = 0x%08h  (EXP=0x%08h)", crc, EXP7);
    if (crc !== EXP7) $fatal(1);

    $display("\nWszystkie testy zaliczone.");
    $finish;
  end

  gpioemu UUT (
    .n_reset       (n_reset),
    .clk           (clk),
    .saddress      (saddress),
    .srd           (srd),
    .swr           (swr),
    .sdata_in      (sdata_in),
    .sdata_out     (sdata_out),
    .gpio_in       (gpio_in),
    .gpio_latch    (gpio_latch),
    .gpio_out      (gpio_out),
    .gpio_in_s_insp(gpio_in_s_insp)
  );
endmodule
/* verilator lint_on UNUSED UNDRIVEN MULTIDRIVEN COMBDLY */
