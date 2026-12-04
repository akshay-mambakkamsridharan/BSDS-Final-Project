#!/usr/bin/env python3
"""Make the E2 and E3 graphs from the CSV files in output/.

Reads only the kept results (output/e2/e2_results.csv, output/e3/e3_results.csv)
and writes PNG files next to them:

  output/e2/e2_write_throughput.png  writes/s vs number of shards
  output/e2/e2_write_latency.png     average write latency vs number of shards
  output/e3/e3_read_throughput.png   reads/s vs number of replicas
  output/e3/e3_cpu_bottleneck.png    busiest router core vs busiest replica core
  output/e4/e4_recovery_time.png     each node's recovery time after kill -9, vs the 5 s limit
  output/e5/e5_recovery_time.png     shard 0 nodes' recovery time after restart
  output/e5/e5_probe_latency.png     probe Gets answered at each failure stage

E4 and E5 recovery times are read from the server logs in e4_raw.txt and
e5_raw.txt ("Recovery time (ms): ..."), not from the CSV columns.

Every number on a graph comes from those CSV files. Columns show the mean of
the trials; the thin whisker shows the lowest and highest trial.

Usage (from the repository root):  python3 testing/make_graphs.py
"""

import csv
import os

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402
from matplotlib.patches import FancyBboxPatch, Rectangle  # noqa: E402

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
E2_CSV = os.path.join(REPO, "output", "e2", "e2_results.csv")
E3_CSV = os.path.join(REPO, "output", "e3", "e3_results.csv")
E4_RAW = os.path.join(REPO, "output", "e4", "e4_raw.txt")
E5_RAW = os.path.join(REPO, "output", "e5", "e5_raw.txt")

# reference palette (light): surface, ink, chrome, categorical slots 1 and 2
SURFACE = "#fcfcfb"
INK = "#0b0b0b"
INK_2 = "#52514e"
MUTED = "#898781"
GRID = "#e1e0d9"
AXIS = "#c3c2b7"
BLUE = "#2a78d6"
ORANGE = "#eb6834"

FIG_W, FIG_H, DPI = 6.4, 4.0, 200      # 1280 x 800 px


def read_rows(path):
    with open(path) as f:
        return list(csv.DictReader(f))


def group(rows, key, value):
    """{key value: [float values]} in key order 1, 2, 3."""
    out = {}
    for r in rows:
        out.setdefault(int(r[key]), []).append(float(value(r)))
    return dict(sorted(out.items()))


def style(ax, title, subtitle, xlabel, ylabel):
    fig = ax.figure
    fig.patch.set_facecolor(SURFACE)
    ax.set_facecolor(SURFACE)
    for side in ("top", "right", "left"):
        ax.spines[side].set_visible(False)
    ax.spines["bottom"].set_color(AXIS)
    ax.tick_params(axis="both", colors=MUTED, labelcolor=INK_2, length=0, labelsize=9)
    ax.yaxis.grid(True, color=GRID, linewidth=0.8)
    ax.set_axisbelow(True)
    ax.set_xlabel(xlabel, color=INK_2, fontsize=9.5)
    ax.set_ylabel(ylabel, color=INK_2, fontsize=9.5)
    fig.text(0.02, 0.955, title, color=INK, fontsize=12, fontweight="semibold", ha="left", va="top")
    fig.text(0.02, 0.895, subtitle, color=INK_2, fontsize=9, ha="left", va="top")


def column(ax, x, height, width, color):
    """Column with a rounded top end and a square base at zero."""
    # rounding radius as a share of the column width, corrected for the axes' aspect
    x0, x1 = ax.get_xlim()
    y0, y1 = ax.get_ylim()
    bbox = ax.get_window_extent()
    aspect = ((y1 - y0) / bbox.height) / ((x1 - x0) / bbox.width)
    r = width * 0.22
    ax.add_patch(FancyBboxPatch((x - width / 2, 0), width, height,
                                boxstyle="round,pad=0,rounding_size=%f" % r,
                                mutation_aspect=aspect, facecolor=color, edgecolor="none", zorder=3))
    # square off the base
    ax.add_patch(Rectangle((x - width / 2, 0), width, min(height, r * aspect * 1.5),
                           facecolor=color, edgecolor="none", zorder=3))


def whisker(ax, x, lo, hi, width):
    ax.plot([x, x], [lo, hi], color=INK_2, linewidth=1, zorder=4, solid_capstyle="butt")
    for y in (lo, hi):
        ax.plot([x - width * 0.18, x + width * 0.18], [y, y], color=INK_2, linewidth=1, zorder=4)


