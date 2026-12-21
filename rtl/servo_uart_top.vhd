-- servo_uart_top.vhd
-- Top level: UART command interface -> servo PWM output.
--
--   PC (serial terminal) --rx--> uart_rx -> byte_fifo -> cmd_parser -> servo_pwm --> servo
--                        <--tx-- uart_tx <----------------/
--
-- Set CLK_FREQ to your board's oscillator frequency.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity servo_uart_top is
    generic (
        CLK_FREQ : positive := 12_000_000;
        BAUD          : positive := 115_200;
        RST_ACTIVE_LO : boolean  := false   -- true for boards whose reset button pulls low
    );
    port (
        clk       : in  std_logic;
        rst       : in  std_logic;   -- polarity set by RST_ACTIVE_LO
        uart_rx_i : in  std_logic;
        uart_tx_o : out std_logic;
        servo_o   : out std_logic
    );
end entity servo_uart_top;

architecture rtl of servo_uart_top is
    signal rst_in             : std_logic;
    signal rst_meta, rst_sync : std_logic := '1';

    signal rx_data   : std_logic_vector(7 downto 0);
    signal rx_valid  : std_logic;
    signal fifo_data : std_logic_vector(7 downto 0);
    signal fifo_empty: std_logic;
    signal fifo_rd   : std_logic;
    signal rx_ready  : std_logic;
    signal tx_data   : std_logic_vector(7 downto 0);
    signal tx_start  : std_logic;
    signal tx_busy   : std_logic;
    signal angle     : unsigned(7 downto 0);
begin
    rst_in <= not rst when RST_ACTIVE_LO else rst;

    -- synchronize the external reset to the clock
    process (clk)
    begin
        if rising_edge(clk) then
            rst_meta <= rst_in;
            rst_sync <= rst_meta;
        end if;
    end process;

    u_rx : entity work.uart_rx
        generic map (CLK_FREQ => CLK_FREQ, BAUD => BAUD)
        port map (
            clk => clk, rst => rst_sync, rx => uart_rx_i,
            data => rx_data, valid => rx_valid, frame_err => open
        );

    -- buffers commands that arrive while the parser is busy replying
    u_fifo : entity work.byte_fifo
        generic map (DEPTH => 16)
        port map (
            clk => clk, rst => rst_sync,
            din => rx_data, wr => rx_valid,
            dout => fifo_data, rd => fifo_rd,
            empty => fifo_empty, full => open, overflow => open
        );

    fifo_rd <= rx_ready and not fifo_empty;

    u_parser : entity work.cmd_parser
        port map (
            clk => clk, rst => rst_sync,
            rx_data => fifo_data, rx_valid => fifo_rd, rx_ready => rx_ready,
            tx_data => tx_data, tx_start => tx_start, tx_busy => tx_busy,
            angle => angle
        );

    u_tx : entity work.uart_tx
        generic map (CLK_FREQ => CLK_FREQ, BAUD => BAUD)
        port map (
            clk => clk, rst => rst_sync,
            data => tx_data, start => tx_start, tx => uart_tx_o, busy => tx_busy
        );

    u_pwm : entity work.servo_pwm
        generic map (CLK_FREQ => CLK_FREQ)
        port map (clk => clk, rst => rst_sync, angle => angle, pwm => servo_o);
end architecture rtl;
