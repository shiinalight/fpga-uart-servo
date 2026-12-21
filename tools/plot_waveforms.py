"""Render README waveform figures from the end-to-end simulation.

Usage (from the repo root):
    make -C sim vcd
    python3 tools/plot_waveforms.py sim/build/top.vcd docs/

Needs matplotlib.
"""
import sys
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

BIT_US = 10.0  # testbench baud rate is 100 kbaud
INK = "#1f2328"
GRID = "#d0d7de"
COLORS = {"rx": "#0969da", "tx": "#8250df", "servo": "#1a7f37", "bus": "#9a6700", "valid": "#cf222e"}


# ---------------------------------------------------------------- VCD parsing
def read_vcd(path):
    """Return {signal_name: [(time_us, value_str), ...]}."""
    ids, waves, t = {}, {}, 0.0
    scale_fs = 1.0
    with open(path) as f:
        lines = iter(f)
        for line in lines:
            line = line.strip()
            if line.startswith("$timescale"):
                spec = line.split()[1] if len(line.split()) > 2 else next(lines).strip()
                assert spec == "1 fs" or spec == "1fs", f"unexpected timescale {spec}"
            elif line.startswith("$var"):
                parts = line.split()
                code, name = parts[3], parts[4]
                ids[code] = name
                waves[name] = []
            elif line.startswith("#"):
                t = int(line[1:]) * scale_fs / 1e9  # fs -> us
            elif line.startswith("b"):
                val, code = line[1:].split()
                waves[ids[code]].append((t, val))
            elif line and line[0] in "01UXZuxz" and line[1:] in ids:
                waves[ids[line[1:]]].append((t, line[0]))
    return waves


def value_at(wave, t):
    v = wave[0][1]
    for tt, vv in wave:
        if tt > t:
            break
        v = vv
    return v


def edges(wave, frm, to):
    return [t for (t, v), (_, pv) in zip(wave[1:], wave[:-1]) if v == to and pv == frm]


def uart_decode(wave, t0, t1):
    """Decode 8N1 bytes on a line; returns [(start_time, char)]."""
    out, t = [], t0
    falls = [e for e in edges(wave, "1", "0") if t0 <= e <= t1]
    busy_until = -1.0
    for f in falls:
        if f < busy_until:
            continue
        bits = [value_at(wave, f + BIT_US * (1.5 + i)) for i in range(8)]
        byte = sum((1 << i) for i, b in enumerate(bits) if b == "1")
        out.append((f, byte))
        busy_until = f + BIT_US * 9.5
    return out


def show(byte):
    return {0x0D: r"\r", 0x0A: r"\n"}.get(byte, chr(byte))


# ---------------------------------------------------------------- drawing
def step(ax, wave, t0, t1, y, color, h=0.7):
    xs, ys = [t0], [y + h * (value_at(wave, t0) == "1")]
    for t, v in wave:
        if t0 < t < t1:
            xs += [t, t]
            ys += [ys[-1], y + h * (v == "1")]
    xs.append(t1)
    ys.append(ys[-1])
    ax.plot(xs, ys, color=color, lw=1.6, solid_joinstyle="miter")


def bus(ax, wave, t0, t1, y, fmt, h=0.7, color=COLORS["bus"]):
    pts = [t0] + [t for t, _ in wave if t0 < t < t1] + [t1]
    for a, b in zip(pts[:-1], pts[1:]):
        if b - a <= 0:
            continue
        v = value_at(wave, a + 1e-9)
        ax.fill_between([a, b], y, y + h, color=color, alpha=0.12, lw=0)
        ax.plot([a, b, b, a, a], [y, y, y + h, y + h, y], color=color, lw=1.0)
        if (b - a) / (t1 - t0) > 0.04:
            ax.text((a + b) / 2, y + h / 2, fmt(v), ha="center", va="center", fontsize=9, color=INK)


def style(ax, labels, t0, t1, xlabel, scale=1.0):
    ax.set_yticks([i + 0.35 for i in range(len(labels))])
    ax.set_yticklabels(labels[::-1], fontsize=10, family="monospace", color=INK)
    ax.set_ylim(-0.4, len(labels) - 0.1)
    ax.set_xlim(t0 / scale, t1 / scale) if scale != 1.0 else ax.set_xlim(t0, t1)
    ax.set_xlabel(xlabel, fontsize=9, color=INK)
    ax.grid(axis="x", color=GRID, lw=0.6)
    for s in ("top", "right", "left"):
        ax.spines[s].set_visible(False)
    ax.tick_params(axis="y", length=0)
    ax.tick_params(axis="x", labelsize=8, colors=INK)


def to_int(v):
    return int(v, 2) if set(v) <= {"0", "1"} else None


