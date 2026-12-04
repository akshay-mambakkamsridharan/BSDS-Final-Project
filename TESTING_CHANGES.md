# Testing Changes Log

This file records every change, decision and result made while testing the sharded KV store on the Khoury Linux cluster (E1 Correctness, E2 Write Scalability, E3 Read Scalability). It is kept up to date as the work happens, so the final report can be written from it.

Each entry says what changed, which files were touched, why, and whether it affects how the evaluation is measured.

Starting point: repository `BSDS-Final-Project`, commit `e10b33b` ("Rename Sharded KV Store Review.md to README.md").

---

## Decisions

| # | Date | Decision | Reason |
|---|---|---|---|
| D1 | 2026-12-02 | Scripts log in to Khoury with SSH keys, not a password. The key is set up once by the user (`ssh-keygen`, `ssh-copy-id`). | Passwords are not stored in scripts or typed by Claude. |
| D2 | 2026-12-02 | The mock dataset is a file of `key<TAB>value` records that the client reads. | Chosen by the user over using the client's built-in `key_<c>_<i>` keys. |
| D3 | 2026-12-02 | On Khoury, each node runs from a folder in the machine's local `/tmp`, so its WAL and snapshot files are on local disk. | If every node fsyncs to the shared network home directory, that file server becomes the bottleneck for all shards and E2 would measure it instead of the design. The instruction set does not say where the files go. |
| D4 | 2026-12-02 | E1 writes and checks 80,000 keys (8 clients × 10,000) on 2 shards × 3 nodes. | The instruction set gives no key count. 2 × 3 matches Figure 1 of the plan; 8 × 10K matches E2. |
| D5 | 2026-12-02 | E3 uses 1 shard, loads 80,000 keys once, then runs 8 clients × 10,000 Gets with 1, 2 and 3 replicas. | The instruction set does not say how many shards or clients. One shard isolates the effect of adding replicas. |
| D6 | 2026-12-02 | SSH set up: the existing key `~/.ssh/id_ed25519` was copied to Khoury with `ssh-copy-id` (password typed by the user). Login as `zkarthikb` works on linux-077, 078 and 080 with no password and no host-key prompt. The Mac reaches `linux-XXX.khoury.northeastern.edu` directly, so no `~/.ssh/config` change was made. | Needed for the scripts to run unattended. |
| D7 | 2026-12-02 | Machines available for testing: linux-071 to linux-083 (13 machines). | Given by the user. E2 needs at most 11. |
| D8 | 2026-12-02 | Results are stored on the Mac in `output/` at the repository root. | Given by the user. |
| D9 | 2026-12-02 | The code and datasets are copied to the Khoury home directory and built there before any experiment runs. | Given by the user. The repository's committed `.o` files and binaries are macOS arm64 and cannot run on Linux. |
| D10 | 2026-12-02 | Experiments are run and confirmed one at a time: E1 first, then E2, then E3, each after the user's go-ahead. | Given by the user. |
| D11 | 2026-12-02 | Only the latest result of each experiment is kept in `output/` and in `~/bsds_kv/runs/` on Khoury. Older, unreliable runs are deleted. The folders of E1 attempts 1 and 2 (`e1_20261202_125843`, `e1_20261202_130251`) were deleted on the Mac and on Khoury; only `e1_20261202_132131` remains. This log still describes attempts 1 and 2 under Results, as history of the test process. | Given by the user. |
| D12 | 2026-12-02 | E2: each shard count (1, 2, 3) is run 3 times. Trials alternate between shard counts (1, 2, 3, 1, 2, 3, 1, 2, 3) so a slow period on the cluster does not land on one shard count. The same machines are used for the same shard positions in every trial, and linux-079 and linux-084 are not used. | From the approved test outline. The instruction set does not say how many repeats. |
| D13 | 2026-12-02 | E2 measures write throughput only. No verify step runs after the Puts. | The instruction set's E2 asks only for total writes per second. Correctness was confirmed by E1. |
| D14 | 2026-12-02 | E2 was run again (attempt 2) at the user's request after the user's VPN disconnected. Attempt 1 had completed, but the rerun is the kept result. | Given by the user. |
| D15 | 2026-12-02 | Results in `output/` use one flat folder per experiment (`output/e1/`, `output/e2/`) with no nested folders. | Given by the user. |
| D16 | 2026-12-02 | To confirm the completed-operation count, the client prints it (C9) rather than the scripts counting keys afterwards. E2 is rerun so its kept result includes the count, then E3 is run. | Chosen by the user. Printing the count is direct (same counter as the throughput), adds no run time, and covers E1–E3. |
| D17 | 2026-12-02 | After E3 attempt 1 failed (reads/s flat at about 23,000 for 1, 2 and 3 replicas), E3 is rerun with more read load: 4 client machines × 8 clients (C12). Per-replica read counts are not added (would need a server change), so whether the router spread the reads over all replicas stays unconfirmed. | Chosen by the user. The instruction set does not give a client count for E3. |
| D18 | 2026-12-02 | E3 is rerun with CPU and network sampling (C13) to measure what limits read throughput. Lowering the read load is not used: E3 attempt 1 (8 clients) showed that at light load nothing is busy and throughput is set by the time of one read, so replicas cannot raise it at any lower load either. | Chosen by the user (CPU sampling). The lower-load idea was raised by the user and checked against attempt 1's data. |
| D19 | 2026-12-02 | E3 is run again with per-core CPU sampling (C14), to find out whether one router core is the limit, before the report names a cause. The measurement was tested on the Mac and live on Khoury first. | Chosen by the user ("we need to be sure"). |
| D20 | 2026-12-02 | E4 (Durability) and E5 (Fault Tolerance) are run by the user's project partner, not as part of this testing log. This log covers E1–E3. | Given by the user. |
| D21 | 2026-12-02 | The experiment scripts run from the user's (or an instructor's) own machine: they copy everything to Khoury over SSH, run there and copy the outputs back. Instructors need passwordless SSH keys for the Khoury cluster set up on their machine. No password login and no separate run-on-Khoury mode (C16 and the password change were reverted, C17). For submission, `KUSER=zkarthikb` in each script is replaced with a placeholder for the instructor's Khoury username. E4 and E5 scripts come later, following the same pattern. | Chosen by the user. |
| D22 | 2026-12-03 | All five experiments (E1–E5) were run again, one at a time, with `KUSER` set to the user's Khoury username for the run and set back to the placeholder afterwards. These runs are the kept results in `output/` and on Khoury; all earlier runs were removed (D11). | Given by the user. |

