library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;
use work.image_filter_pkg.all;

-- Top level of the QQVGA (160x120) 8-bit grayscale image filter.
--
-- Data path:
--   Input RAM -> 3x3 sliding window -> coefficient ROM -> MAC
--             -> normalisation -> saturation/clipping -> Output RAM
--
-- Start is rising-edge triggered.  Ack is asserted when the whole image
-- has been written and stays asserted until the next Start (or reset).
entity Image_filter is
    generic (
        IMAGE_WIDTH  : integer := DEFAULT_IMAGE_WIDTH;
        IMAGE_HEIGHT : integer := DEFAULT_IMAGE_HEIGHT
    );
    port (
        clock           : in  std_logic;
        reset           : in  std_logic;
        start           : in  std_logic;
        filter_select   : in  std_logic;  -- '0' = smoothening, '1' = sharpening

        -- Image load interface (used by the testbench / host to fill RAM).
        load_enable     : in  std_logic;
        load_address    : in  std_logic_vector(ADDR_WIDTH-1 downto 0);
        load_data       : in  std_logic_vector(PIXEL_WIDTH-1 downto 0);

        ack             : out std_logic;
        busy            : out std_logic;

        -- Output read interface (synchronous read, one clock latency).
        out_read_enable : in  std_logic;
        out_address     : in  std_logic_vector(ADDR_WIDTH-1 downto 0);
        out_data        : out std_logic_vector(PIXEL_WIDTH-1 downto 0)
    );
end entity Image_filter;

architecture rtl of Image_filter is

    type state_t is (
        IDLE,
        INIT,
        FETCH,
        MAC_WAIT,
        NORMALIZE,
        SATURATE,
        WRITE,
        NEXT_PIXEL,
        DONE
    );
    signal state : state_t := IDLE;

    signal x   : integer range 0 to IMAGE_WIDTH-1  := 0;
    signal y   : integer range 0 to IMAGE_HEIGHT-1 := 0;
    signal tap : integer range 0 to 8              := 0;

    signal filter_sel_reg : std_logic := '0';
    signal coeff_base     : integer range 0 to SHARP_BASE := SMOOTH_BASE;
    signal start_prev     : std_logic := '0';
    signal ack_reg        : std_logic := '0';

    signal acc      : signed(ACC_WIDTH-1 downto 0);
    signal norm_reg : signed(ACC_WIDTH-1 downto 0) := (others => '0');
    signal sat_reg  : unsigned(PIXEL_WIDTH-1 downto 0) := (others => '0');

    signal proc_addr : std_logic_vector(ADDR_WIDTH-1 downto 0) := (others => '0');
    signal proc_din  : std_logic_vector(PIXEL_WIDTH-1 downto 0) := (others => '0');
    signal proc_we   : std_logic := '0';
    signal proc_re   : std_logic := '0';

    signal rom_addr : std_logic_vector(ROM_ADDR_WIDTH-1 downto 0) := (others => '0');
    signal rom_re   : std_logic := '0';

    signal mac_clear  : std_logic := '0';
    signal mac_enable : std_logic := '0';
    signal mac_pixel  : unsigned(PIXEL_WIDTH-1 downto 0) := (others => '0');
    signal mac_coeff  : signed(COEFF_WIDTH-1 downto 0) := (others => '0');

    signal ram_addr : std_logic_vector(ADDR_WIDTH-1 downto 0) := (others => '0');
    signal ram_din  : std_logic_vector(PIXEL_WIDTH-1 downto 0) := (others => '0');
    signal ram_we   : std_logic := '0';
    signal ram_re   : std_logic := '0';
    signal ram_dout : std_logic_vector(PIXEL_WIDTH-1 downto 0);

    signal rom_dout : std_logic_vector(COEFF_WIDTH-1 downto 0);

    function tap_row(t : integer) return integer is
    begin
        return (t / 3) - 1;
    end function tap_row;

    function tap_col(t : integer) return integer is
    begin
        return (t mod 3) - 1;
    end function tap_col;

    function in_bounds(px : integer; py : integer) return boolean is
    begin
        return (px >= 0) and (px < IMAGE_WIDTH) and (py >= 0) and (py < IMAGE_HEIGHT);
    end function in_bounds;

    function window_addr(xv : integer; yv : integer; t : integer) return integer is
    begin
        return (yv + tap_row(t)) * IMAGE_WIDTH + (xv + tap_col(t));
    end function window_addr;

