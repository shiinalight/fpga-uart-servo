"""Remove empty timestamps from a GHDL VCD so it is small enough for the web.

GHDL writes a timestamp for every clock edge even when none of the dumped
signals change. Dropping those shrinks the end-to-end dump from ~20 MB to ~30 KB.

Usage: python3 tools/compact_vcd.py sim/build/top.vcd docs/servo_uart_top.vcd
"""
import sys

src, dst = sys.argv[1], sys.argv[2]
out, pending = [], None
with open(src) as f:
    for line in f:
        if line.startswith("#"):
            pending = line
            continue
        if pending and line.strip() and not line.startswith("$"):
            out.append(pending)
            pending = None
        out.append(line)
with open(dst, "w") as f:
    f.writelines(out)
