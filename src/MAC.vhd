library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;

-- Multiply-accumulate unit for one 3x3 convolution.
--
-- Widths:
--   pixel       : PIXEL_WIDTH   unsigned (8 bit, 0..255)
--   coefficient : COEFF_WIDTH   signed   (9 bit, -256..255)
--   product     : PIXEL_WIDTH+1+COEFF_WIDTH = 18 bit signed
--   accumulator : ACC_WIDTH     signed   (24 bit)
--
-- clear  = '1' : accumulator <= product      (start of a new window)
-- enable = '1' : accumulator <= accumulator + product
-- reset  = '1' : accumulator <= 0 (asynchronous)
entity MAC is
    generic (
        PIXEL_WIDTH : integer := 8;
        COEFF_WIDTH : integer := 9;
        ACC_WIDTH   : integer := 24
    );
    port (
        clock   : in  std_logic;
        reset   : in  std_logic;
        clear   : in  std_logic;
        enable  : in  std_logic;
        pixel   : in  unsigned(PIXEL_WIDTH-1 downto 0);
        coeff   : in  signed(COEFF_WIDTH-1 downto 0);
        acc_out : out signed(ACC_WIDTH-1 downto 0)
    );
end entity MAC;

architecture rtl of MAC is
    constant PROD_WIDTH : integer := PIXEL_WIDTH + 1 + COEFF_WIDTH;

    signal product : signed(PROD_WIDTH-1 downto 0);
    signal acc     : signed(ACC_WIDTH-1 downto 0) := (others => '0');
begin

    -- Pixels are unsigned; resize with one extra bit so the multiplier
    -- sees a signed value that still represents 0..255 exactly.
    product <= signed(resize(pixel, PIXEL_WIDTH + 1)) * coeff;

    process (clock, reset)
    begin
        if reset = '1' then
            acc <= (others => '0');
        elsif rising_edge(clock) then
            if clear = '1' then
                acc <= resize(product, ACC_WIDTH);
            elsif enable = '1' then
                acc <= acc + resize(product, ACC_WIDTH);
            end if;
        end if;
    end process;

    acc_out <= acc;

end architecture rtl;
