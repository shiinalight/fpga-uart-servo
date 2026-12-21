-- uart_tx.vhd
-- UART transmitter, 8N1, LSB first.
-- Pulse `start` for one clock while `busy` = '0' to send `data`.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity uart_tx is
    generic (
        CLK_FREQ : positive := 12_000_000;
        BAUD     : positive := 115_200
    );
    port (
        clk   : in  std_logic;
        rst   : in  std_logic;
        data  : in  std_logic_vector(7 downto 0);
        start : in  std_logic;
        tx    : out std_logic;   -- serial output (idle = '1')
        busy  : out std_logic
    );
end entity uart_tx;

architecture rtl of uart_tx is
    constant CLKS_PER_BIT : positive := (CLK_FREQ + BAUD / 2) / BAUD;

    type state_t is (IDLE, START_BIT, DATA_BITS, STOP_BIT);
    signal state   : state_t := IDLE;
    signal cnt     : natural range 0 to CLKS_PER_BIT - 1 := 0;
    signal bit_idx : natural range 0 to 7 := 0;
    signal shreg   : std_logic_vector(7 downto 0) := (others => '0');
    signal tx_r    : std_logic := '1';
begin
    process (clk)
    begin
        if rising_edge(clk) then
            if rst = '1' then
                state <= IDLE;
                cnt   <= 0;
                tx_r  <= '1';
            else
                case state is
                    when IDLE =>
                        tx_r <= '1';
                        cnt  <= 0;
                        if start = '1' then
                            shreg <= data;
                            tx_r  <= '0';              -- start bit
                            state <= START_BIT;
                        end if;

                    when START_BIT =>
                        if cnt = CLKS_PER_BIT - 1 then
                            cnt     <= 0;
                            bit_idx <= 0;
                            tx_r    <= shreg(0);
                            state   <= DATA_BITS;
                        else
                            cnt <= cnt + 1;
                        end if;

                    when DATA_BITS =>
                        if cnt = CLKS_PER_BIT - 1 then
                            cnt <= 0;
                            if bit_idx = 7 then
                                tx_r  <= '1';          -- stop bit
                                state <= STOP_BIT;
                            else
                                bit_idx <= bit_idx + 1;
                                tx_r    <= shreg(1);
                                shreg   <= '0' & shreg(7 downto 1);
                            end if;
                        else
                            cnt <= cnt + 1;
                        end if;

                    when STOP_BIT =>
                        if cnt = CLKS_PER_BIT - 1 then
                            cnt   <= 0;
                            state <= IDLE;
                        else
                            cnt <= cnt + 1;
                        end if;
                end case;
            end if;
        end if;
    end process;

    tx   <= tx_r;
    busy <= '0' when state = IDLE else '1';
end architecture rtl;