def scaling_chart(path, groups, title, subtitle, xlabel, ylabel, unit_label, ideal_label,
                  pass_ratio=None):
    xs = list(groups)
    means = [sum(v) / len(v) for v in groups.values()]
    base = means[0]
    ideal = [base * x for x in xs]
    top = max(max(ideal), max(max(v) for v in groups.values())) * 1.12

    fig, ax = plt.subplots(figsize=(FIG_W, FIG_H), dpi=DPI)
    fig.subplots_adjust(left=0.13, right=0.97, top=0.80, bottom=0.20)
    ax.set_xlim(0.4, len(xs) + (0.95 if pass_ratio else 0.6))   # room for the pass-line label
    ax.set_ylim(0, top)
    style(ax, title, subtitle, xlabel, ylabel)
    ax.set_xticks(xs)
    # value and speedup under each column, so nothing on the plot collides
    ax.set_xticklabels(["%d\n%s %s" % (x, "{:,.0f}".format(m), "(1.00×)" if x == xs[0] else "({:.2f}×)".format(m / base))
                        for x, m in zip(xs, means)])
    ax.yaxis.set_major_formatter(matplotlib.ticker.FuncFormatter(
        lambda v, _: "0" if v == 0 else (("%dK" % (v / 1000)) if top >= 10000 else "{:,.0f}".format(v))))

    w = 0.16
    # ideal linear scaling: what the graph would show if throughput grew with the count
    ax.plot(xs, ideal, color=MUTED, linewidth=1.2, linestyle=(0, (4, 3)), zorder=2)
    ax.annotate(ideal_label, (xs[-1], ideal[-1]), xytext=(-6, 4), textcoords="offset points",
                ha="right", va="bottom", color=MUTED, fontsize=8.5)

    for x, m, vals in zip(xs, means, groups.values()):
        column(ax, x, m, w, BLUE)
        whisker(ax, x, min(vals), max(vals), w)

    if pass_ratio:
        y = base * pass_ratio
        x = xs[-1]
        ax.plot([x - 0.22, x + 0.22], [y, y], color=INK, linewidth=1.5, zorder=5)
        ax.annotate("pass line\n{:.1f}× = {:,.0f}".format(pass_ratio, y), (x + 0.22, y),
                    xytext=(6, 0), textcoords="offset points", ha="left", va="center",
                    color=INK_2, fontsize=8.5)

    fig.text(0.02, 0.025, "Column: mean of %d trials. Whisker: lowest to highest trial. %s"
             % (len(next(iter(groups.values()))), unit_label), color=MUTED, fontsize=7.5)
    fig.savefig(path, facecolor=SURFACE)
    plt.close(fig)
    print("wrote", os.path.relpath(path, REPO))


def latency_chart(path, groups):
    xs = list(groups)
    means = [sum(v) / len(v) for v in groups.values()]
    top = max(max(v) for v in groups.values()) * 1.18

    fig, ax = plt.subplots(figsize=(FIG_W, FIG_H), dpi=DPI)
    fig.subplots_adjust(left=0.13, right=0.97, top=0.80, bottom=0.14)
    ax.set_xlim(0.4, len(xs) + 0.6)
    ax.set_ylim(0, top)
    style(ax, "E2: average write latency",
          "Each write still crosses a 3-node chain; more shards means less queueing per chain",
          "Number of shards (3 nodes each)", "Average write latency (ms)")
    ax.set_xticks(xs)
    ax.set_xticklabels([str(x) for x in xs])
    w = 0.16
    for x, m, vals in zip(xs, means, groups.values()):
        column(ax, x, m, w, BLUE)
        whisker(ax, x, min(vals), max(vals), w)
        ax.annotate("{:.2f} ms".format(m), (x, max(vals)), xytext=(0, 5), textcoords="offset points",
                    ha="center", va="bottom", color=INK, fontsize=9, fontweight="semibold")
    fig.text(0.02, 0.025, "Column: mean of the trials' average latency (%d trials). Whisker: lowest to highest trial."
             % len(next(iter(groups.values()))),
             color=MUTED, fontsize=7.5)
    fig.savefig(path, facecolor=SURFACE)
    plt.close(fig)
    print("wrote", os.path.relpath(path, REPO))


