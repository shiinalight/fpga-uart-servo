# Simulation with GHDL (VHDL-2008)
#
#   make test             run all testbenches, fail on the first error
#   make wave TB=tb_top   run one testbench and write a waveform to build/<tb>.ghw
#   make vcd              first 321 ms of the end-to-end test -> build/top.vcd (input for tools/plot_waveforms.py)
#   make clean

GHDL       ?= ghdl
GHDL_FLAGS := --std=08 --workdir=build
BUILD      := build

RTL := ../rtl/uart_rx.vhd \
       ../rtl/uart_tx.vhd \
       ../rtl/byte_fifo.vhd \
       ../rtl/servo_pwm.vhd \
       ../rtl/cmd_parser.vhd \
       ../rtl/servo_uart_top.vhd

TB_PKG := ../tb/uart_sim_pkg.vhd

TBS := tb_uart_rx tb_uart_tx tb_byte_fifo tb_servo_pwm tb_servo_uart_top

TB ?= tb_servo_uart_top

.PHONY: test wave vcd analyze clean

$(BUILD):
	mkdir -p $(BUILD)

analyze: | $(BUILD)
	$(GHDL) -a $(GHDL_FLAGS) $(RTL) $(TB_PKG) $(addprefix ../tb/,$(addsuffix .vhd,$(TBS)))

test: analyze
	@set -e; for tb in $(TBS); do \
		echo "=== $$tb ==="; \
		$(GHDL) -e $(GHDL_FLAGS) -o $(BUILD)/$$tb $$tb; \
		$(GHDL) -r $(GHDL_FLAGS) $$tb --assert-level=error; \
	done
	@echo "All testbenches passed."

wave: analyze
	$(GHDL) -e $(GHDL_FLAGS) -o $(BUILD)/$(TB) $(TB)
	$(GHDL) -r $(GHDL_FLAGS) $(TB) --assert-level=error --wave=$(BUILD)/$(TB).ghw
	@echo "Open with: gtkwave $(BUILD)/$(TB).ghw   (or drag it into https://app.surfer-project.org)"

vcd: analyze
	$(GHDL) -e $(GHDL_FLAGS) -o $(BUILD)/tb_servo_uart_top tb_servo_uart_top
	$(GHDL) -r $(GHDL_FLAGS) tb_servo_uart_top --assert-level=error \
		--read-wave-opt=waves.opt --vcd=$(BUILD)/top.vcd --stop-time=321ms

clean:
	rm -rf $(BUILD) *.o *.cf
