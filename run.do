onerror {resume}
if {[file exists work]} {vdel -lib work -all}
vlib work

# compile in dependency order
set order {src/image_filter_pkg.vhd src/MAC.vhd src/ROM_64x9.vhd src/RAM_64Kx8.vhd src/Image_filter.vhd tb/tb_pkg.vhd tb/tb_features.vhd}
foreach f [glob -nocomplain tb/*.vhd] {
    if {[lsearch -nocase $order $f] < 0} {lappend order $f}
}
foreach f $order {vcom -2008 $f}

# find testbenches
# run only the testbench named on the command line
if {$argc == 0} {
    echo "Usage: do run.do tb_features_small"
} else {
    vsim -voptargs=+acc work.$1
    onfinish stop
    add wave sim:/$1/*
    run -all
    wave zoom full
}