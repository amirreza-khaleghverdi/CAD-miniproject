library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;

-- 64 x 9 synchronous coefficient ROM.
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
--   32 .. 40  Sobel Gx kernel, row-major:
--               -1  0  1
--               -2  0  2
--               -1  0  1
--   48 .. 56  Sobel Gy kernel, row-major:
--               -1 -2 -1
--                0  0  0
--                1  2  1
--
-- The original smoothening and sharpening banks keep their original
-- addresses (0 and 16), so the existing datapath is unchanged.
--
-- Encoding examples: 0 => "000000000", +1 => "000000001",
--                    +2 => "000000010", +5 => "000000101",
--                    -1 => "111111111", -2 => "111111110".
entity ROM_64x9 is
    port (
        clock       : in  std_logic;
        read_enable : in  std_logic;
        address     : in  std_logic_vector(5 downto 0);
        data_out    : out std_logic_vector(8 downto 0)
    );
end entity ROM_64x9;

architecture rtl of ROM_64x9 is
    type Memory_type is array (0 to 63) of std_logic_vector(8 downto 0);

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
        -- Sobel Gx bank (base address 32)
        32 => "111111111",
        33 => "000000000",
        34 => "000000001",
        35 => "111111110",
        36 => "000000000",
        37 => "000000010",
        38 => "111111111",
        39 => "000000000",
        40 => "000000001",
        -- Sobel Gy bank (base address 48)
        48 => "111111111",
        49 => "111111110",
        50 => "111111111",
        51 => "000000000",
        52 => "000000000",
        53 => "000000000",
        54 => "000000001",
        55 => "000000010",
        56 => "000000001",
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