# ---------------------------------------------------------------- figures
def fig_end_to_end(w, out):
    rx, tx, servo, angle = w["rx_line"], w["tx_line"], w["servo"], w["angle[7:0]"]
    cmd_start = edges(rx, "1", "0")[0]
    t_angle = [t for t, v in angle if t > cmd_start][0]
    next_cmd = [e for e in edges(rx, "1", "0") if e > t_angle + 1000][0]
    t0, t1 = cmd_start - 3000, next_cmd - 800           # whole story, in us
    z0, z1 = cmd_start - 30, cmd_start + 750             # zoom on the UART exchange

    fig, (a1, a2) = plt.subplots(2, 1, figsize=(11, 6.2), gridspec_kw={"height_ratios": [1, 1.25]})
    fig.suptitle('End-to-end simulation: PC sends "S0\\r", FPGA replies "OK\\r\\n", servo moves 90° → 0°',
                 fontsize=12, color=INK, x=0.01, ha="left")

    # overview in ms
    ms = lambda wave: [(t / 1000, v) for t, v in wave]
    step(a1, ms(servo), t0 / 1000, t1 / 1000, 0, COLORS["servo"])
    bus(a1, ms(angle), t0 / 1000, t1 / 1000, 1, lambda v: f"{to_int(v)}°")
    step(a1, ms(tx), t0 / 1000, t1 / 1000, 2, COLORS["tx"])
    step(a1, ms(rx), t0 / 1000, t1 / 1000, 3, COLORS["rx"])
    style(a1, ["uart_rx_i", "uart_tx_o", "angle", "servo_o"], t0 / 1000, t1 / 1000, "time [ms]")
    rises = [e for e in edges(servo, "0", "1") if t0 < e < t1 - 2500]
    for r in rises:
        f = [e for e in edges(servo, "1", "0") if e > r][0]
        a1.annotate(f"{(f - r) / 1000:.2f} ms", (r / 1000, 0.75), xytext=(4, 2), textcoords="offset points",
                    fontsize=8, color=COLORS["servo"])
    a1.axvspan(z0 / 1000, z1 / 1000, color="#fff8c5", zorder=0)

    # zoom in us
    step(a2, rx, z0, z1, 3, COLORS["rx"])
    step(a2, tx, z0, z1, 2, COLORS["tx"])
    step(a2, w["rx_valid"], z0, z1, 1, COLORS["valid"])
    # show rx_data only when a byte is handed over (rx_valid), not the shift register moving
    latched = [(t, value_at(w["rx_data[7:0]"], t)) for t in edges(w["rx_valid"], "0", "1")]
    latched = [(z0 - 1, "00000000")] + latched
    bus(a2, latched, z0, z1, 0,
        lambda v: f"0x{to_int(v):02X} '{show(to_int(v))}'" if to_int(v) else "–")
    for t, b in uart_decode(rx, z0, z1):
        a2.text(t + 5 * BIT_US, 3.85, f"'{show(b)}'", ha="center", fontsize=10, color=COLORS["rx"], weight="bold")
    for t, b in uart_decode(tx, z0, z1):
        a2.text(t + 5 * BIT_US, 2.85, f"'{show(b)}'", ha="center", fontsize=10, color=COLORS["tx"], weight="bold")
    style(a2, ["uart_rx_i", "uart_tx_o", "rx_valid", "byte out"], z0, z1, "time [µs]  (highlighted region above)")
    a2.set_ylim(-0.4, 4.3)

    fig.tight_layout()
    fig.savefig(out, dpi=150)
    plt.close(fig)


def fig_pwm(w, out):
    servo, angle = w["servo"], w["angle[7:0]"]
    seen = {}
    for r in edges(servo, "0", "1"):
        f = [e for e in edges(servo, "1", "0") if e > r][0]
        a = to_int(value_at(angle, r - 1))
        # the width belongs to the angle latched one period earlier; use steady-state pulses only
        if a is not None and to_int(value_at(angle, r - 20000.0)) == a and a not in seen:
            seen[a] = (r, f)
    order = sorted(seen)
    fig, ax = plt.subplots(figsize=(9, 0.75 * len(order) + 1.2))
    for i, a in enumerate(order):
        r, f = seen[a]
        y = len(order) - 1 - i
        ax.plot([0, 0, f - r, f - r, 2500], [y, y + 0.7, y + 0.7, y, y], color=COLORS["servo"], lw=1.8)
        ax.text(f - r + 40, y + 0.35, f"{(f - r) / 1000:.2f} ms", va="center", fontsize=9, color=INK)
    ax.set_yticks([len(order) - 1 - i + 0.35 for i in range(len(order))])
    ax.set_yticklabels([f"S{a}" for a in order], family="monospace", fontsize=10, color=INK)
    ax.set_xlim(-100, 2500)
    ax.set_ylim(-0.4, len(order))
    ax.set_xlabel("time after rising edge [µs]   (period = 20 ms)", fontsize=9, color=INK)
    ax.set_title("Servo pulse width per command (measured in simulation)", fontsize=12, color=INK, loc="left")
    ax.grid(axis="x", color=GRID, lw=0.6)
    for s in ("top", "right", "left"):
        ax.spines[s].set_visible(False)
    ax.tick_params(axis="y", length=0)
    fig.tight_layout()
    fig.savefig(out, dpi=150)
    plt.close(fig)


if __name__ == "__main__":
    vcd, outdir = Path(sys.argv[1]), Path(sys.argv[2])
    outdir.mkdir(parents=True, exist_ok=True)
    waves = read_vcd(vcd)
    fig_end_to_end(waves, outdir / "wave_end_to_end.png")
    fig_pwm(waves, outdir / "wave_pwm_widths.png")
    print("written:", outdir / "wave_end_to_end.png", outdir / "wave_pwm_widths.png")
