## Digilent Basys 3 (Artix-7 XC7A35T), 100 MHz clock
## Set generics in Vivado: CLK_FREQ = 100000000, RST_ACTIVE_LO = false
## Check pins against Digilent's Basys-3-Master.xdc before building.

## Clock
set_property -dict { PACKAGE_PIN W5  IOSTANDARD LVCMOS33 } [get_ports clk]
create_clock -add -name sys_clk -period 10.00 -waveform {0 5} [get_ports clk]

## Reset: centre button (active high)
set_property -dict { PACKAGE_PIN U18 IOSTANDARD LVCMOS33 } [get_ports rst]

## USB-UART (on-board FTDI)
set_property -dict { PACKAGE_PIN B18 IOSTANDARD LVCMOS33 } [get_ports uart_rx_i]
set_property -dict { PACKAGE_PIN A18 IOSTANDARD LVCMOS33 } [get_ports uart_tx_o]

## Servo signal on Pmod JA pin 1
set_property -dict { PACKAGE_PIN J1  IOSTANDARD LVCMOS33 } [get_ports servo_o]
