-- tb_uart_rx.vhd
-- Self-checking: sends bytes back-to-back, checks every one arrives correctly,
-- then sends a byte with a broken stop bit and checks frame_err fires.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.uart_sim_pkg.all;

entity tb_uart_rx is
end entity tb_uart_rx;

architecture sim of tb_uart_rx is
    constant CLK_FREQ   : positive := 10_000_000;
    constant BAUD       : positive := 1_000_000;
    constant CLK_PERIOD : time     := 100 ns;
    constant BIT_TIME   : time     := 1 us;

    constant TEST_BYTES : byte_array_t := (x"00", x"FF", x"55", x"AA", x"A5", x"0D", x"53", x"39");

    signal clk       : std_logic := '0';
    signal rst       : std_logic := '1';
    signal rx        : std_logic := '1';
    signal data      : byte_t;
    signal valid     : std_logic;
    signal frame_err : std_logic;
    signal done      : boolean := false;

    signal received  : byte_array_t(0 to 15) := (others => (others => '0'));
    signal rx_count  : natural := 0;
    signal err_count : natural := 0;
begin
    clk <= not clk after CLK_PERIOD / 2 when not done;

    dut : entity work.uart_rx
        generic map (CLK_FREQ => CLK_FREQ, BAUD => BAUD)
        port map (clk => clk, rst => rst, rx => rx, data => data, valid => valid, frame_err => frame_err);

    capture : process (clk)
    begin
        if rising_edge(clk) then
            if valid = '1' then
                received(rx_count) <= data;
                rx_count <= rx_count + 1;
            end if;
            if frame_err = '1' then
                err_count <= err_count + 1;
            end if;
        end if;
    end process;

    stim : process
    begin
        wait for 1 us;
        rst <= '0';
        wait for 1 us;

        -- 1) back-to-back bytes, no idle gap
        for i in TEST_BYTES'range loop
            uart_send_byte(rx, TEST_BYTES(i), BIT_TIME);
        end loop;
        wait for 2 * BIT_TIME;

        assert rx_count = TEST_BYTES'length
            report "expected " & integer'image(TEST_BYTES'length) & " bytes, got " & integer'image(rx_count)
            severity error;
        for i in TEST_BYTES'range loop
            assert received(i) = TEST_BYTES(i)
                report "byte " & integer'image(i) & ": expected 0x" & to_hstring(TEST_BYTES(i))
                     & ", got 0x" & to_hstring(received(i))
                severity error;
        end loop;
        assert err_count = 0 report "unexpected framing error" severity error;

        -- 2) framing error: stop bit held low
        rx <= '0';  wait for BIT_TIME;                      -- start
        for i in 0 to 7 loop rx <= '1'; wait for BIT_TIME; end loop;
        rx <= '0';  wait for BIT_TIME;                      -- bad stop bit
        rx <= '1';  wait for 3 * BIT_TIME;

        assert err_count = 1 report "frame_err did not fire on a bad stop bit" severity error;
        assert rx_count = TEST_BYTES'length report "bad frame must not produce valid" severity error;

        report "tb_uart_rx: PASS";
        done <= true;
        wait;
    end process;
end architecture sim;
