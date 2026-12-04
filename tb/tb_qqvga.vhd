library IEEE;
use IEEE.std_logic_1164.all;

-- Full QQVGA (160x120) verification test.
entity tb_qqvga is
end entity tb_qqvga;

architecture sim of tb_qqvga is
begin

    tb : entity work.tb_Image_filter
        generic map (
            IMG_W      => 160,
            IMG_H      => 120,
            INPUT_FILE => "../data/test_qqvga.hex",
            SMOOTH_OUT => "../results/output_smooth.hex",
            SHARP_OUT  => "../results/output_sharp.hex",
            CLK_PERIOD => 10 ns
        );

end architecture sim;