begin

    -- ------------------------------------------------------------------
    -- Control FSM and counters
    -- ------------------------------------------------------------------
    process (clock, reset)
    begin
        if reset = '1' then
            state          <= IDLE;
            x              <= 0;
            y              <= 0;
            tap            <= 0;
            filter_sel_reg <= '0';
            coeff_base     <= SMOOTH_BASE;
            start_prev     <= '0';
            ack_reg        <= '0';
            norm_reg       <= (others => '0');
            sat_reg        <= (others => '0');

        elsif rising_edge(clock) then
            start_prev <= start;

            case state is
                when IDLE =>
                    if (start = '1') and (start_prev = '0') then
                        state <= INIT;
                    end if;

                when INIT =>
                    ack_reg        <= '0';
                    x              <= 0;
                    y              <= 0;
                    tap            <= 0;
                    filter_sel_reg <= filter_select;
                    if filter_select = '0' then
                        coeff_base <= SMOOTH_BASE;
                    else
                        coeff_base <= SHARP_BASE;
                    end if;
                    state <= FETCH;

                when FETCH =>
                    state <= MAC_WAIT;

                when MAC_WAIT =>
                    if tap = 8 then
                        state <= NORMALIZE;
                    else
                        tap   <= tap + 1;
                        state <= FETCH;
                    end if;

                when NORMALIZE =>
                    if filter_sel_reg = '0' then
                        -- Deterministic integer division by 9 (truncation).
                        norm_reg <= to_signed(to_integer(acc) / 9, ACC_WIDTH);
                    else
                        norm_reg <= acc;
                    end if;
                    state <= SATURATE;

                -- Phase 2 innovation: hardware saturation / clipping.
                when SATURATE =>
                    if norm_reg < 0 then
                        sat_reg <= (others => '0');
                    elsif norm_reg > 255 then
                        sat_reg <= (others => '1');
                    else
                        sat_reg <= unsigned(norm_reg(PIXEL_WIDTH-1 downto 0));
                    end if;
                    state <= WRITE;

                when WRITE =>
                    state <= NEXT_PIXEL;

                when NEXT_PIXEL =>
                    tap <= 0;
                    if x = IMAGE_WIDTH-1 then
                        x <= 0;
                        if y = IMAGE_HEIGHT-1 then
                            state <= DONE;
                        else
                            y     <= y + 1;
                            state <= FETCH;
                        end if;
                    else
                        x     <= x + 1;
                        state <= FETCH;
                    end if;

                when DONE =>
                    ack_reg <= '1';
                    state   <= IDLE;

                when others =>
                    state <= IDLE;
            end case;
        end if;
    end process;

    -- ------------------------------------------------------------------
    -- Datapath control (combinational)
    -- ------------------------------------------------------------------
    process (state, x, y, tap, coeff_base, sat_reg, ram_dout, rom_dout)
    begin
        proc_addr  <= (others => '0');
        proc_din   <= (others => '0');
        proc_we    <= '0';
        proc_re    <= '0';
        rom_addr   <= (others => '0');
        rom_re     <= '0';
        mac_clear  <= '0';
        mac_enable <= '0';
        mac_pixel  <= (others => '0');
        mac_coeff  <= (others => '0');

        case state is
            when FETCH =>
                -- Address of the current tap of the 3x3 window.
                if in_bounds(x + tap_col(tap), y + tap_row(tap)) then
                    proc_addr <= std_logic_vector(
                        to_unsigned(window_addr(x, y, tap), ADDR_WIDTH));
                else
                    proc_addr <= (others => '0');
                end if;
                proc_re  <= '1';
                rom_addr <= std_logic_vector(
                    to_unsigned(coeff_base + tap, ROM_ADDR_WIDTH));
                rom_re   <= '1';

            when MAC_WAIT =>
                -- Zero padding: out-of-bounds pixels are forced to 0.
                if in_bounds(x + tap_col(tap), y + tap_row(tap)) then
                    mac_pixel <= unsigned(ram_dout);
                else
                    mac_pixel <= (others => '0');
                end if;
                mac_coeff <= signed(rom_dout);
                if tap = 0 then
                    mac_clear <= '1';
                else
                    mac_enable <= '1';
                end if;

            when WRITE =>
                proc_addr <= std_logic_vector(
                    to_unsigned(OUTPUT_BASE + y * IMAGE_WIDTH + x, ADDR_WIDTH));
                proc_din  <= std_logic_vector(sat_reg);
                proc_we   <= '1';

            when others =>
                null;
        end case;
    end process;

    -- ------------------------------------------------------------------
    -- RAM port arbitration: load > processing > output read
    -- ------------------------------------------------------------------
    process (load_enable, load_address, load_data, out_read_enable, out_address,
             state, proc_addr, proc_din, proc_we, proc_re)
    begin
        ram_addr <= (others => '0');
        ram_din  <= (others => '0');
        ram_we   <= '0';
        ram_re   <= '0';

        if (load_enable = '1') and ((state = IDLE) or (state = DONE)) then
            ram_addr <= load_address;
            ram_din  <= load_data;
            ram_we   <= '1';
        elsif (state /= IDLE) and (state /= DONE) then
            ram_addr <= proc_addr;
            ram_din  <= proc_din;
            ram_we   <= proc_we;
            ram_re   <= proc_re;
        elsif out_read_enable = '1' then
            ram_addr <= out_address;
            ram_re   <= '1';
        end if;
    end process;

    ack      <= ack_reg;
    busy     <= '0' when (state = IDLE) or (state = DONE) else '1';
    out_data <= ram_dout;

    -- ------------------------------------------------------------------
    -- Sub-module instances
    -- ------------------------------------------------------------------
    ram_inst : entity work.RAM_64Kx8
        port map (
            clock        => clock,
            read_enable  => ram_re,
            write_enable => ram_we,
            address      => ram_addr,
            data_in      => ram_din,
            data_out     => ram_dout
        );

    rom_inst : entity work.ROM_32x9
        port map (
            clock       => clock,
            read_enable => rom_re,
            address     => rom_addr,
            data_out    => rom_dout
        );

    mac_inst : entity work.MAC
        generic map (
            PIXEL_WIDTH => PIXEL_WIDTH,
            COEFF_WIDTH => COEFF_WIDTH,
            ACC_WIDTH   => ACC_WIDTH
        )
        port map (
            clock   => clock,
            reset   => reset,
            clear   => mac_clear,
            enable  => mac_enable,
            pixel   => mac_pixel,
            coeff   => mac_coeff,
            acc_out => acc
        );

end architecture rtl;
