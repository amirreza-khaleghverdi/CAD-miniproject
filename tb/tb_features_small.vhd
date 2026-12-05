library IEEE;
use IEEE.std_logic_1164.all;

-- Small 8x6 wrapper for the Phase 3 feature testbench.
entity tb_features_small is
end entity tb_features_small;

architecture sim of tb_features_small is
begin

    tb : entity work.tb_features
        generic map (
            IMG_W           => 8,
            IMG_H           => 6,
            INPUT_FILE      => "../data/test_small.hex",
            EDGE_ZERO_OUT   => "../results/output_small_edge.hex",
            EDGE_REPL_OUT   => "../results/output_small_edge_repl.hex",
            SMOOTH_REPL_OUT => "../results/output_small_smooth_repl.hex",
            SHARP_REPL_OUT  => "../results/output_small_sharp_repl.hex",
            CLK_PERIOD      => 10 ns
        );

end architecture sim;
