-- byte_fifo.vhd
-- Small synchronous FIFO, first-word-fall-through: `dout` already shows the
-- oldest byte while `empty` = '0'; pulse `rd` to drop it and move to the next.
-- Writes while full are discarded and flagged with `overflow`.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity byte_fifo is
    generic (
        DEPTH : positive := 16
    );
    port (
        clk      : in  std_logic;
        rst      : in  std_logic;
        din      : in  std_logic_vector(7 downto 0);
        wr       : in  std_logic;
        dout     : out std_logic_vector(7 downto 0);
        rd       : in  std_logic;
        empty    : out std_logic;
        full     : out std_logic;
        overflow : out std_logic   -- 1-cycle pulse: a byte was dropped
    );
end entity byte_fifo;

architecture rtl of byte_fifo is
    type mem_t is array (0 to DEPTH - 1) of std_logic_vector(7 downto 0);
    signal mem    : mem_t := (others => (others => '0'));
    signal wr_ptr : natural range 0 to DEPTH - 1 := 0;
    signal rd_ptr : natural range 0 to DEPTH - 1 := 0;
    signal count  : natural range 0 to DEPTH := 0;

    function next_ptr(p : natural) return natural is
    begin
        if p = DEPTH - 1 then return 0; else return p + 1; end if;
    end function;
begin
    process (clk)
        variable do_wr, do_rd : boolean;
    begin
        if rising_edge(clk) then
            overflow <= '0';
            if rst = '1' then
                wr_ptr <= 0;
                rd_ptr <= 0;
                count  <= 0;
            else
                do_rd := rd = '1' and count > 0;
                -- a write is allowed when not full, or when a read frees a slot in the same cycle
                do_wr := wr = '1' and (count < DEPTH or do_rd);

                if wr = '1' and not do_wr then
                    overflow <= '1';
                end if;
                if do_wr then
                    mem(wr_ptr) <= din;
                    wr_ptr      <= next_ptr(wr_ptr);
                end if;
                if do_rd then
                    rd_ptr <= next_ptr(rd_ptr);
                end if;
                if do_wr and not do_rd then
                    count <= count + 1;
                elsif do_rd and not do_wr then
                    count <= count - 1;
                end if;
            end if;
        end if;
    end process;

    dout  <= mem(rd_ptr);
    empty <= '1' when count = 0 else '0';
    full  <= '1' when count = DEPTH else '0';
end architecture rtl;
