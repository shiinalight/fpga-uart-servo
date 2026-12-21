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
    signal servo_w : std_logic;          -- second instance with a wider pulse range
    signal done    : boolean := false;

    -- everything the FPGA sends back is collected here
    signal reply_buf   : string(1 to 4096) := (others => ' ');
    signal reply_count : natural := 0;
begin
    clk <= not clk after CLK_PERIOD / 2 when not done;

    dut : entity work.servo_uart_top
        generic map (CLK_FREQ => CLK_FREQ, BAUD => BAUD)
        port map (clk => clk, rst => rst, uart_rx_i => rx_line, uart_tx_o => tx_line, servo_o => servo);

    -- same input, servo range set to 500..2500 us
    dut_wide : entity work.servo_uart_top
        generic map (CLK_FREQ => CLK_FREQ, BAUD => BAUD, SERVO_MIN_US => 500, SERVO_MAX_US => 2500)
        port map (clk => clk, rst => rst, uart_rx_i => rx_line, uart_tx_o => open, servo_o => servo_w);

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
        variable before_burst : natural;
        variable saw_err      : boolean;
        variable t0           : time;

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

        -- send a byte whose stop bit is '0'
        procedure send_bad_byte(c : character) is
        begin
            rx_line <= '0';
            wait for BIT_TIME;
            for i in 0 to 7 loop
                rx_line <= to_byte(c)(i);
                wait for BIT_TIME;
            end loop;
            rx_line <= '0';
            wait for BIT_TIME * 6 / 10;   -- low in the middle of the stop bit
            rx_line <= '1';
            wait for BIT_TIME * 2;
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

        -- a corrupted digit must not turn "S180" into a valid "S10"
        uart_send_string(rx_line, "S1", BIT_TIME);
        send_bad_byte('8');
        send_cmd("0" & CR,         "ERR" & CR & LF);
        send_cmd("S20" & CR,       "OK" & CR & LF);   -- next command works again
        check_pulse(1111, "framing error must not change angle");

        -- commands without pauses until the FIFO overflows: some are lost, but the
        -- host must see ERR, and only angles that were really sent may be used
        before_burst := reply_count;
        for i in 1 to 60 loop
            uart_send_string(rx_line, "S5" & CR, BIT_TIME);
        end loop;
        wait for 3 ms;
        saw_err := false;
        for i in before_burst + 1 to reply_count loop
            if reply_buf(i) = 'E' then
                saw_err := true;
            end if;
        end loop;
        assert saw_err report "FIFO overflow was not reported with ERR" severity error;
        expected_len := reply_count;
        check_pulse(1028, "burst of S5");              -- 1000 + round(5 * 1000 / 180)

        -- "X" + CR is short but its reply is long, so the FIFO fills up and S180 loses
        -- bytes. Different burst lengths make it lose different ones. It must never
        -- turn into another valid angle such as S18, S10 or S80.
        for n in 10 to 30 loop
            for i in 1 to n loop
                uart_send_string(rx_line, "X" & CR, BIT_TIME);
            end loop;
            uart_send_string(rx_line, "S180" & CR, BIT_TIME);
            wait for 3 ms;                             -- let all replies finish
            wait until rising_edge(servo);             -- skip one pulse, measure the next
            wait until rising_edge(servo);  t0 := now;
            wait until falling_edge(servo);
            assert now - t0 = 1028 us or now - t0 = 2000 us   -- still S5, or S180 arrived intact
                report "overflow, burst of " & integer'image(n) & ": wrong servo pulse "
                     & to_string(now - t0, us)
                severity error;
            uart_send_string(rx_line, "" & CR, BIT_TIME);   -- end a cut-off line
            wait for 1 ms;
        end loop;
        expected_len := reply_count;
        send_cmd("S90" & CR,       "OK" & CR & LF);   -- recovered
        check_pulse(1500, "S90 after bursts");

        -- the wider range: 0 deg = 500 us, 180 deg = 2500 us
        send_cmd("S0" & CR,        "OK" & CR & LF);
        wait until rising_edge(servo_w);
        wait until rising_edge(servo_w);  t0 := now;
        wait until falling_edge(servo_w);
        assert now - t0 = 500 us report "wide range, S0: wrong pulse" severity error;
        send_cmd("S180" & CR,      "OK" & CR & LF);
        wait until rising_edge(servo_w);
        wait until rising_edge(servo_w);  t0 := now;
        wait until falling_edge(servo_w);
        assert now - t0 = 2500 us report "wide range, S180: wrong pulse" severity error;

        report "tb_servo_uart_top: PASS";
        done <= true;
        wait;
    end process;
end architecture sim;
