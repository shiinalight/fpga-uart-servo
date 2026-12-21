"""Make a GHDL VCD small and readable enough for a web viewer.

GHDL writes a timestamp for every clock edge even when none of the dumped
signals change, in femtoseconds. Dropping the empty timestamps and switching
the timescale to 1 ns shrinks the end-to-end dump from ~20 MB to ~25 KB.

Usage: python3 tools/compact_vcd.py sim/build/top.vcd docs/servo_uart_top.vcd
"""
import sys

src, dst = sys.argv[1], sys.argv[2]
FS_PER_NS = 1_000_000
out, pending, in_timescale = [], None, False
with open(src) as f:
    for line in f:
        if line.startswith("$timescale"):
            in_timescale = "$end" not in line
            out.append("$timescale 1 ns $end\n")
            continue
        if in_timescale:
            in_timescale = "$end" not in line
            continue
        if line.startswith("#"):
            fs = int(line[1:])
            assert fs % FS_PER_NS == 0, f"event at {fs} fs is not on a ns boundary"
            pending = f"#{fs // FS_PER_NS}\n"
            continue
        if pending and line.strip() and not line.startswith("$"):
            out.append(pending)
            pending = None
        out.append(line)
with open(dst, "w") as f:
    f.writelines(out)
