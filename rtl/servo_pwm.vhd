-- servo_pwm.vhd
-- Hobby-servo PWM generator: one pulse every PERIOD_US (default 20 ms = 50 Hz).
-- Pulse width goes linearly from MIN_US (angle 0) to MAX_US (angle MAX_ANGLE).
-- The angle is latched once per period, so the output never glitches mid-pulse.
-- Angles above MAX_ANGLE are clamped.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity servo_pwm is
    generic (
        CLK_FREQ      : positive := 12_000_000;  -- must be a multiple of 1 MHz
        PERIOD_US     : positive := 20_000;
        MIN_US        : natural  := 1_000;
        MAX_US        : positive := 2_000;
        MAX_ANGLE     : positive := 180;
        DEFAULT_ANGLE : natural  := 90
    );
    port (
        clk   : in  std_logic;
        rst   : in  std_logic;
        angle : in  unsigned(7 downto 0);
        pwm   : out std_logic
    );
end entity servo_pwm;

architecture rtl of servo_pwm is
    constant CLKS_PER_US : positive := CLK_FREQ / 1_000_000;
    constant PERIOD_CLKS : positive := PERIOD_US * CLKS_PER_US;

    -- angle -> pulse length in clock cycles, computed at elaboration time.
    -- This avoids a hardware divider: synthesis turns it into a small ROM.
    type lut_t is array (0 to MAX_ANGLE) of natural range 0 to PERIOD_CLKS;

    function build_lut return lut_t is
        variable t : lut_t;
    begin
        for a in 0 to MAX_ANGLE loop
            t(a) := (MIN_US + (a * (MAX_US - MIN_US) + MAX_ANGLE / 2) / MAX_ANGLE) * CLKS_PER_US;
        end loop;
        return t;
    end function;

    constant PULSE_LUT : lut_t := build_lut;

    signal cnt       : natural range 0 to PERIOD_CLKS - 1 := 0;
    signal high_clks : natural range 0 to PERIOD_CLKS := PULSE_LUT(DEFAULT_ANGLE);
    signal pwm_r     : std_logic := '0';
begin
    assert CLK_FREQ mod 1_000_000 = 0
        report "servo_pwm: CLK_FREQ must be a multiple of 1 MHz" severity failure;
    assert MIN_US < MAX_US
        report "servo_pwm: MIN_US must be smaller than MAX_US" severity failure;
    assert MAX_US <= PERIOD_US
        report "servo_pwm: MAX_US must not exceed PERIOD_US" severity failure;

    process (clk)
        variable a : natural;
    begin
        if rising_edge(clk) then
            if rst = '1' then
                cnt       <= 0;
                high_clks <= PULSE_LUT(DEFAULT_ANGLE);
                pwm_r     <= '0';
            else
                if cnt = PERIOD_CLKS - 1 then
                    cnt <= 0;
                    a   := to_integer(angle);
                    if a > MAX_ANGLE then
                        a := MAX_ANGLE;
                    end if;
                    high_clks <= PULSE_LUT(a);        -- latch new width for next period
                else
                    cnt <= cnt + 1;
                end if;

                if cnt < high_clks then
                    pwm_r <= '1';
                else
                    pwm_r <= '0';
                end if;
            end if;
        end if;
    end process;

    pwm <= pwm_r;
end architecture rtl;
