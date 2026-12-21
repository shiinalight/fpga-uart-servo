-- tb_servo_uart_top.vhd
-- End-to-end test: type commands like a serial terminal would, check the
-- text reply and measure the resulting servo pulse.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.uart_sim_pkg.all;

entity tb_servo_uart_top is
end entity tb_servo_uart_top;

architecture sim of tb_servo_uart_top is
    constant CLK_FREQ   : positive := 2_000_000;
    constant BAUD       : positive := 100_000;
    constant CLK_PERIOD : time     := 500 ns;
    constant BIT_TIME   : time     := 10 us;

    signal clk     : std_logic := '0';
    signal rst     : std_logic := '1';
    signal rx_line : std_logic := '1';   -- PC -> FPGA
    signal tx_line : std_logic;          -- FPGA -> PC
    signal servo   : std_logic;
    signal done    : boolean := false;

    -- everything the FPGA sends back is collected here
    signal reply_buf   : string(1 to 256) := (others => ' ');
    signal reply_count : natural := 0;
begin
    clk <= not clk after CLK_PERIOD / 2 when not done;

    dut : entity work.servo_uart_top
        generic map (CLK_FREQ => CLK_FREQ, BAUD => BAUD)
        port map (clk => clk, rst => rst, uart_rx_i => rx_line, uart_tx_o => tx_line, servo_o => servo);

    monitor : process
        variable b : byte_t;
    begin
        loop
            uart_recv_byte(tx_line, b, BIT_TIME);
            reply_buf(reply_count + 1) <= to_char(b);
            reply_count <= reply_count + 1;
        end loop;
    end process;

    stim : process
        variable expected_len : natural := 0;

        procedure send_cmd(cmd : string; expect : string) is
        begin
            uart_send_string(rx_line, cmd, BIT_TIME);
            expected_len := expected_len + expect'length;
            if reply_count < expected_len then
                wait until reply_count >= expected_len for 2 ms;
            end if;
            assert reply_count = expected_len
                report "cmd """ & cmd(cmd'left) & "..."": expected " & integer'image(expected_len)
                     & " reply chars in total, got " & integer'image(reply_count)
                severity error;
            assert reply_buf(expected_len - expect'length + 1 to expected_len) = expect
                report "cmd """ & cmd(cmd'left) & "..."": wrong reply """
                     & reply_buf(expected_len - expect'length + 1 to expected_len) & """"
                severity error;
        end procedure;

        procedure check_pulse(expected_us : natural; label_s : string) is
            variable t_rise : time;
        begin
            -- the new angle takes effect from the next period: skip one pulse
            wait until rising_edge(servo);
            wait until rising_edge(servo);  t_rise := now;
            wait until falling_edge(servo);
            assert now - t_rise = expected_us * 1 us
                report label_s & ": expected " & integer'image(expected_us) & " us, got "
                     & to_string(now - t_rise, us)
                severity error;
        end procedure;
    begin
        wait for 10 us;
        rst <= '0';
        wait for 10 us;

        check_pulse(1500, "after reset (90 deg)");

        send_cmd("S0" & CR,        "OK" & CR & LF);
        check_pulse(1000, "S0");

        send_cmd("S180" & LF,      "OK" & CR & LF);
        check_pulse(2000, "S180");

        send_cmd("s45" & CR & LF,  "OK" & CR & LF);   -- lower case + CRLF
        check_pulse(1250, "s45");

        send_cmd("S200" & CR,      "ERR" & CR & LF);  -- out of range
        check_pulse(1250, "S200 must not change angle");

        send_cmd("X12" & CR,       "ERR" & CR & LF);  -- unknown command
        send_cmd("S" & CR,         "ERR" & CR & LF);  -- no digits
        send_cmd("S9a" & CR,       "ERR" & CR & LF);  -- bad character
        send_cmd("S1234" & CR,     "ERR" & CR & LF);  -- too many digits
        check_pulse(1250, "errors must not change angle");

        send_cmd(CR & "S90" & CR,  "OK" & CR & LF);   -- empty line ignored
        check_pulse(1500, "S90");

        -- two commands back to back: the second arrives while the first reply is
        -- still being sent and must wait in the FIFO instead of being dropped
        send_cmd("S10" & CR & "S20" & CR, "OK" & CR & LF & "OK" & CR & LF);
        check_pulse(1111, "S10 then S20 back to back");   -- 1000 + round(20 * 1000 / 180)

        report "tb_servo_uart_top: PASS";
        done <= true;
        wait;
    end process;
end architecture sim;
