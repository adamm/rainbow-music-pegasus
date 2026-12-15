// The PCB mould for a short board: the first LED pair (D1/D2) left blank,
// and the strip snapped off after D13/D14, leaving six lit pairs, D3 to D14.
//
// Everything else is pcb.scad's pcb_mould(), drawn turned the same way.

include <pcb.scad>;
show_pcb = false;   // draw only the short board below

mould_skip = ["J2", "D1", "D2"];   // programming header, and the blank pair
lit_pairs = [1:6];                 // D3/D4 ... D13/D14

// Snapped halfway between D13/D14 and D15/D16, grown by tol like every other
// edge of the board
snap_x = rgb_x + 6.5 * rgb_pitch;   // 99.85

module pcb_mould_short() {
    intersection() {
        pcb_mould();
        translate([-50, -50, -50]) cube([50 + snap_x + tol, 100, 100]);
    }
}

rotate([90, 0, 90]) pcb_mould_short();
