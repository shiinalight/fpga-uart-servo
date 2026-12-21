-- uart_rx.vhd
-- UART receiver, 8N1 (8 data bits, no parity, 1 stop bit), LSB first.
-- Samples each bit in the middle of the bit period.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity uart_rx is
    generic (
        CLK_FREQ : positive := 12_000_000;  -- system clock in Hz
        BAUD     : positive := 115_200
    );
    port (
        clk       : in  std_logic;
        rst       : in  std_logic;                     -- synchronous, active high
        rx        : in  std_logic;                     -- serial input (idle = '1')
        data      : out std_logic_vector(7 downto 0);  -- received byte
        valid     : out std_logic;                     -- 1-cycle pulse: data is valid
        frame_err : out std_logic                      -- 1-cycle pulse: stop bit was '0'
    );
end entity uart_rx;

architecture rtl of uart_rx is
    constant CLKS_PER_BIT : positive := (CLK_FREQ + BAUD / 2) / BAUD;  -- rounded

    type state_t is (IDLE, START, DATA_BITS, STOP);
    signal state   : state_t := IDLE;

    -- two-flop synchronizer: rx comes from outside the clock domain
    signal rx_meta : std_logic := '1';
    signal rx_sync : std_logic := '1';

    signal cnt     : natural range 0 to CLKS_PER_BIT - 1 := 0;
    signal bit_idx : natural range 0 to 7 := 0;
    signal shreg   : std_logic_vector(7 downto 0) := (others => '0');
begin
    assert CLKS_PER_BIT >= 4
        report "uart_rx: CLK_FREQ must be at least 4x BAUD" severity failure;

    process (clk)
    begin
        if rising_edge(clk) then
            rx_meta   <= rx;
            rx_sync   <= rx_meta;
            valid     <= '0';
            frame_err <= '0';

            if rst = '1' then
                state   <= IDLE;
                cnt     <= 0;
                bit_idx <= 0;
                rx_meta <= '1';
                rx_sync <= '1';
            else
                case state is
                    when IDLE =>
                        cnt     <= 0;
                        bit_idx <= 0;
                        if rx_sync = '0' then          -- falling edge = start bit
                            state <= START;
                        end if;

                    when START =>                      -- go to the middle of the start bit
                        if cnt = CLKS_PER_BIT / 2 - 1 then
                            cnt <= 0;
                            if rx_sync = '0' then
                                state <= DATA_BITS;
                            else
                                state <= IDLE;         -- glitch, not a real start bit
                            end if;
                        else
                            cnt <= cnt + 1;
                        end if;

                    when DATA_BITS =>                  -- sample in the middle of each bit
                        if cnt = CLKS_PER_BIT - 1 then
                            cnt   <= 0;
                            shreg <= rx_sync & shreg(7 downto 1);  -- LSB arrives first
                            if bit_idx = 7 then
                                state <= STOP;
                            else
                                bit_idx <= bit_idx + 1;
                            end if;
                        else
                            cnt <= cnt + 1;
                        end if;

                    when STOP =>
                        if cnt = CLKS_PER_BIT - 1 then
                            cnt   <= 0;
                            state <= IDLE;
                            if rx_sync = '1' then
                                valid <= '1';
                            else
                                frame_err <= '1';
                            end if;
                        else
                            cnt <= cnt + 1;
                        end if;
                end case;
            end if;
        end if;
    end process;

    data <= shreg;
end architecture rtl;
