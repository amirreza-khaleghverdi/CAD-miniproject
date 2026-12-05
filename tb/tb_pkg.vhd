library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;
use IEEE.std_logic_textio.all;
use std.textio.all;
use work.image_filter_pkg.all;

-- Testbench helper package: hex image I/O, automatic comparison against
-- the golden model, and the per-filter start/ack/read sequence.
package tb_pkg is

    procedure load_hex_file(
        constant filename : in    string;
        constant count    : in    integer;
        variable img      : inout image_t
    );

    procedure write_hex_file(
        constant filename : in  string;
        constant count    : in  integer;
        variable img      : in  image_t
    );

    procedure run_filter_test(
        constant filter_sel    : in    std_logic;
        constant filename      : in    string;
        constant width         : in    integer;
        constant height        : in    integer;
        constant count         : in    integer;
        variable input_img     : in    image_t;
        variable out_img       : inout image_t;
        signal   clock         : in    std_logic;
        signal   start         : out   std_logic;
        signal   filter_select : out   std_logic;
        signal   ack           : in    std_logic;
        signal   out_read_enable : out std_logic;
        signal   out_address   : out   std_logic_vector(ADDR_WIDTH-1 downto 0);
        signal   out_data      : in    std_logic_vector(PIXEL_WIDTH-1 downto 0);
        variable errors        : out   integer
    );

    procedure run_mode_test(
        constant mode            : in    std_logic_vector(1 downto 0);
        constant border          : in    std_logic;
        constant filename        : in    string;
        constant width           : in    integer;
        constant height          : in    integer;
        constant count           : in    integer;
        variable input_img       : in    image_t;
        variable out_img         : inout image_t;
        signal   clock           : in    std_logic;
        signal   start           : out   std_logic;
        signal   filter_select   : out   std_logic;
        signal   edge_enable     : out   std_logic;
        signal   border_mode     : out   std_logic;
        signal   ack             : in    std_logic;
        signal   out_read_enable : out   std_logic;
        signal   out_address     : out   std_logic_vector(ADDR_WIDTH-1 downto 0);
        signal   out_data        : in    std_logic_vector(PIXEL_WIDTH-1 downto 0);
        variable errors          : out   integer
    );

end package tb_pkg;

