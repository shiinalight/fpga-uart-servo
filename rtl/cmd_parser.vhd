-- cmd_parser.vhd
-- Parses ASCII commands from the UART and answers over the UART.
--
--   S<angle><CR or LF>   e.g. "S90\r"  -> sets the angle (0..MAX_ANGLE), replies "OK\r\n"
--   anything else / out of range        -> replies "ERR\r\n", angle unchanged
--
-- 's' is accepted as well as 'S'. Empty lines are ignored.
-- rx_ready = '1' while the parser can take a byte; while it is sending a reply,
-- incoming bytes wait in the FIFO in front of it (see servo_uart_top).
--
-- rx_lost = '1' reports that received bytes were dropped. The rest of the current
-- line can no longer be trusted ("S180" could have become "S18"), so the parser
-- skips to the next end of line and replies "ERR" instead of moving the servo.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity cmd_parser is
    generic (
        MAX_ANGLE     : positive := 180;
        DEFAULT_ANGLE : natural  := 90
    );
    port (
        clk      : in  std_logic;
        rst      : in  std_logic;
        -- from the receive FIFO
        rx_data  : in  std_logic_vector(7 downto 0);
        rx_valid : in  std_logic;   -- byte is taken this cycle (only while rx_ready = '1')
        rx_ready : out std_logic;
        rx_lost  : in  std_logic;   -- 1-cycle pulse: received bytes were dropped
        -- to/from uart_tx
        tx_data  : out std_logic_vector(7 downto 0);
        tx_start : out std_logic;
        tx_busy  : in  std_logic;
        -- result
        angle    : out unsigned(7 downto 0)
    );
end entity cmd_parser;

architecture rtl of cmd_parser is
    constant C_CR      : std_logic_vector(7 downto 0) := x"0D";
    constant C_LF      : std_logic_vector(7 downto 0) := x"0A";
    constant C_UPPER_S : std_logic_vector(7 downto 0) := x"53";
    constant C_LOWER_S : std_logic_vector(7 downto 0) := x"73";

    type state_t is (WAIT_CMD, READ_DIGITS, SKIP_LINE, SEND, WAIT_BUSY, WAIT_DONE);
    signal state : state_t := WAIT_CMD;

    type reply_t is (R_OK, R_ERR);
    signal reply : reply_t := R_OK;
    signal idx   : natural range 0 to 4 := 0;
    signal lost  : std_logic := '0';   -- remembers rx_lost until the reply in progress is sent

    signal value   : natural range 0 to 999 := 0;
    signal ndigits : natural range 0 to 3 := 0;
    signal angle_r : unsigned(7 downto 0) := to_unsigned(DEFAULT_ANGLE, 8);

    function reply_len(r : reply_t) return natural is
    begin
        if r = R_OK then return 4; else return 5; end if;
    end function;

    function reply_char(r : reply_t; i : natural) return std_logic_vector is
        constant OK_STR  : string(1 to 4) := "OK" & CR & LF;
        constant ERR_STR : string(1 to 5) := "ERR" & CR & LF;
    begin
        if r = R_OK then
            return std_logic_vector(to_unsigned(character'pos(OK_STR(i + 1)), 8));
        else
            return std_logic_vector(to_unsigned(character'pos(ERR_STR(i + 1)), 8));
        end if;
    end function;

    function is_digit(b : std_logic_vector(7 downto 0)) return boolean is
    begin
        return unsigned(b) >= 16#30# and unsigned(b) <= 16#39#;
    end function;

    function is_eol(b : std_logic_vector(7 downto 0)) return boolean is
    begin
        return b = C_CR or b = C_LF;
    end function;
begin
    process (clk)
    begin
        if rising_edge(clk) then
            tx_start <= '0';

            if rst = '1' then
                state   <= WAIT_CMD;
                angle_r <= to_unsigned(DEFAULT_ANGLE, 8);
                value   <= 0;
                ndigits <= 0;
                idx     <= 0;
                lost    <= '0';
            else
                case state is
                    when WAIT_CMD =>
                        if lost = '1' then
                            lost  <= '0';
                            state <= SKIP_LINE;
                        elsif rx_valid = '1' then
                            if rx_data = C_UPPER_S or rx_data = C_LOWER_S then
                                value   <= 0;
                                ndigits <= 0;
                                state   <= READ_DIGITS;
                            elsif is_eol(rx_data) then
                                null;                         -- ignore empty lines
                            else
                                state <= SKIP_LINE;
                            end if;
                        end if;

                    when READ_DIGITS =>
                        if lost = '1' then
                            lost  <= '0';
                            state <= SKIP_LINE;
                        elsif rx_valid = '1' then
                            if is_digit(rx_data) and ndigits < 3 then
                                value   <= value * 10 + to_integer(unsigned(rx_data)) - 16#30#;
                                ndigits <= ndigits + 1;
                            elsif is_eol(rx_data) then
                                idx <= 0;
                                state <= SEND;
                                if ndigits > 0 and value <= MAX_ANGLE then
                                    angle_r <= to_unsigned(value, 8);
                                    reply   <= R_OK;
                                else
                                    reply   <= R_ERR;
                                end if;
                            else
                                state <= SKIP_LINE;          -- bad character
                            end if;
                        end if;

                    when SKIP_LINE =>                         -- wait for end of line, then complain
                        lost <= '0';                          -- already skipping
                        if rx_valid = '1' and is_eol(rx_data) then
                            reply <= R_ERR;
                            idx   <= 0;
                            state <= SEND;
                        end if;

                    when SEND =>
                        tx_data  <= reply_char(reply, idx);
                        tx_start <= '1';
                        state    <= WAIT_BUSY;

                    when WAIT_BUSY =>                         -- wait until uart_tx accepted the byte
                        if tx_busy = '1' then
                            state <= WAIT_DONE;
                        end if;

                    when WAIT_DONE =>
                        if tx_busy = '0' then
                            if idx = reply_len(reply) - 1 then
                                state <= WAIT_CMD;
                            else
                                idx   <= idx + 1;
                                state <= SEND;
                            end if;
                        end if;
                end case;

                if rx_lost = '1' then
                    lost <= '1';
                end if;
            end if;
        end if;
    end process;

    rx_ready <= '1' when lost = '0' and (state = WAIT_CMD or state = READ_DIGITS or state = SKIP_LINE)
                else '0';
    angle    <= angle_r;
end architecture rtl;
