# Converts every results/*.hex file to a .pgm image. Keep it in the project root.
if {[file tail [pwd]] eq "sim"} {cd ..}
foreach hexfile [glob -nocomplain results/*.hex] {
    set f [open $hexfile r]
    set pixels {}
    foreach line [split [read $f] "\n"] {
        set line [string trim $line]
        if {$line ne ""} {lappend pixels [scan $line %x]}
    }
    close $f
    set n [llength $pixels]
    if {$n == 19200} {
        set w 160; set h 120
    } elseif {$n == 48} {
        set w 8; set h 6
    } else {
        echo "Skipped $hexfile: unexpected size ($n pixels)"
        continue
    }
    set out [open [file rootname $hexfile].pgm w]
    fconfigure $out -translation binary
    puts -nonewline $out "P5\n$w $h\n255\n"
    puts -nonewline $out [binary format c* $pixels]
    close $out
    echo "Wrote [file rootname $hexfile].pgm"
}
