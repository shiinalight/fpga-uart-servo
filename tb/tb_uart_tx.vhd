-- tb_uart_tx.vhd
-- Self-checking: sends bytes through uart_tx and decodes the serial line
-- independently in the testbench, comparing every byte.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.uart_sim_pkg.all;

entity tb_uart_tx is
end entity tb_uart_tx;

architecture sim of tb_uart_tx is
    constant CLK_FREQ   : positive := 10_000_000;
    constant BAUD       : positive := 1_000_000;
    constant CLK_PERIOD : time     := 100 ns;
    constant BIT_TIME   : time     := 1 us;

    constant TEST_BYTES : byte_array_t := (x"00", x"FF", x"55", x"AA", x"4F", x"4B", x"0D", x"0A");

    signal clk   : std_logic := '0';
    signal rst   : std_logic := '1';
    signal data  : byte_t := (others => '0');
    signal start : std_logic := '0';
    signal tx    : std_logic;
    signal busy  : std_logic;
    signal done  : boolean := false;

    signal mon_count : natural := 0;
begin
    clk <= not clk after CLK_PERIOD / 2 when not done;

    dut : entity work.uart_tx
        generic map (CLK_FREQ => CLK_FREQ, BAUD => BAUD)
        port map (clk => clk, rst => rst, data => data, start => start, tx => tx, busy => busy);

    -- independent decoder of the tx line
    monitor : process
        variable b : byte_t;
    begin
        for i in TEST_BYTES'range loop
            uart_recv_byte(tx, b, BIT_TIME);
            assert b = TEST_BYTES(i)
                report "byte " & integer'image(i) & ": expected 0x" & to_hstring(TEST_BYTES(i))
                     & ", got 0x" & to_hstring(b)
                severity error;
            mon_count <= mon_count + 1;
        end loop;
        wait;
    end process;

    stim : process
    begin
        wait for 1 us;
        wait until rising_edge(clk);
        rst <= '0';
        assert tx = '1' report "tx must idle high" severity error;

        for i in TEST_BYTES'range loop
            wait until rising_edge(clk) and busy = '0';
            data  <= TEST_BYTES(i);
            start <= '1';
            wait until rising_edge(clk);
            start <= '0';
            wait until rising_edge(clk);
            assert busy = '1' report "busy did not go high after start" severity error;
        end loop;

        wait until busy = '0';
        wait for 2 * BIT_TIME;
        assert mon_count = TEST_BYTES'length
            report "monitor decoded " & integer'image(mon_count) & " bytes" severity error;
        assert tx = '1' report "tx must return to idle high" severity error;

        report "tb_uart_tx: PASS";
        done <= true;
        wait;
    end process;
end architecture sim;