---

## Code and file changes

| # | Date | Files | Change | Effect on evaluation |
|---|---|---|---|---|
| C1 | 2026-12-02 | `factory_src/ClientMain.cpp`, `factory_src/ClientThread.cpp`, `factory_src/ClientThread.h` | The client reads its records from a dataset file instead of generating `key_<c>_<i>` / `value_<c>_<i>`. New command line: `client [router ip] [router port] [# clients] [# ops] [op 1-4] [dataset file] [config file, only for op 4]`. Thread `c` uses records `c × ops … (c + 1) × ops − 1`, so the Put run and the Verify run with the same counts use the same records. Lines are split at the first tab; keys must be 1–256 bytes and values at most 4,096 bytes, or the client stops with an error. It also stops if the file has fewer than `clients × ops` records. | The file is loaded before the timer starts, so loading time is not part of the measured latency or throughput. Request handling, routing and the stats line are unchanged. |
| C2 | 2026-12-02 | `datasets/generate_dataset.py` (new) | Seeded generator for the mock datasets, using only the Python standard library. Writes one `key<TAB>value` record per line. Every key is unique, keys and values never contain a tab, newline or carriage return, and the same profile, record count and seed always produce the same file. Two profiles: `correctness` (varied sizes plus edge cases) and `throughput` (16-byte keys, 128-byte values). | Unique keys mean no two client threads write the same key, so E1 cannot report false disagreements. Uniform sizes in the throughput profile give every E2/E3 operation the same work. |
| C3 | 2026-12-02 | `testing/run_e1.sh` (new) | E1 script, run from the Mac. Checks the 8 machines, the binaries, the dataset checksum and that the port range is free (see C4). Writes the config from each machine's `hostname -i`. Starts the router (linux-071), then shard 0 (073/074/075) and shard 1 (076/077/078) in primary → backup1 → backup2 order, waiting for each node's "Recovery time" line. Runs Put (op 1) with 8 clients × 10,000 from linux-072, waits 2 s, runs Verify (op 4) with the same counts, then stops every process, deletes the node folders in `/tmp` and copies the run folder back to `output/e1/<run id>/`. Node WAL/snapshot files are in `/tmp/bsds_kv_zkarthikb/<run id>/` on each node; config, logs and client output are in `~/bsds_kv/runs/<run id>/`. | Measures nothing new; it runs the existing client modes and records their output. PASS is decided only by the instruction set's rule: misrouted = 0 and disagree = 0. |
| C4 | 2026-12-02 | `testing/run_e1.sh` | Ports moved from 41000 (router) / 41100+ (nodes) to 52000 (router) / 52100+ (nodes, base + shard × 10 + role), chosen by the user. The pre-check now covers 52000–52199, which was free on all 8 E1 machines. Both ranges are inside the instruction set's 10000–65535. | None. Port numbers do not change what is measured. Reason: E1 attempt 1 was stopped by the pre-check (see Results). |
| C5 | 2026-12-02 | `testing/run_e1.sh` | Fixed the router and node launch lines from `cd <dir> && nohup … &` to `cd <dir> \|\| exit 1; nohup … > log 2>&1 < /dev/null &`, so only the `nohup` command goes to the background and the SSH call returns at once. Checked on linux-071 with a test `nohup sleep 30`: the SSH call returned after 1 s (before the fix it never returned). | None. It only changes how processes are launched over SSH. Reason: E1 attempt 2 hung (see Results). |
| C6 | 2026-12-02 | `testing/run_e1.sh` | Every run now starts by copying `factory_src/` (sources and Makefile) and `datasets/` from the Mac to `~/bsds_kv` on Khoury and running `make clean && make` there; the build output is saved as `build.txt` in the run folder, and the run stops if the build fails. At the end of a completed run, older E1 run folders are deleted on the Mac and on Khoury (rule D11). | None on what is measured. It guarantees every run uses the current code, built on Khoury. |
| C7 | 2026-12-02 | `testing/run_e2.sh` (new) | E2 script, same structure as E1 (copy, `make clean && make`, machine/dataset/port checks, start router then nodes in chain order, cleanup on exit, copy results back, keep only the latest run). For each trial: fresh config and empty node folders, router on linux-071, client on linux-072, shards on 073–075 / 076–078 / 080–082, then 8 clients × 10,000 Puts of `e2_e3_throughput.tsv`; writes/s is read from the client's stats line. All processes are stopped and checked gone after every trial. Writes `results.csv` (one row per trial), `summary.csv` (mean/min/max writes/s and speedup per shard count) and `summary.txt` (PASS/FAIL). | PASS uses the instruction set's rule only: mean writes/s increases from 1 to 2 to 3 shards, and 3-shard mean ≥ 1.8 × 1-shard mean. |
| C8 | 2026-12-02 | `testing/run_e1.sh`, `testing/run_e2.sh` | Flat output layout, chosen by the user: no run-id or per-trial folders on the Mac. During a run, files are collected in a temporary folder. When the run completes, `output/eN/` is replaced by only `eN_results.csv`, `eN_summary.csv` (E2), `eN_summary.txt` and `eN_raw.txt` (every config, client output and log in one text file, each under a `=====` heading). A run that does not complete keeps the previous results and writes `eN_failed.txt`. The cleanup trap is now set before the pre-checks, so a failed pre-check also writes `eN_failed.txt`. The latest E1 run and E2 attempt 2 were converted to this layout with the same code (all 11 E1 files and 83 E2 files are in the raw files), and their old folders were deleted. | None. Only where and how results are stored changed. |
| C9 | 2026-12-02 | `factory_src/ClientMain.cpp` | After the stats line, the client prints one more line, `ops <n>`: the number of operations that completed, which is the same counter the throughput is computed from (`op_count / elapsed time`). Checked locally: 4 clients × 25 ops printed `ops 100`. | None on what is measured: the line is printed after the timer stops, and the stats line is unchanged. It makes the completed-operation count visible (it was not printed before). |
| C10 | 2026-12-02 | `testing/run_e2.sh` | Records each trial's completed-write count from the client's `ops` line (`completed_writes` column in `e2_results.csv`), computes the Put time from that count instead of assuming 80,000, and adds an `all completed` line to `e2_summary.txt`. The run stops if the count is missing. | None on what is measured. Confirms every trial ran the full 8 × 10K writes. |
| C11 | 2026-12-02 | `testing/run_e3.sh` (new) | E3 script, same structure as E2 (copy, `make clean && make`, machine/dataset/port checks, cleanup on exit, flat output, keep only the latest run). Router linux-071, client linux-072, replicas linux-073 (primary), 074 (backup1), 075 (backup2) of one shard. For each trial: fresh config with the first 1, 2 or 3 nodes, empty node folders, load all 80,000 records of `e2_e3_throughput.tsv` with 8 clients × 10,000 Puts (not measured), then 8 clients × 10,000 Gets of the same keys (measured). Reads/s comes from the Get client's stats line; completed counts of both the load and the Gets are recorded. Replica counts 1, 2, 3 are run 3 times each, alternating. Writes `e3_results.csv`, `e3_summary.csv`, `e3_summary.txt`, `e3_raw.txt`. | PASS uses the instruction set's rule only: mean reads/s increases with more replicas (1 < 2 < 3). |
| C12 | 2026-12-02 | `testing/run_e3.sh` | The measured reads now come from 4 client machines at the same time (linux-072, 076, 077, 078), each running 8 clients × 10,000 Gets of the same 80,000 keys: 32 clients and 320,000 reads per trial (was 1 machine, 8 clients, 80,000 reads). The load step is unchanged (8 × 10,000 Puts from linux-072, not measured). Reads/s per trial = sum of the 4 machines' reads/s; each machine's reads/s and read time are also recorded (`per_machine_reads_per_s`, `per_machine_get_seconds`) to show they ran at the same time. Average latency = mean of the machines' averages (each machine does the same number of reads); min and max are over all machines. Pass rule unchanged. No change to the KV store, the client or the dataset. | Raises the offered read load so the replicas, not one client machine's 8 waiting clients, can become the limit (see E3 attempt 1 and its deviation). |
| C13 | 2026-12-02 | `testing/run_e3.sh` | CPU and network sampling during each trial's read phase. Right before the reads start and right after they all finish, the script records on the router (071), each replica in use (073–075) and the load client (072): the time, the `cpu` line of `/proc/stat` and the `eth0` byte counters of `/proc/net/dev`. From each pair it computes CPU busy % (user + nice + system + irq + softirq over all time, averaged over all 4 cores) and the router's network rate (received + sent, MB/s). New columns in `e3_results.csv`: `cpu_busy_pct_router`, `cpu_busy_pct_replicas` (one value per replica in use), `cpu_busy_pct_client_072`, `router_net_mb_per_s`. The raw snapshots are kept in `e3_raw.txt`. Checked live: an idle machine read 0.6%; one core kept busy for 3 s inside a window of about 4 s read 19.3% (expected about 19%). | None on what is measured: the counters are read once before and once after the reads, outside the clients. The CPU figure is an average over the read window, which includes about 1 s of SSH overhead, so it reads slightly low. The machines report CPU "steal" time (they are virtual machines); steal is counted as not busy. |
| C14 | 2026-12-02 | `testing/run_e3.sh` | Per-core CPU sampling. The before/after snapshots now also hold each core's line of `/proc/stat` (`cpu0` … `cpu3`). New function `core_usage` gives, per machine, each core's busy %, the busiest core, and how much of that core was softirq (the kernel's network packet handling). New columns in `e3_results.csv`: `router_core_busy_pct` (cpu0;cpu1;cpu2;cpu3), `router_max_core_busy_pct`, `router_busiest_core_softirq_pct`, `replica_max_core_busy_pct` (busiest core of each replica in use). Tested before use: (1) on the Mac with made-up counters whose answer is known (expected and got: busiest core cpu1 at 100.0% with 50.0% softirq, per core 10.0;100.0;0.0;25.0, whole machine 33.8%, network 5.0 MB/s); (2) live on linux-073 with exactly one core (cpu2) kept busy for 5 s with `taskset` inside a window of about 6 s: got cpu2 83.4%, the other cores 1.3–1.7% (expected about 83% and about 0%). Nothing was left running after the test. | None on what is measured. It shows whether one core of the router is full while the 4-core average is low. |
| C15 | 2026-12-02 | `testing/make_graphs.py` (new) | Graph script (Python 3 + matplotlib 3.10.8, run on the Mac: `python3 testing/make_graphs.py`). Reads only the kept CSV results and writes PNGs (1280 × 800 px) next to them: `output/e2/e2_write_throughput.png` (writes/s vs shards, with linear-scaling line and the 1.8× pass line), `output/e2/e2_write_latency.png` (average write latency vs shards), `output/e3/e3_read_throughput.png` (reads/s vs replicas, with linear-scaling line), `output/e3/e3_cpu_bottleneck.png` (busiest router core vs busiest replica core per replica count). Columns are the mean of the 3 trials; a thin whisker shows the lowest and highest trial; mean and speedup are printed under each column. Colors from a checked palette (blue and orange pass the colorblind and contrast checks). Each graph was rendered and looked at, and overlapping labels and cut-off text were fixed. E1 has no graph: its result is a table of counts that are all zero. | None. Graphs only show numbers already in the CSV files. |
| C16 | 2026-12-02 | **Reverted (C17).** `testing/run_e1.sh`, `testing/run_e2.sh`, `testing/run_e3.sh` | Two run modes, picked from the host name (override with `RUN_MODE=remote` or `RUN_MODE=khoury`). **remote** (default when started off Khoury, for example on the Mac): unchanged; copies `factory_src/` and `datasets/` to `~/bsds_kv` on Khoury over SSH, then builds and runs there. **khoury** (started on a `*.khoury.northeastern.edu` machine from a clone of the repository inside the home directory): no copy; builds and runs from the clone, which every Khoury machine sees through the shared home directory. In both modes the router, nodes and clients are still started over SSH on separate Khoury machines. The Khoury username is `KHOURY_USER` if set, otherwise `$USER` on Khoury or `zkarthikb` from the Mac. If the dataset file is missing on Khoury (a fresh clone), it is generated with the same seeded command and then checked against the logged SHA-256. The "cannot reach" error now says that passwordless SSH must be set up. | None on what is measured. It lets the experiments be re-run from a Khoury machine (rubric: auto-deploy and re-run in a distributed Khoury setting). Khoury mode needs SSH from Khoury to Khoury, which needs a key on Khoury (not set up yet). |
| C17 | 2026-12-02 | `testing/run_e1.sh`, `testing/run_e2.sh`, `testing/run_e3.sh` | Reverted C16 (the two run modes and dataset regeneration) and an unfinished change that added commented `KHOURY_USER` / `KHOURY_PASSWORD` fields with password login through `SSH_ASKPASS`. The password change was never run; it had a bug (an empty array under `set -u` in the Mac's bash 3.2 would have broken every SSH call). The scripts are back to exactly the versions that produced the kept E2 and E3 results (E1: the same version with C6 and C8). Checked: syntax OK in bash 3.2, every restored line at its original line number, no mode or password code left. | None. Instructors run the scripts from their own machine with SSH keys set up for the Khoury cluster; the scripts copy the code to Khoury, run there and bring the outputs back. |
| C18 | 2026-12-03 | `testing/make_graphs.py` | Added the E4 and E5 graphs: `output/e4/e4_recovery_time.png` (each node's recovery time after kill -9, against the 5 s limit), `output/e5/e5_recovery_time.png` (shard 0 nodes' recovery time after restart) and `output/e5/e5_probe_latency.png` (the 50 probe Gets at each failure stage). Recovery times are read from the server logs in `e4_raw.txt` and `e5_raw.txt`, because the recovery columns in `e4_results.csv` and `e5_results.csv` hold only the digits after the decimal point (for example 922.941 ms is stored as 941). The E1–E3 graphs are unchanged. |
| C19 | 2026-12-03 | `testing/run_e1.sh` … `testing/run_e5.sh` | Replaced the real Khoury usernames (`KUSER=zkarthikb` in E1–E3, `KUSER=akshaym5` in E4–E5) with the placeholder `KUSER=YOUR_KHOURY_USERNAME` and a comment, for submission. Whoever runs a script sets their own username there. No other line changed. |
| C20 | 2026-12-03 | `README.md` | Rewrote the README for submission with the text given by the user: SSH key setup (Steps 1–4), datasets, checksum, the five experiments and the output files. Added a short overview, prerequisites, from-scratch install and compile steps for Khoury, the program command lines, Step 5 (run commands) and the E1 pass rule. The previous README (design review notes) is not kept in the repository. |
| C21 | 2026-12-03 | `testing/run_e4.sh`, `testing/run_e5.sh` | Fixed the recovery-time parsing: the scripts took the last run of digits on the `Recovery time (ms): 922.941` line, which is the part after the decimal point (941). They now take the last field and round it to whole milliseconds (923). Tested on sample lines before use. Only the CSV, summary and log lines change; the pass rule (max recovery < 5000 ms) is unchanged. Approved by the user. |
| C22 | 2026-12-03 | `testing/run_e2.sh` | Shard 2 moved from linux-080 / 081 / 082 to linux-082 / 084 / 085, because another user's `strata-server` was running on 080, 081 and 083 (load 2.7–3.8 on 4 cores) at the start of the run. 082, 084 and 085 had load 0.00. Approved by the user. `README.md` step 3 now lists 082, 084, 085 instead of 080, 081, 082. |
| C23 | 2026-12-03 | `README.md` | Datasets section: the edge-case counts now match `e1_correctness.tsv` as counted from the file (547 keys of 256 bytes and 501 values of 4 KB, previously written as 500 and 500, since some random records also hit the limits), and "deliberately includes" became "includes". Text only; no code or data changed. Approved by the user. |
| C24 | 2026-12-03 | `.gitignore` | New file, at the user's request: ignores all `*.py` files and `TESTING_CHANGES.md` so they are not committed. |

---

## Deployment to Khoury

| # | Date | What was done | Result |
|---|---|---|---|
| K1 | 2026-12-02 | Checked machines linux-071 to linux-083 with a non-prompting SSH login. | 8 reachable and idle (4 cores each): 071, 075, 076, 077, 078, 079, 080, 082. 5 refused with "Host key verification failed" because the Mac has never connected to them: 072, 073, 074, 081, 083. linux-079 had another user logged in and 1.4 GB free in `/tmp` (the others had about 5.2 GB). |
| K2 | 2026-12-02 | Checked that `~/bsds_kv` did not already exist in the Khoury home directory (it did not; the home holds PA1, PA2, PA3). Copied `factory_src/` (sources and Makefile only, without the macOS `.o` files and binaries) and `datasets/` there with `rsync`. | 26 source files and both datasets copied. |
| K3 | 2026-12-02 | Ran `make clean && make` in `~/bsds_kv/factory_src` on linux-071. | Built with g++ 8.5.0 (Red Hat 8.5.0-28), no errors or warnings. `server`, `client` and `router` are Linux x86-64 executables. The home directory is shared, so linux-082 sees the same binaries. Dataset SHA-256 on Khoury matches the Mac copies. |
| K4 | 2026-12-02 | The user added machines linux-083 to linux-088 to the pool, then accepted the host keys of 072, 073, 074, 081, 083, 084 and 085 by connecting once by hand. Rechecked 071–088 with a non-prompting login. | 071–085 all reachable (IPs 10.200.125.71–85, 4 cores each, load near 0). linux-086, 087 and 088 do not exist (names do not resolve). linux-079 and linux-084 had another user logged in, so they are kept as spares. That leaves 13 idle machines: 071–078, 080–083, 085. |
| K5 | 2026-12-02 | After E1, checked that the code that ran on Khoury is the code in this repository. | All 28 source files (`*.cpp`, `*.h`, `Makefile`) have the same SHA-256 on the Mac and on Khoury. The binaries were built at 12:53, after the newest source change (12:31), and `make -q` reports them up to date. Messages that exist only in this project's code are inside the binaries ("Recovery time (ms)" in `server`; "Cannot open dataset file" and "operation 4 (Verify) needs the config file" in `client`). E1 attempt 3 ran at 13:21 with these binaries from `~/bsds_kv/factory_src`. |

---

## Datasets

Both files are in `datasets/`. Regenerating with the same command gives the same SHA-256 (checked on 2026-12-02).

| File | Used by | Command | Records | Key bytes (min / max / avg) | Value bytes (min / max / avg) | Edge cases | SHA-256 |
|---|---|---|---|---|---|---|---|
| `e1_correctness.tsv` (35 MB) | E1 | `python3 generate_dataset.py --profile correctness --records 80000 --seed 1 --out e1_correctness.tsv` | 80,000, all unique | 1 / 256 / 50.1 | 0 / 4,096 / 404.6 | 62 one-byte keys, 547 keys of 256 bytes, 200 empty values, 501 values of 4,096 bytes | `b2912915a5440e96fb2ceda6e9726d564359bb91d2daa6ed0fb80bb6f8edef6f` |
| `e2_e3_throughput.tsv` (11 MB) | E2, E3 | `python3 generate_dataset.py --profile throughput --records 80000 --seed 2 --out e2_e3_throughput.tsv` | 80,000, all unique | 16 / 16 / 16 | 128 / 128 / 128 | none | `7638a3998821feae51b6a8a558e7872d413411a373a68a280dc6af715ab002ce` |

Value sizes in the correctness profile: about 70% are 16–256 bytes, 25% are 257–1,024 bytes and 5% are 1,025–4,096 bytes, plus the edge cases above. Records are shuffled with the seed, so edge cases are spread across all client threads.

---

## Results

### E1 Correctness

| Attempt | Run id | What happened |
|---|---|---|
| 1 | `e1_20261202_125843` | Stopped by the script's pre-check before any process started: port 41157 was in use on linux-071 (bound to 127.0.0.1, not one of ours, and not a port E1 uses). The check covered all of 41000–41199. All 8 machines were reachable and idle, and the dataset checksum on Khoury matched. Nothing was started, so nothing needed cleaning up. Fix: C4. |
| 2 | `e1_20261202_130251` | Pre-checks passed (8 machines reachable and idle, dataset checksum OK, ports 52000–52199 free) and the config was written. The script then hung at "Starting router" for about 17 minutes. The router itself had started and was running on linux-071, but the SSH call that started it never returned. Cause: a bug in the script, not in the KV store. The launch command `cd <dir> && nohup router … &` puts the whole `cd && nohup` list in a background subshell, and that subshell keeps the SSH connection open. The node launches use the same pattern. The run was stopped by hand, the router was killed, and `/tmp/bsds_kv_zkarthikb` was removed on all 8 machines (0 processes left). No Put or Verify ran, so there is no result. The empty run folder is still at `~/bsds_kv/runs/e1_20261202_130251` on Khoury. |
| 3 | `e1_20261202_132131` | **Completed. Result: PASS.** Ran with fixes C4 and C5. See below. |

**E1 attempt 3 (`e1_20261202_132131`), 2026-12-02 13:21–13:23**

- Topology: router linux-071, client linux-072, shard 0 = linux-073 / 074 / 075, shard 1 = linux-076 / 077 / 078 (primary / backup1 / backup2). All 8 machines idle at the start (load 0.00–0.06, no other users).
- Config: `0 10.200.125.73 52100 primary`, `0 10.200.125.74 52101 backup1`, `0 10.200.125.75 52102 backup2`, `1 10.200.125.76 52110 primary`, `1 10.200.125.77 52111 backup1`, `1 10.200.125.78 52112 backup2`. Router on 10.200.125.71:52000.
- Dataset: `e1_correctness.tsv`, SHA-256 checked on Khoury before the run (matched).
- All 6 nodes started from empty folders and reported ready in 2.1–3.2 ms.
- Put (8 clients × 10,000): 80,000 writes in about 47 s. Client stats: average 4,584.4 µs, min 1,082.8 µs, max 254,640.4 µs, **1,736.5 writes/s**.
- Quiesce: the Put client exited only after every write was acked by the tail, then 2 s wait.
- Verify (8 clients × 10,000, through the router and from all 6 replicas): average 347.4 µs per key (router read plus 6 direct reads), about 15 s.

| keys | wrong | misrouted | disagree | unreachable | Pass rule | Result |
|---|---|---|---|---|---|---|
| 80,000 | 0 | 0 | 0 | 0 | misrouted = 0 and disagree = 0 | **PASS** |

- Meaning: every key was found on exactly its own shard (`hash(key) % 2`) on all 3 replicas with the value that was written, was found on no replica of the other shard, and the router returned the written value for every key. This includes the edge-case records (1-byte keys, 256-byte keys, empty values, 4,096-byte values).
- Duration: Put about 47 s and Verify about 15 s, both inside the instruction set's 10–60 s per experiment.
- Cleanup checked after the run: 0 of our processes and no `/tmp/bsds_kv_zkarthikb` folders left on any of the 8 machines.
- Files on the Mac (flat layout, C8): `output/e1/e1_results.csv`, `output/e1/e1_summary.txt` (PASS/FAIL) and `output/e1/e1_raw.txt` (machines, config, Put and Verify client output, router and server logs, each under a heading).

### E2 Write Scalability

| Attempt | Run id | What happened |
|---|---|---|
| 1 | `e2_20261202_133718` | Completed, PASS (means 962.8 / 1,783.4 / 2,401.6 writes/s, 3 vs 1 shard 2.49×). Rerun at the user's request because the user's VPN had disconnected (D14). |
| 2 | `e2_20261202_141402` | Completed, PASS (means 956.5 / 1,785.4 / 2,390.1 writes/s, 2.50×). The client did not yet print its completed-operation count, so rerun to confirm it (D16). |
| 3 | `e2_20261202_143418` | **Completed. Result: PASS.** This is the kept result, with the client change C9 and the script change C10. Details below. |

**E2 run `e2_20261202_143418`, 2026-12-02 14:34–14:46**

- Build: the script copied the code (including C9) to Khoury and ran `make clean && make` on linux-071 (no errors or warnings).
- Machines: router linux-071, client linux-072; shard 0 = 073 / 074 / 075, shard 1 = 076 / 077 / 078, shard 2 = 080 / 081 / 082 (primary / backup1 / backup2). No other users logged in. Load 0.00 on all machines at the start except linux-075 (0.58).
- Dataset: `e2_e3_throughput.tsv` (16-byte keys, 128-byte values), SHA-256 checked before the run (matched). The same 80,000 records were written in every trial.
- Each trial: fresh config, empty node folders, router and nodes started, 8 clients × 10,000 Puts, then every process stopped and checked gone. Order: 1, 2, 3, 1, 2, 3, 1, 2, 3 shards.
- **Every trial completed all 80,000 writes**, as printed by the client (`ops 80000` in all 9 trials).

| Trial | Shards | Repeat | Completed writes | Writes/s | Avg latency (µs) | Min latency (µs) | Max latency (µs) | Put time (s) |
|---|---|---|---|---|---|---|---|---|
| n1_r1 | 1 | 1 | 80,000 | 893.7 | 8,917.9 | 5,857.5 | 364,765.4 | 89.5 |
| n2_r1 | 2 | 1 | 80,000 | 1,852.2 | 4,286.3 | 1,011.2 | 194,023.0 | 43.2 |
| n3_r1 | 3 | 1 | 80,000 | 2,345.1 | 3,391.9 | 1,175.5 | 105,005.7 | 34.1 |
| n1_r2 | 1 | 2 | 80,000 | 956.1 | 8,332.9 | 5,507.5 | 374,110.9 | 83.7 |
| n2_r2 | 2 | 2 | 80,000 | 1,767.6 | 4,499.0 | 1,078.3 | 212,842.0 | 45.3 |
| n3_r2 | 3 | 2 | 80,000 | 2,433.9 | 3,266.4 | 1,062.9 | 101,242.2 | 32.9 |
| n1_r3 | 1 | 3 | 80,000 | 985.1 | 8,086.9 | 4,168.9 | 371,696.0 | 81.2 |
| n2_r3 | 2 | 3 | 80,000 | 1,787.3 | 4,446.4 | 1,148.5 | 179,675.6 | 44.8 |
| n3_r3 | 3 | 3 | 80,000 | 2,354.0 | 3,379.7 | 1,064.5 | 102,205.9 | 34.0 |

| Shards | Mean writes/s | Min | Max | Speedup vs 1 shard | Mean of avg latency |
|---|---|---|---|---|---|
| 1 | 945.0 | 893.7 | 985.1 | 1.00× | 8.45 ms |
| 2 | 1,802.4 | 1,767.6 | 1,852.2 | 1.91× | 4.41 ms |
| 3 | 2,377.7 | 2,345.1 | 2,433.9 | **2.52×** | 3.35 ms |

| Pass rule | Measured | Result |
|---|---|---|
| Throughput increases with shard count | 945.0 < 1,802.4 < 2,377.7 | yes |
| 3 shards ≥ 1.8 × 1 shard | 2.52× (2.516) | yes |
| **E2** | | **PASS** |

- Repeats agree: the spread between the lowest and highest trial is 9.7% for 1 shard, 4.7% for 2 shards and 3.7% for 3 shards. The widest spread comes from the very first trial of the run (n1_r1, 893.7 writes/s), about 6% below the other 1-shard trials; see Deviation or Unconfirmed Behavior.
- All three E2 runs agree: the means of attempt 3 are within 1.2% (1 shard), 1.0% (2 shards) and 0.5% (3 shards) of attempt 2, and 3 vs 1 shard is 2.49×, 2.50× and 2.52× across attempts 1–3.
- Scaling is below linear: 2 shards reach 1.91× and 3 shards 2.52× (ideal would be 2× and 3×), so each shard added after the first adds less than the first.
- Average write latency falls as shards are added (8.45 ms → 4.41 ms → 3.35 ms). With 1 shard, all 8 clients' writes queue at one chain; with more shards they are spread over more chains. This matches the instruction set's note that the scaling comes from parallelism across shards, not faster individual writes.
- Cleanup checked after the run: 0 of our processes and no `/tmp/bsds_kv_zkarthikb` folders on all 11 machines. Attempt 2's folders were removed on the Mac and on Khoury (D11).
- Files on the Mac (flat layout, C8): `output/e2/e2_results.csv` (one row per trial, including `completed_writes`), `output/e2/e2_summary.csv` (one row per shard count), `output/e2/e2_summary.txt` (PASS/FAIL and `all completed yes`) and `output/e2/e2_raw.txt` (machines, build output, and every trial's config, client output and server logs, each under a heading).
- Graphs (C15): `output/e2/e2_write_throughput.png`, `output/e2/e2_write_latency.png`.

### E3 Read Scalability

| Attempt | Run id | What happened |
|---|---|---|
| 1 | `e3_20261202_144634` | Completed, FAIL. Reads from 1 machine (8 clients × 10,000 Gets). Means 23,060 / 22,965 / 22,984 reads/s for 1 / 2 / 3 replicas (flat); average read latency 336–347 µs in every trial; read phase 3.4–3.5 s. Throughput matched 8 ÷ average latency within 2.5%. Rerun with more read load (D17, C12). |
| 2 | `e3_20261202_151256` | Completed, FAIL. Reads from 4 machines at the same time (4 × 8 clients × 10,000 Gets: 32 clients, 320,000 reads per trial). Means 32,096 / 30,928 / 32,386 reads/s (2 replicas lower than 1); average read latency 913–1,054 µs. Rerun with CPU and network sampling (D18, C13). |
| 3 | `e3_20261202_153929` | Completed. Script result PASS (means 31,642 < 32,223 < 33,160), assessed as not a reliable pass: the +4.8% increase was smaller than the variation between repeats (18% among the 1-replica trials) and attempt 2 with the same workload did not show it. CPU sampling (4-core averages): replicas shared the reads evenly and were at most 15.5% busy; the router was the busiest machine at 29–35%; no machine near 100% on average. Rerun with per-core sampling (D19, C14). |
| 4 | `e3_20261202_171328` | **Completed. Result: FAIL** (means 30,303 / 32,201 / 31,704; 3 replicas lower than 2). This is the kept result. Per-core sampling found the limit: one router core, nearly full with network packet handling. Details below. |

**E3 run `e3_20261202_171328`, 2026-12-02 17:13–17:26**

- Build: the script copied the code to Khoury and ran `make clean && make` on linux-071 (no errors or warnings).
- Machines and workload: the same as attempts 2 and 3. Router linux-071; load client linux-072; read clients linux-072, 076, 077, 078 (8 clients each, 32 in total, 320,000 reads per trial); replicas linux-073 (primary), 074 (backup1), 075 (backup2). All machines idle at the start (load at most 0.05).
- New in this run: each core's CPU busy % on the router and on each replica, and how much of the router's busiest core was softirq (the kernel's network packet handling), averaged over each trial's read phase (C14, tested before use).
- **Every trial loaded all 80,000 records and every read machine completed all 80,000 reads** (45 `ops 80000` lines).

| Trial | Replicas | Repeat | Reads/s | Avg latency (µs) | Router per core (cpu0;cpu1;cpu2;cpu3) | Router busiest core | of which softirq | Busiest core of each replica | Replica CPU (4-core avg, each) |
|---|---|---|---|---|---|---|---|---|---|
| n1_r1 | 1 | 1 | 30,904.8 | 1,012.9 | 84.9; 24.8; 12.4; 23.3 | cpu0 84.9% | 73.4% | 44.1% | 16.9% |
| n2_r1 | 2 | 1 | 32,193.3 | 975.7 | 81.8; 20.2; 9.1; 18.2 | cpu0 81.8% | 70.3% | 23.6% / 23.1% | 8.1% / 7.5% |
| n3_r1 | 3 | 1 | 33,370.6 | 939.1 | 78.9; 29.6; 8.0; 14.4 | cpu0 78.9% | 67.3% | 15.2% / 15.4% / 17.3% | 5.2% / 4.9% / 7.3% |
| n1_r2 | 1 | 2 | 29,032.8 | 1,058.9 | 87.2; 10.5; 6.5; 19.9 | cpu0 87.2% | 73.7% | 43.6% | 16.3% |
| n2_r2 | 2 | 2 | 34,082.5 | 923.4 | 81.5; 5.8; 11.8; 21.0 | cpu0 81.5% | 69.9% | 24.5% / 25.4% | 8.6% / 8.2% |
| n3_r2 | 3 | 2 | 29,629.3 | 1,051.2 | 79.1; 28.2; 34.0; 34.5 | cpu0 79.1% | 67.5% | 14.2% / 13.9% / 14.7% | 5.0% / 4.3% / 4.9% |
| n1_r3 | 1 | 3 | 30,972.3 | 993.4 | 85.7; 21.4; 9.2; 7.7 | cpu0 85.7% | 72.3% | 42.7% | 16.3% |
| n2_r3 | 2 | 3 | 30,327.0 | 1,020.1 | 82.2; 18.5; 25.9; 15.8 | cpu0 82.2% | 70.6% | 21.5% / 22.4% | 7.6% / 7.1% |
| n3_r3 | 3 | 3 | 32,113.1 | 981.5 | 80.6; 16.5; 23.1; 13.9 | cpu0 80.6% | 69.2% | 24.3% / 23.8% / 15.9% | 9.1% / 8.5% / 5.1% |

| Replicas | Mean reads/s | Min | Max | Speedup vs 1 replica |
|---|---|---|---|---|
| 1 | 30,303.3 | 29,032.8 | 30,972.3 | 1.00× |
| 2 | 32,201.0 | 30,327.0 | 34,082.5 | 1.06× |
| 3 | 31,704.3 | 29,629.3 | 33,370.6 | 1.05× |

| Pass rule | Measured | Result |
|---|---|---|
| Read throughput increases with more replicas (1 < 2 < 3) | 30,303.3, 32,201.0, 31,704.3 (3 replicas lower than 2) | **FAIL** |

What limits read throughput (measured):

- **One router core is nearly full: cpu0 at 78.9–87.2% in every trial**, while the router's other three cores were at 5.8–34.5%. That is why the router's 4-core average looked like only about 31–45%.
- **Most of that core's time is network packet handling:** 67.3–73.7 percentage points of cpu0's busy time were softirq. All of the router's network traffic (reads in from 32 clients, out to the replicas, back from the replicas, back to the clients) is handled by the kernel on that one core.
- The percentages are averages over a window that includes about 1 s of SSH overhead around 9.4–11.1 s of reads, so during the reads themselves cpu0 was closer to 90–95% busy.
- **This limit is the same for 1, 2 and 3 replicas** (cpu0 78.9–87.2% in all nine trials), so adding replicas cannot raise read throughput.
- **The replicas are not the limit and they do share the reads:** a single replica's busiest core was 42.7–44.1%; with 2 replicas each one's busiest core was 21.5–25.4%; with 3, 13.9–24.3%. The read work splits between them as the design intends.
- Network bandwidth is not the limit: the router's traffic stayed at about 15 MB/s.
- The differences in reads/s between replica counts are within the variation between repeats (attempt 2: FAIL; attempt 3: means in order by chance; attempt 4: FAIL), which is what a limit outside the replicas would produce.
- Cleanup checked after the run: 0 of our processes and no `/tmp/bsds_kv_zkarthikb` folders on all 8 machines. Attempt 3's folders were removed on the Mac and on Khoury (D11).
- Files on the Mac (flat layout): `output/e3/e3_results.csv` (one row per trial, including per-core CPU columns), `output/e3/e3_summary.csv`, `output/e3/e3_summary.txt` and `output/e3/e3_raw.txt` (also holds the raw `/proc` snapshots).
- Graphs (C15): `output/e3/e3_read_throughput.png`, `output/e3/e3_cpu_bottleneck.png`.

---

### Final rerun, 2026-12-03 (kept results)

These runs replace every earlier result in this log; the sections above describe earlier attempts whose files were removed.

- **E1** (e1_20261203_132932): **PASS**. 80,000 keys, wrong 0, misrouted 0, disagree 0, unreachable 0. Put 1,731.2 writes/s, average 4,602 µs, max 263,155 µs.
- **E2** (e2_20261203_134148): **PASS**. Mean writes/s 957.6 (1 shard), 1,771.6 (2), 2,370.0 (3); 3 vs 1 shard 2.475× (needs 1.8×). All 9 trials completed 80,000 writes. Average latency 8.16–8.51 ms (1 shard), 4.45–4.51 ms (2), 3.32–3.39 ms (3). Shard 2 on 082 / 084 / 085 (C22).
- **E3** (e3_20261203_135315): **FAIL**. Mean reads/s 30,595 (1 replica), 32,487 (2), 31,220 (3); 3 vs 1 replica 1.02×. All 45 client runs completed 80,000 reads. Router busiest core (cpu0) 77.6–86.0% busy, of which 65.6–74.5 points softirq; replica busiest core 43.3–44.2% with 1 replica, 19.6–24.5% with 2, 14.3–16.1% with 3; router network 13.7–15.5 MB/s. Same cause as before: one router core limits reads.
- **E4** (e4_20261203_140732): **PASS**. 50,000 keys, wrong 0, misrouted 0, disagree 0, unreachable 0 after kill -9 of all nodes and the router. Recovery 929 / 1,123 / 1,080 ms (shard 0) and 885 / 1,055 / 1,025 ms (shard 1), max 1,123 ms (limit 5,000). Put 1,622.6 writes/s.
- **E4 first attempt** (e4_20261203_140543): did not test the store. SSH to linux-071 timed out ("Connection timed out during banner exchange") when the router was started, so no router ran, every Put client failed to connect (`ops 0`) and verify found all keys missing. The script does not check that the router started. Rerun immediately with no change; its files were replaced by the run above.
- **E5** (e5_20261203_140932): **PASS**. 50,000 keys written; shard 0 backup2, backup1 and primary killed in turn, 50 of 50 probe Gets answered after each kill; after restart (primary first) wrong 0, misrouted 0, disagree 0, unreachable 0. Recovery 950 / 1,062 / 1,079 ms.
- Cleanup checked after the runs: no processes and no `/tmp/bsds_kv_zkarthikb` folders on any of the 11 machines; `~/bsds_kv/runs/` holds only these five runs.
- Graphs redrawn from these files with `testing/make_graphs.py`.

## Deviation or Unconfirmed Behavior

(Anything that does not behave as the instruction set expects, or could not be confirmed, is recorded here.)

**E1:** none. The KV store behaved as the instruction set expects. The two failed attempts (1 and 2) were caused by the test script, not by the KV store, and are listed under Results.

**E2:**

1. **Deviation: the 1-shard trials ran longer than 60 seconds.** The instruction set says each experiment runs for 10–60 seconds. With the instruction set's E2 workload (8 clients × 10,000 writes), the 1-shard Put took 89.5, 83.7 and 81.2 s in the kept run (attempts 1 and 2: 82.3–85.7 s), because one shard handles about 945 writes/s. The 2-shard (43.2–45.3 s) and 3-shard (32.9–34.1 s) trials were inside the range. Not changed: shortening it would mean changing the instruction set's workload of 8 × 10K writes.
2. **Unconfirmed: "per-write latency is higher than a single-node design."** The instruction set notes this, but no single-node (non-replicated) setup was run, so the comparison was not measured. It is a note in the instruction set, not part of the E2 pass rule.
3. **Unconfirmed: cause of the large maximum latencies.** The slowest write in each trial took 101–374 ms in the kept run (attempts 1 and 2: 99–389 ms), against averages of 3.3–8.9 ms (E1 showed the same, 255 ms). A likely cause is the snapshot every 10,000 writes, which writes the whole map to disk while holding the write lock, but this was not measured.
4. **Unconfirmed: the first trial of the kept run was slower.** Trial n1_r1 (the first trial after the build) reached 893.7 writes/s, about 6% below the other two 1-shard trials (956.1 and 985.1) and the 1-shard means of attempts 1 and 2 (962.8 and 956.5). linux-075 (backup2 of shard 0, used in every trial) had a load of 0.58 when the run started, which may have slowed the first trial, but this was not measured. It does not change the result: the pass rule holds with or without that trial.

**E3:**

1. **Deviation: read throughput does not increase with more replicas (E3 FAIL).** The instruction set expects reads/s to increase from 1 to 2 to 3 replicas. Measured means: attempt 1 (8 clients) 23,060 / 22,965 / 22,984; attempt 2 (32 clients) 32,096 / 30,928 / 32,386; attempt 3 (32 clients) 31,642 / 32,223 / 33,160 (in order, but within the variation between repeats); attempt 4 (32 clients, the kept result) 30,303 / 32,201 / 31,704. **Cause, measured in attempt 4:** one core of the router (cpu0) is nearly full in every trial (78.9–87.2% over the window, about 90–95% during the reads), and 67–74 points of it are the kernel's network packet handling. Every read passes through the router twice (request in and out, response in and out), and all of that packet handling lands on this one core, so the router can forward only about 30,000–34,000 reads/s whatever the replica count. The replicas are far from their limit (busiest core 42.7–44.1% with 1 replica, about a half and a third of that with 2 and 3) and share the reads evenly. In attempt 1 (8 clients) nothing was full and throughput was set by the time of one read (8 ÷ about 340 µs). Not changed: the design (one router in front of every read) is from the instruction set; spreading the router's packet handling over more cores would be a change to the system's setup or the router, which was not requested.
2. **Confirmed (was unconfirmed): the router spreads the reads over all replicas.** Measured in attempts 3 and 4 from the replicas' CPU use: with 2 replicas each did about half the work of a single replica, with 3 each did about a third.
3. **Deviation (attempt 1 only): the measured read phase was shorter than 10 seconds.** Attempt 1's reads took 3.4–3.5 s. In attempt 4 (the kept result) the longest machine's reads took 9.4–11.1 s, at or above 10 s in seven of the nine trials.

**E4/E5 (final rerun):**

1. **Unconfirmed: E5 shows that the router keeps answering, not that shard 1's answers were correct.** The probe Gets count every reply, and the client does not check the reply status, so with shard 0 down the replies for shard 0 keys are errors. No writes were attempted while nodes were down.
2. **Deviation (test script): the E4 and E5 scripts do not check that the router started.** One SSH timeout in E4's first attempt left no router running; the run was repeated (see Results).