package body tb_pkg is

    procedure load_hex_file(
        constant filename : in    string;
        constant count    : in    integer;
        variable img      : inout image_t
    ) is
        file     f    : text open read_mode is filename;
        variable l    : line;
        variable v    : std_logic_vector(PIXEL_WIDTH-1 downto 0);
        variable good : boolean;
    begin
        for i in 0 to count-1 loop
            readline(f, l);
            hread(l, v, good);
            assert good
                report "Hex read error in " & filename
                severity failure;
            img(i) := to_integer(unsigned(v));
        end loop;
        file_close(f);
    end procedure load_hex_file;

    procedure write_hex_file(
        constant filename : in  string;
        constant count    : in  integer;
        variable img      : in  image_t
    ) is
        file     f : text open write_mode is filename;
        variable l : line;
    begin
        for i in 0 to count-1 loop
            hwrite(l, std_logic_vector(to_unsigned(img(i), PIXEL_WIDTH)));
            writeline(f, l);
        end loop;
        file_close(f);
    end procedure write_hex_file;

    procedure run_filter_test(
        constant filter_sel    : in    std_logic;
        constant filename      : in    string;
        constant width         : in    integer;
        constant height        : in    integer;
        constant count         : in    integer;
        variable input_img     : in    image_t;
        variable out_img       : inout image_t;
        signal   clock         : in    std_logic;
        signal   start         : out   std_logic;
        signal   filter_select : out   std_logic;
        signal   ack           : in    std_logic;
        signal   out_read_enable : out std_logic;
        signal   out_address   : out   std_logic_vector(ADDR_WIDTH-1 downto 0);
        signal   out_data      : in    std_logic_vector(PIXEL_WIDTH-1 downto 0);
        variable errors        : out   integer
    ) is
        variable actual   : integer;
        variable expected : integer;
    begin
        errors := 0;
        filter_select <= filter_sel;

        -- Rising edge on start; keep it high for one clock.
        wait until falling_edge(clock);
        start <= '1';
        wait until rising_edge(clock);
        wait until falling_edge(clock);
        start <= '0';

        -- Ack is cleared in INIT and raised again in DONE.
        -- Use an explicit level check because "wait until ack='0'" would
        -- block forever when ack is already low (it waits for an event).
        if ack /= '0' then
            wait until ack = '0';
        end if;
        wait until ack = '1';

        -- Read back every output pixel and compare with the golden model.
        wait until falling_edge(clock);
        out_read_enable <= '1';
        for i in 0 to count-1 loop
            out_address <= std_logic_vector(to_unsigned(OUTPUT_BASE + i, ADDR_WIDTH));
            wait until rising_edge(clock);
            wait for 1 ns;
            actual := to_integer(unsigned(out_data));
            out_img(i) := actual;

            expected := ref_convolution(
                input_img, width, height,
                i mod width, i / width, filter_sel);

            if actual /= expected then
                errors := errors + 1;
                if errors <= 10 then
                    report "Mismatch at pixel " & integer'image(i) &
                           " (x=" & integer'image(i mod width) &
                           ", y=" & integer'image(i / width) & ")" &
                           " expected " & integer'image(expected) &
                           " got " & integer'image(actual)
                        severity error;
                end if;
            end if;

            wait until falling_edge(clock);
        end loop;
        out_read_enable <= '0';

        write_hex_file(filename, count, out_img);

        if filter_sel = '0' then
            report "Smoothening filter: " & integer'image(errors) &
                   " mismatches out of " & integer'image(count)
                severity note;
        else
            report "Sharpening filter: " & integer'image(errors) &
                   " mismatches out of " & integer'image(count)
                severity note;
        end if;
    end procedure run_filter_test;

    -- Generalized runner for the Phase 3 modes: Sobel edge detection and
    -- replication border handling, plus the original filters with any border
    -- mode.  The reference is the shared ref_filter golden model.
    procedure run_mode_test(
        constant mode            : in    std_logic_vector(1 downto 0);
        constant border          : in    std_logic;
        constant filename        : in    string;
        constant width           : in    integer;
        constant height          : in    integer;
        constant count           : in    integer;
        variable input_img       : in    image_t;
        variable out_img         : inout image_t;
        signal   clock           : in    std_logic;
        signal   start           : out   std_logic;
        signal   filter_select   : out   std_logic;
        signal   edge_enable     : out   std_logic;
        signal   border_mode     : out   std_logic;
        signal   ack             : in    std_logic;
        signal   out_read_enable : out   std_logic;
        signal   out_address     : out   std_logic_vector(ADDR_WIDTH-1 downto 0);
        signal   out_data        : in    std_logic_vector(PIXEL_WIDTH-1 downto 0);
        variable errors          : out   integer
    ) is
        variable actual   : integer;
        variable expected : integer;
    begin
        errors := 0;

        if mode = MODE_EDGE then
            filter_select <= '0';
            edge_enable   <= '1';
        elsif mode = MODE_SHARP then
            filter_select <= '1';
            edge_enable   <= '0';
        else
            filter_select <= '0';
            edge_enable   <= '0';
        end if;
        border_mode <= border;

        -- Rising edge on start; keep it high for one clock.
        wait until falling_edge(clock);
        start <= '1';
        wait until rising_edge(clock);
        wait until falling_edge(clock);
        start <= '0';

        -- Ack is cleared in INIT and raised again in DONE.
        if ack /= '0' then
            wait until ack = '0';
        end if;
        wait until ack = '1';

        -- Read back every output pixel and compare with the golden model.
        wait until falling_edge(clock);
        out_read_enable <= '1';
        for i in 0 to count-1 loop
            out_address <= std_logic_vector(to_unsigned(OUTPUT_BASE + i, ADDR_WIDTH));
            wait until rising_edge(clock);
            wait for 1 ns;
            actual := to_integer(unsigned(out_data));
            out_img(i) := actual;

            expected := ref_filter(
                input_img, width, height,
                i mod width, i / width, mode, border);

            if actual /= expected then
                errors := errors + 1;
                if errors <= 10 then
                    report "Mismatch at pixel " & integer'image(i) &
                           " (x=" & integer'image(i mod width) &
                           ", y=" & integer'image(i / width) & ")" &
                           " expected " & integer'image(expected) &
                           " got " & integer'image(actual)
                        severity error;
                end if;
            end if;

            wait until falling_edge(clock);
        end loop;
        out_read_enable <= '0';

        write_hex_file(filename, count, out_img);

        report "Mode test: " & integer'image(errors) &
               " mismatches out of " & integer'image(count)
            severity note;
    end procedure run_mode_test;

end package body tb_pkg;
