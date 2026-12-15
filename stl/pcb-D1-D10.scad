// The PCB mould for a short board: the strip snapped off after D9/D10,
// leaving five lit pairs, D1 to D10.
//
// Everything else is pcb.scad's pcb_mould(), drawn turned the same way.

include <pcb.scad>;
show_pcb = false;   // draw only the short board below

mould_skip = ["J2"];   // programming header
lit_pairs = [0:4];     // D1/D2 ... D9/D10

// Snapped halfway between D9/D10 and D11/D12, grown by tol like every other
// edge of the board
snap_x = rgb_x + 4.5 * rgb_pitch;   // 79.85

module pcb_mould_short() {
    intersection() {
        pcb_mould();
        translate([-50, -50, -50]) cube([50 + snap_x + tol, 100, 100]);
    }
}

rotate([90, 0, 90]) pcb_mould_short();