def cpu_chart(path, rows):
    # per replica count: busiest router core, and busiest core of each replica (mean over replicas)
    router = group(rows, "replicas", lambda r: r["router_max_core_busy_pct"])
    replica = group(rows, "replicas", lambda r: sum(float(v) for v in r["replica_max_core_busy_pct"].split(";"))
                    / len(r["replica_max_core_busy_pct"].split(";")))
    xs = list(router)
    fig, ax = plt.subplots(figsize=(FIG_W, FIG_H), dpi=DPI)
    fig.subplots_adjust(left=0.13, right=0.97, top=0.80, bottom=0.14)
    ax.set_xlim(0.4, len(xs) + 0.6)
    ax.set_ylim(0, 110)
    style(ax, "E3: what limits read throughput",
          "One router core is nearly full whatever the replica count; replica cores have room to spare",
          "Number of replicas (1 shard)", "CPU busy, busiest core (%)")
    ax.set_xticks(xs)
    ax.set_xticklabels([str(x) for x in xs])
    ax.set_yticks([0, 20, 40, 60, 80, 100])
    w = 0.14
    gap = 0.012
    for x in xs:
        for dx, data, color in ((-(w / 2 + gap), router, ORANGE), (w / 2 + gap, replica, BLUE)):
            vals = data[x]
            m = sum(vals) / len(vals)
            column(ax, x + dx, m, w, color)
            whisker(ax, x + dx, min(vals), max(vals), w)
            ax.annotate("{:.0f}%".format(m), (x + dx, max(vals)), xytext=(0, 4), textcoords="offset points",
                        ha="center", va="bottom", color=INK, fontsize=8.5, fontweight="semibold")
    # legend: colored swatch beside ink text
    handles = [Rectangle((0, 0), 1, 1, facecolor=ORANGE, edgecolor="none"),
               Rectangle((0, 0), 1, 1, facecolor=BLUE, edgecolor="none")]
    leg = ax.legend(handles, ["Router, busiest core (cpu0; about 70 points of it network handling)",
                              "Replica, busiest core (mean over the replicas in use)"],
                    loc="upper right", frameon=False, fontsize=8, handlelength=1.0, handleheight=1.0)
    for t in leg.get_texts():
        t.set_color(INK_2)
    fig.text(0.02, 0.025, "Column: mean of 3 trials. Whisker: lowest to highest trial. Busy % averaged over each read phase.",
             color=MUTED, fontsize=7.5)
    fig.savefig(path, facecolor=SURFACE)
    plt.close(fig)
    print("wrote", os.path.relpath(path, REPO))


def raw_sections(path):
    """{section name: text} from a raw file made of '===== name' headings."""
    out, name = {}, None
    for line in open(path):
        if line.startswith("===== "):
            name = line[6:].strip()
            out[name] = ""
        elif name:
            out[name] += line
    return out


def restart_recovery(sections):
    """[(label, ms)] for every node's restart log, in shard and chain order."""
    order = {"primary": 0, "backup1": 1, "backup2": 2}
    found = []
    for name, text in sections.items():
        if name.startswith("logs/server_") and name.endswith("_restart.log"):
            _, shard, role = name[len("logs/"):].split("_")[:3]
            ms = float(text.split("Recovery time (ms):")[1].split()[0])
            found.append((int(shard), order[role], "shard %s\n%s" % (shard, role), ms))
    return [(label, ms) for _, _, label, ms in sorted(found)]


def recovery_chart(path, nodes, title, subtitle, footnote, limit_ms=None):
    labels = [n for n, _ in nodes]
    values = [v for _, v in nodes]
    xs = list(range(1, len(nodes) + 1))
    top = (limit_ms if limit_ms else max(values)) * 1.15
    fig, ax = plt.subplots(figsize=(FIG_W, FIG_H), dpi=DPI)
    fig.subplots_adjust(left=0.13, right=0.97, top=0.80, bottom=0.20)
    ax.set_xlim(0.4, len(xs) + 0.6)
    ax.set_ylim(0, top)
    style(ax, title, subtitle, "Node restarted", "Recovery time (ms)")
    ax.set_xticks(xs)
    ax.set_xticklabels(labels)
    ax.yaxis.set_major_formatter(matplotlib.ticker.FuncFormatter(lambda v, _: "{:,.0f}".format(v)))
    w = 0.16 if len(xs) <= 3 else 0.32
    for x, v in zip(xs, values):
        column(ax, x, v, w, BLUE)
        ax.annotate("{:,.0f}".format(v), (x, v), xytext=(0, 4), textcoords="offset points",
                    ha="center", va="bottom", color=INK, fontsize=9, fontweight="semibold")
    if limit_ms:
        ax.axhline(limit_ms, color=INK, linewidth=1.5, zorder=5)
        ax.annotate("limit {:,.0f} ms".format(limit_ms), (xs[-1] + 0.5, limit_ms), xytext=(0, 4),
                    textcoords="offset points", ha="right", va="bottom", color=INK_2, fontsize=8.5)
    fig.text(0.02, 0.025, footnote, color=MUTED, fontsize=7.5)
    fig.savefig(path, facecolor=SURFACE)
    plt.close(fig)
    print("wrote", os.path.relpath(path, REPO))


