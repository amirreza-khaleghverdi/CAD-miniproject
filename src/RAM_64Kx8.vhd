library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;

-- 64K x 8 synchronous single-port RAM.
-- Input image  : 0 .. 19199
-- Output image : 32768 .. 51967
entity RAM_64Kx8 is
    port (
        clock        : in  std_logic;
        read_enable  : in  std_logic;
        write_enable : in  std_logic;
        address      : in  std_logic_vector(15 downto 0);
        data_in      : in  std_logic_vector(7 downto 0);
        data_out     : out std_logic_vector(7 downto 0)
    );
end entity RAM_64Kx8;

architecture rtl of RAM_64Kx8 is
    type Memory_type is array (0 to 65535) of std_logic_vector(7 downto 0);

    -- Explicit initialisation: every location starts at zero.
    signal Memory_array : Memory_type := (others => (others => '0'));
    signal data_out_reg : std_logic_vector(7 downto 0) := (others => '0');
begin

    process (clock)
    begin
        if rising_edge(clock) then
            if write_enable = '1' then
                Memory_array(to_integer(unsigned(address))) <= data_in;
            end if;
            if read_enable = '1' then
                data_out_reg <= Memory_array(to_integer(unsigned(address)));
            end if;
        end if;
    end process;

    data_out <= data_out_reg;

end architecture rtl;
