library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;

-- Constants shared by the hardware and the testbenches.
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

end package image_filter_pkg;