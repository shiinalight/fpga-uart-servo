-- tb_byte_fifo.vhd
-- Self-checking: order is preserved, full/empty flags are correct,
-- overflow drops the extra byte, and a simultaneous read+write on a full FIFO works.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_byte_fifo is
end entity tb_byte_fifo;

architecture sim of tb_byte_fifo is
    constant DEPTH      : positive := 4;
    constant CLK_PERIOD : time     := 10 ns;

    signal clk      : std_logic := '0';
    signal rst      : std_logic := '1';
    signal din      : std_logic_vector(7 downto 0) := (others => '0');
    signal wr, rd   : std_logic := '0';
    signal dout     : std_logic_vector(7 downto 0);
    signal empty    : std_logic;
    signal full     : std_logic;
    signal overflow : std_logic;
    signal done     : boolean := false;
begin
    clk <= not clk after CLK_PERIOD / 2 when not done;

    dut : entity work.byte_fifo
        generic map (DEPTH => DEPTH)
        port map (clk => clk, rst => rst, din => din, wr => wr, dout => dout, rd => rd,
                  empty => empty, full => full, overflow => overflow);

    stim : process
        procedure push(v : natural) is
        begin
            din <= std_logic_vector(to_unsigned(v, 8));
            wr  <= '1';
            wait until rising_edge(clk);
            wr  <= '0';
        end procedure;

        procedure pop_expect(v : natural) is
        begin
            assert empty = '0' report "pop on empty FIFO" severity error;
            assert to_integer(unsigned(dout)) = v
                report "expected " & integer'image(v) & ", got " & integer'image(to_integer(unsigned(dout)))
                severity error;
            rd <= '1';
            wait until rising_edge(clk);
            rd <= '0';
        end procedure;
    begin
        wait until rising_edge(clk);
        rst <= '0';
        wait until rising_edge(clk);
        assert empty = '1' and full = '0' report "not empty after reset" severity error;

        -- fill completely
        for i in 1 to DEPTH loop
            push(i);
        end loop;
        wait for 1 ns;
        assert full = '1' report "full flag not set" severity error;

        -- one more write is dropped
        push(99);
        wait for 1 ns;
        assert overflow = '1' report "overflow not flagged" severity error;

        -- read and write in the same cycle while full
        din <= std_logic_vector(to_unsigned(5, 8));
        wr  <= '1';
        rd  <= '1';
        wait until rising_edge(clk);
        wr  <= '0';
        rd  <= '0';
        wait for 1 ns;
        assert overflow = '0' and full = '1' report "simultaneous read/write while full failed" severity error;

        -- drain: 1 was consumed above, so 2..5 remain in order
        for i in 2 to DEPTH + 1 loop
            wait for 1 ns;
            pop_expect(i);
        end loop;
        wait for 1 ns;
        assert empty = '1' report "not empty after draining" severity error;

        report "tb_byte_fifo: PASS";
        done <= true;
        wait;
    end process;
end architecture sim;
