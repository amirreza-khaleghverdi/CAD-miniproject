library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;
use std.env.all;
use work.image_filter_pkg.all;
use work.tb_pkg.all;

-- Self-checking testbench for the Phase 3 innovations:
--   * Sobel edge-detection mode (edge_enable = '1')
--   * replication border handling (border_mode = '1')
--
-- The original smooth/sharp zero-padding tests remain in tb_small and
-- tb_qqvga; this testbench adds the new combinations.
entity tb_features is
    generic (
        IMG_W           : integer := DEFAULT_IMAGE_WIDTH;
        IMG_H           : integer := DEFAULT_IMAGE_HEIGHT;
        INPUT_FILE      : string  := "../data/test_qqvga.hex";
        EDGE_ZERO_OUT   : string  := "../results/output_edge.hex";
        EDGE_REPL_OUT   : string  := "../results/output_edge_repl.hex";
        SMOOTH_REPL_OUT : string  := "../results/output_smooth_repl.hex";
        SHARP_REPL_OUT  : string  := "../results/output_sharp_repl.hex";
        CLK_PERIOD      : time    := 10 ns
    );
end entity tb_features;

architecture sim of tb_features is
    constant N : integer := IMG_W * IMG_H;

    signal clock           : std_logic := '0';
    signal reset           : std_logic := '1';
    signal start           : std_logic := '0';
    signal filter_select   : std_logic := '0';
    signal edge_enable     : std_logic := '0';
    signal border_mode     : std_logic := '0';
    signal load_enable     : std_logic := '0';
    signal load_address    : std_logic_vector(ADDR_WIDTH-1 downto 0) := (others => '0');
    signal load_data       : std_logic_vector(PIXEL_WIDTH-1 downto 0) := (others => '0');
    signal ack             : std_logic;
    signal busy            : std_logic;
    signal out_read_enable : std_logic := '0';
    signal out_address     : std_logic_vector(ADDR_WIDTH-1 downto 0) := (others => '0');
    signal out_data        : std_logic_vector(PIXEL_WIDTH-1 downto 0);
    signal sim_done        : boolean := false;
begin

    clock <= not clock after CLK_PERIOD/2 when not sim_done else '0';

    dut : entity work.Image_filter
        generic map (
            IMAGE_WIDTH  => IMG_W,
            IMAGE_HEIGHT => IMG_H
        )
        port map (
            clock           => clock,
            reset           => reset,
            start           => start,
            filter_select   => filter_select,
            edge_enable     => edge_enable,
            border_mode     => border_mode,
            load_enable     => load_enable,
            load_address    => load_address,
            load_data       => load_data,
            ack             => ack,
            busy            => busy,
            out_read_enable => out_read_enable,
            out_address     => out_address,
            out_data        => out_data
        );

    watchdog : process
    begin
        wait for 500 ms;
        assert false
            report "TIMEOUT: simulation did not finish"
            severity failure;
        finish;
    end process watchdog;

    stimulus : process
        variable input_img    : image_t(0 to N-1);
        variable out_img      : image_t(0 to N-1);
        variable errors       : integer;
        variable total_errors : integer;
    begin
        -- 1. Read deterministic input image from hex file.
        load_hex_file(INPUT_FILE, N, input_img);

        -- 2. Reset.
        reset           <= '1';
        start           <= '0';
        filter_select   <= '0';
        edge_enable     <= '0';
        border_mode     <= '0';
        load_enable     <= '0';
        out_read_enable <= '0';
        wait for 5*CLK_PERIOD;
        reset <= '0';
        wait until falling_edge(clock);

        -- 3. Load the input image into the input RAM region.
        for i in 0 to N-1 loop
            wait until falling_edge(clock);
            load_address <= std_logic_vector(to_unsigned(INPUT_BASE + i, ADDR_WIDTH));
            load_data    <= std_logic_vector(to_unsigned(input_img(i), PIXEL_WIDTH));
            load_enable  <= '1';
            wait until rising_edge(clock);
        end loop;
        wait until falling_edge(clock);
        load_enable <= '0';

        total_errors := 0;

        -- 4. Sobel edge detection, zero padding.
        run_mode_test(MODE_EDGE, BORDER_ZERO, EDGE_ZERO_OUT,
                      IMG_W, IMG_H, N, input_img, out_img,
                      clock, start, filter_select, edge_enable, border_mode,
                      ack, out_read_enable, out_address, out_data, errors);
        assert errors = 0
            report "EDGE ZERO TEST FAILED with " & integer'image(errors) &
                   " mismatches"
            severity error;
        total_errors := total_errors + errors;

        -- 5. Sobel edge detection, replication padding.
        run_mode_test(MODE_EDGE, BORDER_REPLICATE, EDGE_REPL_OUT,
                      IMG_W, IMG_H, N, input_img, out_img,
                      clock, start, filter_select, edge_enable, border_mode,
                      ack, out_read_enable, out_address, out_data, errors);
        assert errors = 0
            report "EDGE REPLICATE TEST FAILED with " & integer'image(errors) &
                   " mismatches"
            severity error;
        total_errors := total_errors + errors;

        -- 6. Smoothening with replication padding.
        run_mode_test(MODE_SMOOTH, BORDER_REPLICATE, SMOOTH_REPL_OUT,
                      IMG_W, IMG_H, N, input_img, out_img,
                      clock, start, filter_select, edge_enable, border_mode,
                      ack, out_read_enable, out_address, out_data, errors);
        assert errors = 0
            report "SMOOTH REPLICATE TEST FAILED with " & integer'image(errors) &
                   " mismatches"
            severity error;
        total_errors := total_errors + errors;

        -- 7. Sharpening with replication padding.
        run_mode_test(MODE_SHARP, BORDER_REPLICATE, SHARP_REPL_OUT,
                      IMG_W, IMG_H, N, input_img, out_img,
                      clock, start, filter_select, edge_enable, border_mode,
                      ack, out_read_enable, out_address, out_data, errors);
        assert errors = 0
            report "SHARP REPLICATE TEST FAILED with " & integer'image(errors) &
                   " mismatches"
            severity error;
        total_errors := total_errors + errors;

        sim_done <= true;

        if total_errors = 0 then
            report "TEST PASSED: all " & integer'image(N) &
                   " pixels matched for edge and replication tests"
                severity warning;
            finish(0);
        else
            report "TEST FAILED: " & integer'image(total_errors) &
                   " total mismatches"
                severity error;
            finish(1);
        end if;
    end process;

end architecture sim;