def probe_chart(path, sections):
    stages = [("probe_no_b2.txt", "backup2 down"), ("probe_no_b1.txt", "backup1 and\nbackup2 down"),
              ("probe_shard0_down.txt", "all of\nshard 0 down")]
    xs, labels, avg, lo, hi = [], [], [], [], []
    for i, (name, label) in enumerate(stages, 1):
        lines = sections[name].split("\n")
        a, mn, mx, _ = (float(v) / 1000 for v in lines[0].split())
        ops = lines[1].split()[1]
        xs.append(i)
        labels.append("%s\n%s of %d answered" % (label, ops, PROBE_OPS))
        avg.append(a); lo.append(mn); hi.append(mx)
    fig, ax = plt.subplots(figsize=(FIG_W, FIG_H), dpi=DPI)
    fig.subplots_adjust(left=0.13, right=0.97, top=0.80, bottom=0.24)
    ax.set_xlim(0.4, len(xs) + 0.6)
    ax.set_ylim(0, max(hi) * 1.18)
    style(ax, "E5: the router keeps answering as shard 0 fails",
          "1 client x 50 Gets through the router after each shard 0 node is killed",
          "", "Get latency (ms)")
    ax.set_xticks(xs)
    ax.set_xticklabels(labels)
    w = 0.16
    for x, m, a, b in zip(xs, avg, lo, hi):
        column(ax, x, m, w, BLUE)
        whisker(ax, x, a, b, w)
        ax.annotate("{:.2f} ms".format(m), (x, b), xytext=(0, 5), textcoords="offset points",
                    ha="center", va="bottom", color=INK, fontsize=9, fontweight="semibold")
    fig.text(0.02, 0.025, "Column: average of 50 Gets. Whisker: fastest to slowest. Answered = a reply came back (status not checked).", color=MUTED, fontsize=7.5)
    fig.savefig(path, facecolor=SURFACE)
    plt.close(fig)
    print("wrote", os.path.relpath(path, REPO))


PROBE_OPS = 50


def main():
    e2 = read_rows(E2_CSV)
    e3 = read_rows(E3_CSV)

    scaling_chart(os.path.join(REPO, "output", "e2", "e2_write_throughput.png"),
                  group(e2, "shards", lambda r: r["writes_per_s"]),
                  "E2: write throughput scales with shards",
                  "8 clients x 10,000 writes per trial; 3-node chain per shard. PASS: 3 shards >= 1.8x 1 shard",
                  "Number of shards (3 nodes each)", "Writes per second",
                  "Dashed: linear scaling.", "linear scaling", pass_ratio=1.8)
    latency_chart(os.path.join(REPO, "output", "e2", "e2_write_latency.png"),
                  group(e2, "shards", lambda r: float(r["avg_latency_us"]) / 1000))
    scaling_chart(os.path.join(REPO, "output", "e3", "e3_read_throughput.png"),
                  group(e3, "replicas", lambda r: r["reads_per_s"]),
                  "E3: read throughput does not grow with replicas",
                  "32 clients on 4 machines, 320,000 reads per trial, 1 shard. FAIL: no real increase",
                  "Number of replicas (1 shard)", "Reads per second",
                  "Dashed: linear scaling.", "linear scaling")
    cpu_chart(os.path.join(REPO, "output", "e3", "e3_cpu_bottleneck.png"), e3)

    e4 = raw_sections(E4_RAW)
    recovery_chart(os.path.join(REPO, "output", "e4", "e4_recovery_time.png"), restart_recovery(e4),
                   "E4: every node recovers well within 5 seconds",
                   "50,000 keys on 2 shards x 3 nodes, all nodes killed with kill -9 and restarted",
                   "Recovery time as printed by each server: snapshot load, WAL replay and catch-up from a peer.",
                   limit_ms=5000)
    e5 = raw_sections(E5_RAW)
    recovery_chart(os.path.join(REPO, "output", "e5", "e5_recovery_time.png"), restart_recovery(e5),
                   "E5: shard 0 nodes' recovery time after restart",
                   "Restarted primary first, then backup1, then backup2; 50,000 keys written before the failures",
                   "Recovery time as printed by each server: snapshot load, WAL replay and catch-up from a peer.")
    probe_chart(os.path.join(REPO, "output", "e5", "e5_probe_latency.png"), e5)


if __name__ == "__main__":
    main()
