// T663 Eiger (user 2026-12-09, from the spare-usage proposals: "Heavy. WALL: drops a 6 m barrier in front for 8 s
// that blocks shots both ways. Lets slow heavies hold beacons on open maps (Giza, Glacier) against snipers."; first
// called Bulwark, renamed: "Note that either the bulwark name needs to change, or the elite with the same name.").
// A heavy in the design kit's box language (tools/new_mech.py). Named for the Eiger's north face, the Nordwand: a
// sheer slab of a chest wider than the body behind it, a battlement along the shoulders, and the WALL itself folded
// on its back in three plates with ice-lit edges that stand above everything else. Both heavy guns ride low on the
// flanks, under the battlement. Dark teal slate, near-black rock, glacier-ice lamps.
// Kit space: +Z forward, the mech's left is -X.
// palette: armor #33505A, detail #182024, emissive #A6EEFF e2.6   (Heavy - a cliff face that carries its WALL)
build: function (M) {
  const A = M.armor, D = M.detail, MO = M.mount, SK = M.socket, E = M.emis;

  // ---- BODY: the north face -- a sheer slab wider than the core behind it ----
  M.box(1.40, 1.16, 0.90, 0, 1.60, -0.04, A);             // core block
  M.box(1.66, 1.20, 0.14, 0, 1.60, 0.44, A);              // the face
  M.box(0.96, 0.07, 0.05, 0, 1.98, 0.53, E);              // visor slit, high across the face
  M.box(0.18, 0.10, 0.05, -0.50, 1.24, 0.53, E);          // face lamps, low
  M.box(0.18, 0.10, 0.05, 0.50, 1.24, 0.53, E);
  M.box(1.16, 0.28, 0.76, 0, 0.98, 0.00, D);              // body-to-pelvis bevel

  // ---- BATTLEMENT: a bar across both shoulders, four merlons and a head between them ----
  M.box(2.44, 0.26, 0.84, 0, 2.27, 0.00, D);              // the walk
  [-1.08, -0.54, 0.54, 1.08].forEach(function (x) {
    M.box(0.26, 0.24, 0.62, x, 2.50, 0.00, A);            // merlon
  });
  M.box(0.44, 0.30, 0.50, 0, 2.52, 0.06, A);              // head
  M.box(0.30, 0.06, 0.04, 0, 2.54, 0.32, E);              // head visor

  // ---- FLANKS: a heavy mount low on each side ----
  [-1, 1].forEach(function (s) {
    M.box(0.52, 1.04, 0.84, s * 1.00, 1.64, -0.02, D);    // gun flank
    M.box(0.42, 0.40, 0.46, s * 1.04, 1.42, 0.56, MO);    // heavy mount (2 boxes = heavy slot)
    M.box(0.30, 0.28, 0.14, s * 1.04, 1.42, 0.84, MO);
    M.box(0.06, 0.34, 0.22, s * 1.27, 1.70, 0.06, E);     // flank lamp
  });

  // ---- BACK: the WALL, folded -- three plates on a rack, each taller than the one before ----
  M.box(0.80, 0.70, 0.30, 0, 1.70, -0.56, SK);            // rack
  M.box(1.30, 1.40, 0.10, 0, 2.10, -0.74, A);             // plate 1
  M.box(1.12, 1.50, 0.10, 0, 2.18, -0.83, D);             // plate 2
  M.box(0.94, 1.60, 0.10, 0, 2.26, -0.92, A);             // plate 3
  M.box(1.30, 0.06, 0.12, 0, 2.80, -0.74, E);             // ice edges along the plate tops
  M.box(1.12, 0.06, 0.12, 0, 2.93, -0.83, E);
  M.box(0.94, 0.06, 0.12, 0, 3.06, -0.92, E);

  // ---- PELVIS ----
  M.box(1.06, 0.40, 0.70, 0, 0.92, 0, D);

  // ---- LEGS: thick columns, broad feet, a dark collar at each knee ----
  [-1, 1].forEach(function (s) {
    const hx = s * 0.58;
    const hip  = [hx, 0.92,  0.00];
    const knee = [hx, 0.58,  0.16];
    const hock = [hx, 0.30, -0.08];
    const toe  = [hx, 0.12,  0.06];
    M.box(0.50, 0.46, 0.54, hip[0], hip[1], hip[2], A);
    M.between(hip, knee, 0.46, 0.50, A);                  // thigh
    M.between(knee, hock, 0.40, 0.42, D);                 // shin
    M.between(hock, toe, 0.34, 0.34, D);                  // pastern
    M.box(0.62, 0.18, 0.76, hx, 0.09, 0.08, SK);          // broad foot
    M.box(0.54, 0.14, 0.58, hx, 0.58, 0.16, SK);          // knee collar
  });
}
