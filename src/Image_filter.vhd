library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;
use work.image_filter_pkg.all;

-- Top level of the QQVGA (160x120) 8-bit grayscale image filter.
--
-- Data path:
--   Input RAM -> 3x3 sliding window -> coefficient ROM -> MAC
--             -> normalisation / gradient magnitude -> saturation -> Output RAM
--   For Sobel, a second ROM and MAC compute Gy while the first compute Gx.
--
-- Start is rising-edge triggered.  Ack is asserted when the whole image
-- has been written and stays asserted until the next Start (or reset).
-- Busy and Ack are never high at the same time.
--
-- Phase 3 additions (all sampled on the clock edge that accepts Start):
--   edge_enable = '1' selects Sobel edge detection (overrides filter_select).
--   border_mode = '0' zero padding, '1' replication padding.
entity Image_filter is
    generic (
        -- A value outside the range stops elaboration with an error.
        IMAGE_WIDTH  : integer range 1 to MAX_IMAGE_WIDTH  := DEFAULT_IMAGE_WIDTH;
        IMAGE_HEIGHT : integer range 1 to MAX_IMAGE_HEIGHT := DEFAULT_IMAGE_HEIGHT
    );
    port (
        clock           : in  std_logic;
        reset           : in  std_logic;
        start           : in  std_logic;
        filter_select   : in  std_logic;  -- '0' = smoothening, '1' = sharpening
        edge_enable     : in  std_logic;  -- '1' = Sobel edge detection
        border_mode     : in  std_logic;  -- '0' = zero padding, '1' = replication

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

    signal mode_reg   : std_logic_vector(1 downto 0) := MODE_SMOOTH;
    signal border_reg : std_logic := BORDER_ZERO;
    signal coeff_base : integer range 0 to SOBEL_GY_BASE;  -- follows mode_reg
    signal start_prev : std_logic := '0';
    signal ack_reg    : std_logic := '0';

    -- Describe the read issued on the previous clock (data is on ram_dout now).
    signal rd_valid  : std_logic := '0';
    signal rd_first  : std_logic := '0';
    signal rd_inside : std_logic := '0';

    signal acc      : signed(ACC_WIDTH-1 downto 0);
    signal acc_gy   : signed(ACC_WIDTH-1 downto 0);  -- Sobel Gy sum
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

    -- Second ROM and MAC, used for Sobel Gy.
    signal rom_gy_addr  : std_logic_vector(ROM_ADDR_WIDTH-1 downto 0) := (others => '0');
    signal rom_gy_dout  : std_logic_vector(COEFF_WIDTH-1 downto 0);
    signal mac_coeff_gy : signed(COEFF_WIDTH-1 downto 0) := (others => '0');

    -- Row/column offset of each tap in the 3x3 window (no divider needed).
    type offset_t is array (0 to 8) of integer range -1 to 1;
    constant TAP_ROW_OFS : offset_t := (-1, -1, -1,  0, 0, 0,  1, 1, 1);
    constant TAP_COL_OFS : offset_t := (-1,  0,  1, -1, 0, 1, -1, 0, 1);

    function tap_row(t : integer) return integer is
    begin
        return TAP_ROW_OFS(t);
    end function tap_row;

    function tap_col(t : integer) return integer is
    begin
        return TAP_COL_OFS(t);
    end function tap_col;

    function in_bounds(px : integer; py : integer) return boolean is
    begin
        return (px >= 0) and (px < IMAGE_WIDTH) and (py >= 0) and (py < IMAGE_HEIGHT);
    end function in_bounds;

    function window_addr(xv : integer; yv : integer; t : integer) return integer is
    begin
        return (yv + tap_row(t)) * IMAGE_WIDTH + (xv + tap_col(t));
    end function window_addr;

    function clamp_coord(value : integer; lo : integer; hi : integer) return integer is
    begin
        if value < lo then
            return lo;
        elsif value > hi then
            return hi;
        else
            return value;
        end if;
    end function clamp_coord;

    function clamped_addr(xv : integer; yv : integer; t : integer) return integer is
        variable cx : integer;
        variable cy : integer;
    begin
        cx := clamp_coord(xv + tap_col(t), 0, IMAGE_WIDTH - 1);
        cy := clamp_coord(yv + tap_row(t), 0, IMAGE_HEIGHT - 1);
        return cy * IMAGE_WIDTH + cx;
    end function clamped_addr;

begin

    -- ROM bank of the first MAC (the second MAC always reads Gy).
    coeff_base <= SOBEL_GX_BASE when mode_reg = MODE_EDGE else
                  SHARP_BASE    when mode_reg = MODE_SHARP else
                  SMOOTH_BASE;

    -- ------------------------------------------------------------------
    -- Control FSM and counters
    -- ------------------------------------------------------------------
    process (clock, reset)
    begin
        if reset = '1' then
            state      <= IDLE;
            x          <= 0;
            y          <= 0;
            tap        <= 0;
            mode_reg   <= MODE_SMOOTH;
            border_reg <= BORDER_ZERO;
            start_prev <= '0';
            ack_reg    <= '0';
            norm_reg   <= (others => '0');
            sat_reg    <= (others => '0');
            rd_valid   <= '0';
            rd_first   <= '0';
            rd_inside  <= '0';

        elsif rising_edge(clock) then
            start_prev <= start;

            rd_valid  <= '0';
            rd_first  <= '0';
            rd_inside <= '0';
            if state = FETCH then
                rd_valid <= '1';
                if tap = 0 then
                    rd_first <= '1';
                end if;
                if (border_reg = BORDER_REPLICATE) or
                   in_bounds(x + tap_col(tap), y + tap_row(tap)) then
                    rd_inside <= '1';
                end if;
            end if;

            case state is
                -- DONE is the resting state after an image; it accepts a
                -- new Start exactly like IDLE.
                when IDLE | DONE =>
                    if (start = '1') and (start_prev = '0') then
                        ack_reg <= '0';
                        x       <= 0;
                        y       <= 0;
                        tap     <= 0;
                        if edge_enable = '1' then
                            mode_reg <= MODE_EDGE;
                        elsif filter_select = '1' then
                            mode_reg <= MODE_SHARP;
                        else
                            mode_reg <= MODE_SMOOTH;
                        end if;
                        border_reg <= border_mode;
                        state      <= FETCH;
                    end if;

                -- One read per clock; the MAC runs one clock behind.
                when FETCH =>
                    if tap = 8 then
                        state <= MAC_WAIT;
                    else
                        tap <= tap + 1;
                    end if;

                -- Drain: the ninth pixel is accumulated here.
                when MAC_WAIT =>
                    state <= NORMALIZE;

                when NORMALIZE =>
                    if mode_reg = MODE_EDGE then
                        -- |Gx| + |Gy|: both sums are ready together.
                        norm_reg <= abs(acc) + abs(acc_gy);
                        state    <= SATURATE;
                    elsif mode_reg = MODE_SMOOTH then
                        -- acc / 9 as multiply and shift.  Exact (truncating)
                        -- for 0 .. 2295, the full range of a 3x3 sum of pixels.
                        norm_reg <= signed(resize(shift_right(
                            unsigned(acc(11 downto 0)) * to_unsigned(1821, 11),
                            14), ACC_WIDTH));
                        state    <= SATURATE;
                    else
                        norm_reg <= acc;
                        state    <= SATURATE;
                    end if;

                -- Hardware saturation / clipping.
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
                    tap  <= 0;
                    if x = IMAGE_WIDTH-1 then
                        x <= 0;
                        if y = IMAGE_HEIGHT-1 then
                            ack_reg <= '1';
                            state   <= DONE;
                        else
                            y     <= y + 1;
                            state <= FETCH;
                        end if;
                    else
                        x     <= x + 1;
                        state <= FETCH;
                    end if;

                when others =>
                    state <= IDLE;
            end case;
        end if;
    end process;

    -- ------------------------------------------------------------------
    -- Datapath control (combinational)
    -- ------------------------------------------------------------------
    process (state, x, y, tap, coeff_base, border_reg, sat_reg, ram_dout, rom_dout,
             rom_gy_dout, rd_valid, rd_first, rd_inside)
    begin
        proc_addr  <= (others => '0');
        proc_din   <= (others => '0');
        proc_we    <= '0';
        proc_re    <= '0';
        rom_addr   <= (others => '0');
        rom_re     <= '0';
        rom_gy_addr  <= (others => '0');
        mac_coeff_gy <= (others => '0');
        mac_clear  <= '0';
        mac_enable <= '0';
        mac_pixel  <= (others => '0');
        mac_coeff  <= (others => '0');

        case state is
            when FETCH =>
                -- Address of the current tap of the 3x3 window.
                if border_reg = BORDER_REPLICATE then
                    proc_addr <= std_logic_vector(
                        to_unsigned(clamped_addr(x, y, tap), ADDR_WIDTH));
                elsif in_bounds(x + tap_col(tap), y + tap_row(tap)) then
                    proc_addr <= std_logic_vector(
                        to_unsigned(window_addr(x, y, tap), ADDR_WIDTH));
                else
                    proc_addr <= (others => '0');
                end if;
                proc_re  <= '1';
                rom_addr <= std_logic_vector(
                    to_unsigned(coeff_base + tap, ROM_ADDR_WIDTH));
                rom_re   <= '1';
                rom_gy_addr <= std_logic_vector(
                    to_unsigned(SOBEL_GY_BASE + tap, ROM_ADDR_WIDTH));

            when WRITE =>
                proc_addr <= std_logic_vector(
                    to_unsigned(OUTPUT_BASE + y * IMAGE_WIDTH + x, ADDR_WIDTH));
                proc_din  <= std_logic_vector(sat_reg);
                proc_we   <= '1';

            when others =>
                null;
        end case;

        -- MAC input: the pixel and coefficient read on the previous clock.
        -- Out-of-bounds taps feed 0 (rd_inside = '0'); with replication the
        -- address was already clamped, so every tap counts as inside.
        if rd_valid = '1' then
            if rd_inside = '1' then
                mac_pixel <= unsigned(ram_dout);
            end if;
            mac_coeff  <= signed(rom_dout);
            mac_coeff_gy <= signed(rom_gy_dout);
            mac_clear  <= rd_first;
            mac_enable <= not rd_first;
        end if;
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

    rom_inst : entity work.ROM_64x9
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

    rom_gy_inst : entity work.ROM_64x9
        port map (
            clock       => clock,
            read_enable => rom_re,
            address     => rom_gy_addr,
            data_out    => rom_gy_dout
        );

    mac_gy_inst : entity work.MAC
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
            coeff   => mac_coeff_gy,
            acc_out => acc_gy
        );

end architecture rtl;