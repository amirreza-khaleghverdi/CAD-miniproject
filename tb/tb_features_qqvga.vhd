library IEEE;
use IEEE.std_logic_1164.all;

-- Full QQVGA (160x120) wrapper for the Phase 3 feature testbench.
entity tb_features_qqvga is
end entity tb_features_qqvga;

architecture sim of tb_features_qqvga is
begin

    tb : entity work.tb_features
        generic map (
            IMG_W           => 160,
            IMG_H           => 120,
            INPUT_FILE      => "../data/test_qqvga.hex",
            EDGE_ZERO_OUT   => "../results/output_edge.hex",
            EDGE_REPL_OUT   => "../results/output_edge_repl.hex",
            SMOOTH_REPL_OUT => "../results/output_smooth_repl.hex",
            SHARP_REPL_OUT  => "../results/output_sharp_repl.hex",
            CLK_PERIOD      => 10 ns
        );

end architecture sim;
