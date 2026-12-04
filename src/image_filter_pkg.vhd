library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;

-- Shared constants and the golden reference model used by the testbench.
package image_filter_pkg is

    constant DEFAULT_IMAGE_WIDTH  : integer := 160;
    constant DEFAULT_IMAGE_HEIGHT : integer := 120;
    constant DEFAULT_IMAGE_SIZE   : integer := DEFAULT_IMAGE_WIDTH * DEFAULT_IMAGE_HEIGHT;

    constant PIXEL_WIDTH : integer := 8;
    constant COEFF_WIDTH : integer := 9;
    constant ACC_WIDTH   : integer := 24;
    constant ADDR_WIDTH  : integer := 16;
    constant ROM_ADDR_WIDTH : integer := 5;

    -- RAM memory map: input image at 0, output image at 32768.
    constant INPUT_BASE  : integer := 0;
    constant OUTPUT_BASE : integer := 32768;

    -- ROM coefficient banks: smoothing at 0, sharpening at 16.
    constant SMOOTH_BASE : integer := 0;
    constant SHARP_BASE  : integer := 16;

    -- Unsigned 8-bit grayscale image stored row-major.
    type image_t is array (natural range <>) of integer range 0 to 255;

    function clamp8(value : integer) return integer;

    function ref_convolution(
        img        : image_t;
        width      : integer;
        height     : integer;
        x          : integer;
        y          : integer;
        filter_sel : std_logic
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

    -- Golden model: 3x3 convolution with zero padding, smoothing
    -- normalisation by 9 (integer truncation) and output saturation.
    function ref_convolution(
        img        : image_t;
        width      : integer;
        height     : integer;
        x          : integer;
        y          : integer;
        filter_sel : std_logic
    ) return integer is
        variable sum  : integer;
        variable px   : integer;
        variable py   : integer;
        variable c    : integer;
    begin
        sum := 0;

        for tap in 0 to 8 loop
            px := x + (tap mod 3) - 1;
            py := y + (tap / 3) - 1;

            if filter_sel = '0' then
                c := 1;
            else
                case tap is
                    when 0 => c := 0;
                    when 1 => c := -1;
                    when 2 => c := 0;
                    when 3 => c := -1;
                    when 4 => c := 5;
                    when 5 => c := -1;
                    when 6 => c := 0;
                    when 7 => c := -1;
                    when 8 => c := 0;
                    when others => c := 0;
                end case;
            end if;

            if (px >= 0) and (px < width) and (py >= 0) and (py < height) then
                sum := sum + img(py * width + px) * c;
            end if;
        end loop;

        if filter_sel = '0' then
            sum := sum / 9;
        end if;

        return clamp8(sum);
    end function ref_convolution;

end package body image_filter_pkg;
