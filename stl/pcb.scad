// Rainbow Music Pegasus PCB, for cutting its mount into the horse.
//
// Dimensions come from pcb/rainbow-music-pegasus.kicad_pcb (Edge.Cuts) and
// the KiCad 3D models; the part envelopes are in pcb-parts.scad, generated
// by gen-pcb-parts.py.
//
// Board frame: origin at the bottom-left corner of the outline (the USB end),
// x along the LED strip, y across it, z = 0 on the bottom face.
//
// pcb_mould() is the negative: the board, every part on both sides, and
// channels out of the horse for the USB plug, the slide switch and the mic.
// Subtract it from the horse in Blender.  Rendering this file draws it, turned
// so the board stands on edge (board x -> Y, board y -> Z, thickness -> X)
// as the earlier pcb.stl was.

include <pcb-parts.scad>;

$fn = 100;

// Board, from Edge.Cuts
pcb_w = 151;        // overall length
pcb_l = 31;         // overall width (logic end)
pcb_h = 1.6;        // thickness
strip_l = 9;        // width of the LED strip
arc_c = [41.5, 9];  // centre of the 22 mm corner radius
arc_r = 22;

// LEDs (D1, D3 ... D23 on top; D2 ... D24 under them), 10 mm apart
rgb_x = 34.8525;
rgb_y = 4.5;
rgb_z = 1;
rgb_count = 12;
rgb_pitch = 10;
light_d = 4;        // see-through hole at the centre of each LED pair, where
light_h = 10;       // Blender's point lights go; centred on the board

// Microphone MK1 (9.7 mm x 5 mm can), lying in the notch at the top-left,
// facing -x, centred in the board's thickness
mic_d = 9.7;
mic_x = 0.95;       // face
mic_len = 5.0;
mic_y = 27.25;
mic_z = 0.85;

// Clearances for a 3D printed mould
tol = 0.25;         // added around the board and every part
port_len = 10;      // how far the USB, switch and mic channels run out past
                    // the board edge (-x), to reach the outside of the horse

// Parts left out of the mould (not fitted inside the horse)
mould_skip = ["J2"];   // programming header

// LED pairs (0 = D1/D2) that get a light hole; a blank pair gets none
lit_pairs = [0:rgb_count-1];

show_pcb = true;    // set false after including this file to draw nothing

module outline() {
    a = [for (i = [0:2:90]) arc_c + arc_r * [sin(i), cos(i)]];
    polygon(concat(
        [[0, 0], [0, 10.25], [3, 10.25], [3, 22], [6, 22], [6, pcb_l]],
        a,  // (41.5, 31) round to (63.5, 9)
        [[pcb_w, strip_l], [pcb_w, 0]]));
}

module led(x) {
    translate([rgb_x + x, rgb_y, rgb_z])
        cylinder(3, 2, 2, true);
}

// The bare board, grown by tol in x and y (kept for stencil-mount.scad)
module pcb(draw_holes=true) {
    difference() {
        linear_extrude(height=pcb_h)
            offset(delta=tol) outline();
        if (draw_holes)
            for (i = [0:rgb_count-1]) led(i * rgb_pitch);
    }
}

module box(x0, x1, y0, y1, z0, z1, c=tol) {
    translate([x0 - c, y0 - c, z0 - c])
        cube([x1 - x0 + 2*c, y1 - y0 + 2*c, z1 - z0 + 2*c]);
}

function fitted(p) = len([for (s = mould_skip) if (s == p[0]) s]) == 0;

module parts_top()    { for (p = pcb_parts_top)    if (fitted(p)) box(p[1], p[2], p[3], p[4], pcb_h, pcb_h + p[5]); }
module parts_bottom() { for (p = pcb_parts_bottom) if (fitted(p)) box(p[1], p[2], p[3], p[4], -p[5], 0); }

module microphone() {
    translate([mic_x - tol, mic_y, mic_z])
        rotate([0, 90, 0]) cylinder(d=mic_d + 2*tol, h=mic_len + 2*tol);
    // its leads, bent over onto the top of the board
    box(mic_x + mic_len, 10.25, 25.77, 28.73, pcb_h, pcb_h + 1.48);
}

// Openings to the outside of the horse, running -x from each part's face
module usb_port()    { box(-1.18 - port_len, -1.18, 0.67, 9.61, pcb_h, pcb_h + 3.265); }
module switch_port() { box(-0.75 - port_len, 3.0, 12.0, 20.6, pcb_h, pcb_h + 4.705); }
module mic_port() {
    translate([mic_x - port_len, mic_y, mic_z])
        rotate([0, 90, 0]) cylinder(d=mic_d + 2*tol, h=port_len+14);
}

// A 4 mm hole through the middle of each LED pair (top and bottom LED)
module light_holes() {
    for (i = lit_pairs)
        translate([rgb_x + i * rgb_pitch, rgb_y, pcb_h / 2])
            cylinder(d=light_d, h=light_h, center=true);
}

module pcb_mould() {
    difference() {
        union() {
            translate([0, 0, -tol]) linear_extrude(height=pcb_h + 2*tol) offset(delta=tol) outline();
            parts_top();
            parts_bottom();
            microphone();
            //usb_port();
            //switch_port();
            //mic_port();
        }
        light_holes();
    }
}

if (show_pcb)
    rotate([90, 0, 90]) pcb_mould();
