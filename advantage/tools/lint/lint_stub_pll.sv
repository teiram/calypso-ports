// lint stub for pll.v (ALTPLL): c0/c1 = 48 MHz, c2 = 25.2 MHz video clock
module pll(input inclk0, output c0, output c1, output c2, output locked);
  assign c0 = inclk0; assign c1 = inclk0; assign c2 = inclk0; assign locked = 1'b1;
endmodule
