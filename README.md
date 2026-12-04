# Sharded Key-Value Store with Persistence

A sharded key-value store built on the PA3 codebase. A router sends each key to a shard chosen by `hash(key) % N`. Each shard is a 3-node replication chain (primary → backup1 → backup2). Every node keeps a write-ahead log with periodic snapshots, and a restarted node recovers from its snapshot and log, then catches up from a live peer.

| Path | Contents |
| --- | --- |
| `factory_src/` | C++ source and Makefile. Builds `server`, `router` and `client`. |
| `datasets/` | The two fixed datasets used by every experiment. |
| `testing/` | `run_e1.sh` to `run_e5.sh`, one script per experiment. |
| `output/` | Results, one folder per experiment (`output/e1/` to `output/e5/`). |

## Prerequisites

The scripts run on a local macOS or Linux machine (WSL on Windows) with `bash` 3.2 or later, `ssh` and `rsync`, plus a Northeastern VPN connection when off campus. Nothing has to be installed on the Khoury machines, because the code is built there with the cluster's own g++ and make. All commands below are run on the local machine from the repository root, with `<khoury_username>` replaced by a valid Khoury username.

## Installing and compiling from scratch on Khoury

The code and datasets are copied to `~/bsds_kv` in the Khoury home directory and built there. Khoury home directories are shared, so one build works on every machine. The experiment scripts repeat these steps automatically before every run, so this section is only needed to build or run the system by hand.

```bash
rsync -a --exclude '*.o' --exclude client --exclude router --exclude server factory_src datasets <khoury_username>@linux-071.khoury.northeastern.edu:bsds_kv/
```
```bash
ssh <khoury_username>@linux-071.khoury.northeastern.edu
```
```bash
cd ~/bsds_kv/factory_src && make clean && make
```

The build produces `server`, `router` and `client` in `~/bsds_kv/factory_src`. Their command lines are:

```
router <port> <config file>
server <config file> <shard id> <primary|backup1|backup2>
client <router ip> <router port> <# clients> <# ops per client> <op> <dataset file> [config file]
```

The client operation is 1 for Put, 2 for Get, 3 for Delete and 4 for Verify (Verify needs the config file). The config file has one line per node: `<shard id> <ip> <port> <role>`.

## Running the experiments

**Step 1: Generate an SSH key pair.** The scripts call `ssh` and `rsync` with `BatchMode=yes`, so login must work with a key and no password. This step can be skipped if `~/.ssh/id_ed25519.pub` already exists. A key protected by a passphrase must first be loaded with `ssh-add ~/.ssh/id_ed25519`.

```bash
ssh-keygen -t ed25519 -C "khoury"
```

**Step 2: Install the public key on Khoury.** `ssh-copy-id` adds the public key to `~/.ssh/authorized_keys` on Khoury, and this is the only step that asks for the account password. Khoury home directories are on a shared NFS mount, so the key works on every `linux-XXX` machine.

```bash
ssh-copy-id -i ~/.ssh/id_ed25519.pub <khoury_username>@linux-071.khoury.northeastern.edu
```

**Step 3: Add the cluster hosts to `known_hosts`.** With `BatchMode=yes`, ssh cannot ask to accept a new host key, so the scripts would stop with "Host key verification failed". Each host is therefore contacted once by hand and its key accepted by typing `yes`. After that, each host prints its hostname without asking for a password.

```bash
for n in 071 072 073 074 075 076 077 078 082 084 085; do ssh <khoury_username>@linux-$n.khoury.northeastern.edu hostname; done
```

**Step 4: Configure the scripts.** In each script in `testing/`, find `KUSER=` and replace the placeholder after it with the Khoury username. Then make the scripts executable:

```bash
chmod +x testing/run_e*.sh
```

**Step 5: Run the experiments.** Each script deploys and runs its experiment across the Khoury machines on its own. It checks that every host is reachable, copies the code and datasets to Khoury, builds them, checks the dataset checksum and that ports 52000–52199 are free, starts the router and the nodes on separate machines, runs the workload, copies the results back and stops every process it started. The experiments use the same machines and ports, so they are run one at a time.

