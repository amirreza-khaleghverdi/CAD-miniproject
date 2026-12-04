library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;

-- 32 x 9 synchronous coefficient ROM.
--
-- Address map (9-bit two's complement coefficients):
--   0  .. 8   Smoothening kernel, row-major:
--               1 1 1
--               1 1 1
--               1 1 1
--   16 .. 24  Sharpening kernel, row-major:
--                0 -1  0
--               -1  5 -1
--                0 -1  0
--
-- Encoding examples: 0 => "000000000", +1 => "000000001",
--                    +5 => "000000101", -1 => "111111111".
entity ROM_32x9 is
    port (
        clock       : in  std_logic;
        read_enable : in  std_logic;
        address     : in  std_logic_vector(4 downto 0);
        data_out    : out std_logic_vector(8 downto 0)
    );
end entity ROM_32x9;

architecture rtl of ROM_32x9 is
    type Memory_type is array (0 to 31) of std_logic_vector(8 downto 0);

    constant Memory_array : Memory_type := (
        -- Smoothening bank (base address 0)
        0  => "000000001",
        1  => "000000001",
        2  => "000000001",
        3  => "000000001",
        4  => "000000001",
        5  => "000000001",
        6  => "000000001",
        7  => "000000001",
        8  => "000000001",
        -- Sharpening bank (base address 16)
        16 => "000000000",
        17 => "111111111",
        18 => "000000000",
        19 => "111111111",
        20 => "000000101",
        21 => "111111111",
        22 => "000000000",
        23 => "111111111",
        24 => "000000000",
        others => (others => '0')
    );

    signal data_out_reg : std_logic_vector(8 downto 0) := (others => '0');
begin

    process (clock)
    begin
        if rising_edge(clock) then
            if read_enable = '1' then
                data_out_reg <= Memory_array(to_integer(unsigned(address)));
            end if;
        end if;
    end process;

    data_out <= data_out_reg;

end architecture rtl;
