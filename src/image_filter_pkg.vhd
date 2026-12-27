library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;

-- Shared constants and the golden reference model used by the testbench.
package image_filter_pkg is

    constant DEFAULT_IMAGE_WIDTH  : integer := 160;
    constant DEFAULT_IMAGE_HEIGHT : integer := 120;
    constant DEFAULT_IMAGE_SIZE   : integer := DEFAULT_IMAGE_WIDTH * DEFAULT_IMAGE_HEIGHT;

    -- Largest image Image_filter accepts.
    constant MAX_IMAGE_WIDTH  : integer := 160;
    constant MAX_IMAGE_HEIGHT : integer := 120;

    constant PIXEL_WIDTH : integer := 8;
    constant COEFF_WIDTH : integer := 9;
    constant ACC_WIDTH   : integer := 24;
    constant ADDR_WIDTH  : integer := 16;
    constant ROM_ADDR_WIDTH : integer := 6;

    -- RAM memory map: input image at 0, output image at 32768.
    constant INPUT_BASE  : integer := 0;
    constant OUTPUT_BASE : integer := 32768;

    -- ROM coefficient banks (9 coefficients per bank).
    -- The original banks keep their original addresses so the existing
    -- smoothening/sharpening datapath and tests are unchanged.
    constant SMOOTH_BASE   : integer := 0;
    constant SHARP_BASE    : integer := 16;
    constant SOBEL_GX_BASE : integer := 32;
    constant SOBEL_GY_BASE : integer := 48;

    -- Filter modes (latched at the start of an operation).
    constant MODE_SMOOTH : std_logic_vector(1 downto 0) := "00";
    constant MODE_SHARP  : std_logic_vector(1 downto 0) := "01";
    constant MODE_EDGE   : std_logic_vector(1 downto 0) := "10";

    -- Border handling (latched at the start of an operation).
    constant BORDER_ZERO      : std_logic := '0';
    constant BORDER_REPLICATE : std_logic := '1';

    -- Unsigned 8-bit grayscale image stored row-major.
    type image_t is array (natural range <>) of integer range 0 to 255;

    function clamp8(value : integer) return integer;

    -- Unified golden model: smooth, sharp or Sobel edge detection with
    -- selectable zero-padding or replication border handling.
    function ref_filter(
        img         : image_t;
        width       : integer;
        height      : integer;
        x           : integer;
        y           : integer;
        mode        : std_logic_vector(1 downto 0);
        border_mode : std_logic := BORDER_ZERO
    ) return integer;

    -- Backward-compatible wrapper used by the original testbench.
    function ref_convolution(
        img         : image_t;
        width       : integer;
        height      : integer;
        x           : integer;
        y           : integer;
        filter_sel  : std_logic;
        border_mode : std_logic := BORDER_ZERO
    ) return integer;

end package image_filter_pkg;

package body image_filter_pkg is

    function clamp8(value : integer) return integer is
    begin
        if value < 0 then
            return 0;
        elsif value > 255 then
            return 255;
        else
            return value;
        end if;
    end function clamp8;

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

    -- Golden model.  Sobel uses the classic kernels
    --   Gx = -1  0  1      Gy = -1 -2 -1
    --        -2  0  2            0  0  0
    --        -1  0  1            1  2  1
    -- and the |Gx| + |Gy| magnitude approximation, followed by clamp8.
    function ref_filter(
        img         : image_t;
        width       : integer;
        height      : integer;
        x           : integer;
        y           : integer;
        mode        : std_logic_vector(1 downto 0);
        border_mode : std_logic := BORDER_ZERO
    ) return integer is
        variable sum : integer;
        variable gx  : integer;
        variable gy  : integer;
        variable px  : integer;
        variable py  : integer;
        variable p   : integer;
    begin
        if mode = MODE_EDGE then
            gx := 0;
            gy := 0;
            for tap in 0 to 8 loop
                px := x + (tap mod 3) - 1;
                py := y + (tap / 3) - 1;
                if border_mode = BORDER_REPLICATE then
                    px := clamp_coord(px, 0, width - 1);
                    py := clamp_coord(py, 0, height - 1);
                end if;
                if (px >= 0) and (px < width) and (py >= 0) and (py < height) then
                    p := img(py * width + px);
                    case tap is
                        when 0 =>
                            gx := gx - p;
                            gy := gy - p;
                        when 1 =>
                            gy := gy - 2 * p;
                        when 2 =>
                            gx := gx + p;
                            gy := gy - p;
                        when 3 =>
                            gx := gx - 2 * p;
                        when 4 =>
                            null;
                        when 5 =>
                            gx := gx + 2 * p;
                        when 6 =>
                            gx := gx - p;
                            gy := gy + p;
                        when 7 =>
                            gy := gy + 2 * p;
                        when 8 =>
                            gx := gx + p;
                            gy := gy + p;
                        when others =>
                            null;
                    end case;
                end if;
            end loop;
            return clamp8(abs(gx) + abs(gy));
        else
            sum := 0;
            for tap in 0 to 8 loop
                px := x + (tap mod 3) - 1;
                py := y + (tap / 3) - 1;
                if border_mode = BORDER_REPLICATE then
                    px := clamp_coord(px, 0, width - 1);
                    py := clamp_coord(py, 0, height - 1);
                end if;
                if (px >= 0) and (px < width) and (py >= 0) and (py < height) then
                    p := img(py * width + px);
                    if mode = MODE_SMOOTH then
                        sum := sum + p;
                    else
                        case tap is
                            when 0 => null;
                            when 1 => sum := sum - p;
                            when 2 => null;
                            when 3 => sum := sum - p;
                            when 4 => sum := sum + 5 * p;
                            when 5 => sum := sum - p;
                            when 6 => null;
                            when 7 => sum := sum - p;
                            when 8 => null;
                            when others => null;
                        end case;
                    end if;
                end if;
            end loop;
            if mode = MODE_SMOOTH then
                sum := sum / 9;
            end if;
            return clamp8(sum);
        end if;
    end function ref_filter;

    function ref_convolution(
        img         : image_t;
        width       : integer;
        height      : integer;
        x           : integer;
        y           : integer;
        filter_sel  : std_logic;
        border_mode : std_logic := BORDER_ZERO
    ) return integer is
    begin
        if filter_sel = '0' then
            return ref_filter(img, width, height, x, y, MODE_SMOOTH, border_mode);
        else
            return ref_filter(img, width, height, x, y, MODE_SHARP, border_mode);
        end if;
    end function ref_convolution;

end package body image_filter_pkg;