```bash
./testing/run_e1.sh
```
```bash
./testing/run_e2.sh
```
```bash
./testing/run_e3.sh
```
```bash
./testing/run_e4.sh
```
```bash
./testing/run_e5.sh
```

## Datasets

Every experiment reads its keys and values from one of two fixed files in `datasets/`. Each line of a file holds one record: a key, a tab, then the value. Each client thread reads its own block of lines, so the same keys are written in the same order every run.

`e1_correctness.tsv` has 80,000 records and is used by E1, E4 and E5. Besides ordinary random records, it includes edge cases:

- 62 one-byte keys;
- 547 keys of the maximum length, 256 bytes;
- 200 empty values;
- 501 values of the maximum length, 4 KB.

E4 and E5 use its first 50,000 records.

`e2_e3_throughput.tsv` has 80,000 records and is used by E2 and E3. Every key is 16 bytes and every value is 128 bytes, so every request is the same size and the throughput measurements stay comparable from trial to trial.

Both files were generated once from a fixed random seed and are never changed.

**Checksum.** Each script stores the SHA-256 checksum of its dataset in its settings block. After copying the dataset to the Khoury servers, the script recomputes the checksum there and stops before starting anything if the two don't match. This guarantees that every run uses exactly the same data we used, byte for byte.

## Experiments

**E1, Correctness.** This test checks that every key goes to the right shard and that all copies agree. It starts 2 shards of 3 nodes each, plus the router, and 8 clients write 80,000 keys through the router. The client then reads every key back through the router and directly from all six replicas. For each key it checks four things:

- the value is correct;
- the key is on the shard its hash points to;
- the key appears on no other shard;
- all three replicas of the shard hold the same value.

The test passes when no key is misrouted and no replicas disagree.

**E2, Write scalability.** This test checks that write throughput grows as shards are added. It runs 1, 2 and 3 shards, each a 3-node chain, three times each in alternating order. Each trial starts from an empty cluster and writes 80,000 keys from 8 clients, and the script records the writes per second. The test passes when the average throughput rises from 1 to 2 to 3 shards, and 3 shards reach at least 1.8 times the 1-shard throughput.

**E3, Read scalability.** This test checks that read throughput grows as replicas are added to a shard. It runs one shard with 1, 2 and 3 replicas, three times each. Each trial first loads 80,000 keys, which is not measured. Then 32 clients spread over 4 machines read them back together, 320,000 reads in total, while the script samples CPU and network use on the router and the replicas. The test passes when reads per second rise from 1 to 2 to 3 replicas.

**E4, Durability.** This test checks that no committed data is lost when every node crashes at once. It writes 50,000 keys to 2 shards of 3 nodes. Every node and the router are then killed with `kill -9`, as in a power failure. They are restarted from their own log and snapshot files, and every key is checked on every replica. The test passes when no key is wrong, misrouted or in disagreement, and every node recovers in under 5 seconds.

**E5, Fault tolerance.** This test checks that the system keeps serving while nodes fail, and loses nothing. It writes 50,000 keys to 2 shards of 3 nodes, then kills shard 0's nodes one at a time: backup2, then backup1, then the primary. After each kill, 50 reads are sent through the router to confirm it still answers. Shard 0 is then restarted, primary first, and every key is checked. The test passes when no key is wrong, misrouted or in disagreement after the restart.

## Output

Each script copies its results back to the local machine and writes them to `output/eN/` on its own. A failed run keeps the previous results, and a new completed run replaces them. The first file to read is `eN_summary.txt`, which lists the settings, the main numbers, the pass rule and the final PASS or FAIL. `eN_results.csv` holds the measurements, with one row per trial for E2 and E3 and one row per run for E1, E4 and E5. For E2 and E3, `eN_summary.csv` also gives the average, lowest and highest value and the speedup for each shard or replica count. `eN_raw.txt` holds everything behind the numbers, including machine load, build output, the config file, client output and every server log. If a run stops early, the script writes `eN_failed.txt` with the reason and keeps the previous results.
