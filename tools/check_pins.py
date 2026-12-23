#!/usr/bin/env python3
"""Fail the build if a Gowin core leaves any port without a pin constraint.

Gowin places a port that has no IO_LOC on an arbitrary pin, which on the
Retrocade can be a DDR3 control line of the Tang Primer module or a 1.5 V edge
pin, and an unplaced input floats. The place-and-route report lists every port
in "Pinout by Port Name" with a Constraint column: Y = IO_LOC given, N = not.

Usage: check_pins.py <core folder> [--all] [--match TEXT]
  Reads <core>/impl/pnr/*.rpt.txt. With several reports (other boards built
  earlier) only the newest is checked, so a stale report cannot fail a build;
  --all checks every report. --match TEXT keeps only reports whose file name
  contains TEXT (e.g. --match retrocade when other boards share the folder).
Exit status: 0 all ports constrained, 1 unplaced ports, 2 no usable report.
"""
import glob
import os
import sys


def unplaced(path):
    """Return (ports, nrows): ports with Constraint N as (port, pin), rows seen."""
    bad, rows, cols, inside = [], 0, None, False
    with open(path, encoding="utf-8", errors="replace") as f:
        for line in f:
            if line[:1].isdigit() and "Pinout by Port Name" in line:
                inside = True
                continue
            if inside and line[:1].isdigit():  # next numbered section
                break
            if not inside or "|" not in line:
                continue
            cells = [c.strip() for c in line.split("|")]
            if cols is None:
                if "Constraint" in cells and "Port Name" in cells:
                    cols = (cells.index("Port Name"), cells.index("Loc./Bank"),
                            cells.index("Constraint"))
                continue
            if len(cells) <= cols[2]:
                continue
            rows += 1
            if cells[cols[2]] == "N":
                bad.append((cells[cols[0]], cells[cols[1]]))
    return bad, rows


def main(argv):
    argv = list(argv)
    match = None
    if "--match" in argv:
        i = argv.index("--match")
        if i + 1 >= len(argv):
            print(__doc__)
            return 2
        match = argv[i + 1]
        del argv[i:i + 2]
    args = [a for a in argv[1:] if not a.startswith("--")]
    if len(args) != 1:
        print(__doc__)
        return 2
    reports = sorted(glob.glob(os.path.join(args[0], "impl", "pnr", "*.rpt.txt")),
                     key=os.path.getmtime, reverse=True)
    if match:
        reports = [r for r in reports if match in os.path.basename(r)]
    if not reports:
        print(f"check_pins: no matching impl/pnr/*.rpt.txt under {args[0]}")
        return 2
    if "--all" not in argv:
        reports = reports[:1]
    status = 0
    for rpt in reports:
        bad, rows = unplaced(rpt)
        name = os.path.basename(rpt)
        if rows == 0:
            print(f"check_pins: {name}: no pin table found")
            status = max(status, 2)
        elif bad:
            print(f"check_pins: FAIL {name}: {len(bad)} of {rows} ports have no IO_LOC")
            for port, pin in bad:
                print(f"  {port}  placed by Gowin at {pin}")
            status = 1
        else:
            print(f"check_pins: OK {name}: all {rows} ports constrained")
    return status


if __name__ == "__main__":
    sys.exit(main(sys.argv))
