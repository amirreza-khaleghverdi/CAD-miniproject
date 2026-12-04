library IEEE;
use IEEE.std_logic_1164.all;

-- Small 8x6 smoke test, useful for waveform debugging.
entity tb_small is
end entity tb_small;

architecture sim of tb_small is
begin

    tb : entity work.tb_Image_filter
        generic map (
            IMG_W      => 8,
            IMG_H      => 6,
            INPUT_FILE => "../data/test_small.hex",
            SMOOTH_OUT => "../results/output_small_smooth.hex",
            SHARP_OUT  => "../results/output_small_sharp.hex",
            CLK_PERIOD => 10 ns
        );

end architecture sim;
