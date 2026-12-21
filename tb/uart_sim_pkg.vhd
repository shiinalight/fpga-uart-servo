-- uart_sim_pkg.vhd
-- Simulation-only helpers: drive and decode a UART line from a testbench.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

package uart_sim_pkg is
    subtype byte_t is std_logic_vector(7 downto 0);
    type byte_array_t is array (natural range <>) of byte_t;

    function to_byte(c : character) return byte_t;
    function to_char(b : byte_t) return character;

    procedure uart_send_byte(signal line : out std_logic; constant b : in byte_t; constant bit_time : in time);
    procedure uart_send_string(signal line : out std_logic; constant s : in string; constant bit_time : in time);
    procedure uart_recv_byte(signal line : in std_logic; variable b : out byte_t; constant bit_time : in time);
end package uart_sim_pkg;

package body uart_sim_pkg is
    function to_byte(c : character) return byte_t is
    begin
        return std_logic_vector(to_unsigned(character'pos(c), 8));
    end function;

    function to_char(b : byte_t) return character is
    begin
        return character'val(to_integer(unsigned(b)));
    end function;

    procedure uart_send_byte(signal line : out std_logic; constant b : in byte_t; constant bit_time : in time) is
    begin
        line <= '0';                       -- start bit
        wait for bit_time;
        for i in 0 to 7 loop               -- LSB first
            line <= b(i);
            wait for bit_time;
        end loop;
        line <= '1';                       -- stop bit
        wait for bit_time;
    end procedure;

    procedure uart_send_string(signal line : out std_logic; constant s : in string; constant bit_time : in time) is
    begin
        for i in s'range loop
            uart_send_byte(line, to_byte(s(i)), bit_time);
        end loop;
    end procedure;

    -- Waits for a start bit, then samples each bit in its middle.
    procedure uart_recv_byte(signal line : in std_logic; variable b : out byte_t; constant bit_time : in time) is
        variable v : byte_t;
    begin
        wait until line = '0';
        wait for bit_time / 2;
        assert line = '0' report "uart_recv_byte: start bit glitch" severity error;
        for i in 0 to 7 loop
            wait for bit_time;
            v(i) := line;
        end loop;
        wait for bit_time;
        assert line = '1' report "uart_recv_byte: missing stop bit" severity error;
        b := v;
    end procedure;
end package body uart_sim_pkg;
