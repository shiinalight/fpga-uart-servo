-- tb_servo_pwm.vhd
-- Self-checking: measures pulse width and period for several angles,
-- including clamping of out-of-range angles.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_servo_pwm is
end entity tb_servo_pwm;

architecture sim of tb_servo_pwm is
    constant CLK_FREQ   : positive := 1_000_000;   -- 1 MHz -> 1 clock = 1 us, easy to read
    constant CLK_PERIOD : time     := 1 us;

    signal clk   : std_logic := '0';
    signal rst   : std_logic := '1';
    signal angle : unsigned(7 downto 0) := to_unsigned(90, 8);
    signal pwm   : std_logic;
    signal done  : boolean := false;

    type case_t is record
        angle    : natural;
        pulse_us : natural;
    end record;
    type case_array_t is array (natural range <>) of case_t;

    constant CASES : case_array_t := (
        (0,   1000),
        (45,  1250),
        (90,  1500),
        (180, 2000),
        (200, 2000),   -- out of range -> clamped to 180
        (1,   1006)    -- 1000 + round(1000/180)
    );
begin
    clk <= not clk after CLK_PERIOD / 2 when not done;

    dut : entity work.servo_pwm
        generic map (CLK_FREQ => CLK_FREQ)
        port map (clk => clk, rst => rst, angle => angle, pwm => pwm);

    stim : process
        variable t_rise, t_fall, t_next : time;
    begin
        wait for 5 us;
        rst <= '0';

        -- default after reset is 90 deg = 1500 us
        wait until rising_edge(pwm);  t_rise := now;
        wait until falling_edge(pwm); t_fall := now;
        assert t_fall - t_rise = 1500 us
            report "reset default: got " & to_string(t_fall - t_rise, us) severity error;

        for i in CASES'range loop
            angle <= to_unsigned(CASES(i).angle, 8);
            -- the new angle is latched at the end of the current period; skip one pulse
            wait until rising_edge(pwm);
            wait until rising_edge(pwm);  t_rise := now;
            wait until falling_edge(pwm); t_fall := now;
            wait until rising_edge(pwm);  t_next := now;

            assert t_fall - t_rise = CASES(i).pulse_us * 1 us
                report "angle " & integer'image(CASES(i).angle) & ": expected "
                     & integer'image(CASES(i).pulse_us) & " us, got " & to_string(t_fall - t_rise, us)
                severity error;
            assert t_next - t_rise = 20 ms
                report "period: expected 20 ms, got " & to_string(t_next - t_rise, us) severity error;
        end loop;

        report "tb_servo_pwm: PASS";
        done <= true;
        wait;
    end process;
end architecture sim;
