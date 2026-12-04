#!/bin/bash
# E2 - Write Scalability
#
# Runs on the Mac. Copies the code and datasets to ~/bsds_kv on Khoury, runs
# make clean && make there, then for 1, 2 and 3 shards (each a 3-node chain)
# starts a fresh cluster plus a router, runs 8 clients x 10,000 Puts through
# the router and records total writes per second from the client's stats line.
# Each shard count is run REPEATS times; trials alternate between shard counts
# (1, 2, 3, 1, 2, 3, ...). Every trial starts from empty WAL folders.
# Results are written flat to output/e2/ on the Mac: e2_results.csv (one row
# per trial), e2_summary.csv (one row per shard count), e2_summary.txt
# (PASS/FAIL) and e2_raw.txt (configs, client output and server logs).
#
# Pass (instruction set): throughput increases with shard count, and the
# 3-shard throughput is at least 1.8x the 1-shard throughput (means used).
#
# Keeps only the latest completed run in output/e2/ and ~/bsds_kv/runs/. A run
# that does not complete leaves the previous results and adds e2_failed.txt.
# Needs passwordless SSH.

set -u

# ---------------------------------------------------------------- settings
KUSER=YOUR_KHOURY_USERNAME      # replace with your Khoury username (passwordless SSH key required)
DOMAIN=khoury.northeastern.edu

ROUTER_HOST=linux-071
CLIENT_HOST=linux-072
# shard s uses SHARD_HOSTS[s]: "primary backup1 backup2"
SHARD_HOSTS=("linux-073 linux-074 linux-075" \
             "linux-076 linux-077 linux-078" \
             "linux-082 linux-084 linux-085")
ROLES=(primary backup1 backup2)

SHARD_COUNTS=(1 2 3)
REPEATS=3

ROUTER_PORT=52000              # instruction set: ports in 10000-65535
NODE_PORT_BASE=52100            # node port = base + shard * 10 + role index

CLIENTS=8
OPS=10000
DATASET=datasets/e2_e3_throughput.tsv
DATASET_SHA256=7638a3998821feae51b6a8a558e7872d413411a373a68a280dc6af715ab002ce

REMOTE_BASE=bsds_kv                                  # in the Khoury home directory
BIN=$REMOTE_BASE/factory_src
RUN_ID=e2_$(date +%Y%m%d_%H%M%S)
REMOTE_RUN=$REMOTE_BASE/runs/$RUN_ID                 # shared home: configs, logs, outputs
NODE_TMP_BASE=/tmp/bsds_kv_$KUSER/$RUN_ID            # local disk on each node: WAL, snapshot

REPO_DIR=$(cd "$(dirname "$0")/.." && pwd)
EXP=e2
OUT_DIR=$REPO_DIR/output/e2      # flat: e2_results.csv, e2_summary.csv, e2_summary.txt, e2_raw.txt
WORK=$(mktemp -d)                # run files are collected here, then written flat to OUT_DIR
COMPLETED=0

ALL_HOSTS=("$ROUTER_HOST" "$CLIENT_HOST" ${SHARD_HOSTS[0]} ${SHARD_HOSTS[1]} ${SHARD_HOSTS[2]})

# ---------------------------------------------------------------- helpers
rsh() {   # rsh <host> <command>
	ssh -o BatchMode=yes -o ConnectTimeout=10 "$KUSER@$1.$DOMAIN" "$2"
}

log() {
	echo "[$(date +%H:%M:%S)] $*"
}

stop_all() {   # stop every process of ours and remove this run's node folders
	for h in "${ALL_HOSTS[@]}"; do
		rsh "$h" "pkill -9 -u $KUSER -f '$BIN/(server|router|client) ' ; rm -rf $NODE_TMP_BASE" 2>/dev/null
	done
}

fetch_results() {
	log "Copying run files from Khoury"
	rsync -a "$KUSER@$ROUTER_HOST.$DOMAIN:$REMOTE_RUN/" "$WORK/"
}

publish() {   # replace output/e2/ with the flat files of this run
	rm -rf "$OUT_DIR"
	mkdir -p "$OUT_DIR"
	cp "$WORK/results.csv" "$OUT_DIR/e2_results.csv"
	cp "$WORK/summary.csv" "$OUT_DIR/e2_summary.csv"
	cp "$WORK/summary.txt" "$OUT_DIR/e2_summary.txt"
	build_raw "$WORK" > "$OUT_DIR/e2_raw.txt"
	log "Results written to $OUT_DIR"
}

build_raw() {   # build_raw <dir>: every text file of the run, one after another, each under a heading
	local d=$1 f
	for f in machines.txt build.txt; do
		[ -f "$d/$f" ] && { echo "===== $f"; cat "$d/$f"; echo; }
	done
	(cd "$d" && find . -type f ! -name machines.txt ! -name build.txt ! -name '*.csv' ! -name summary.txt | sort) |
	while read -r f; do
		echo "===== ${f#./}"; cat "$d/$f"; echo
	done
}

write_failed() {   # a failed run leaves the last completed results untouched
	mkdir -p "$OUT_DIR"
	{
		echo "Run $RUN_ID did not complete. The other files in this folder are from the last completed run."
		echo
		[ -f "$WORK/summary.txt" ] && cat "$WORK/summary.txt"
		echo
		build_raw "$WORK"
	} > "$OUT_DIR/${EXP}_failed.txt"
	log "Run did not complete, see $OUT_DIR/${EXP}_failed.txt"
}

finish() {
	log "Stopping all processes and removing node folders"
	stop_all
	fetch_results
	if [ "$COMPLETED" = "1" ]; then publish; else write_failed; fi
	rm -rf "$WORK"
}

fail() {
	log "FAILED: $*"
	echo "FAILED: $*" >> "$WORK/summary.txt"
	exit 1
}

# ---------------------------------------------------------------- preflight
log "Run $RUN_ID"

# always stop processes, copy run files back and write output/, even on failure
trap finish EXIT

log "Checking machines"
: > "$WORK/machines.txt"
IP_LIST=""                       # "host ip" lines (macOS bash 3.2 has no associative arrays)
for h in "${ALL_HOSTS[@]}"; do
	info=$(rsh "$h" 'echo "$(hostname -i) load=$(cut -d" " -f1 /proc/loadavg) users=$(who | cut -d" " -f1 | sort -u | wc -l)"') \
		|| fail "cannot reach $h"
	IP_LIST+="$h ${info%% *}"$'\n'
	echo "$h $info" | tee -a "$WORK/machines.txt"
done
ip_of() { echo "$IP_LIST" | awk -v h="$1" '$1 == h { print $2 }'; }

log "Copying code and datasets to Khoury (~/$REMOTE_BASE)"
rsync -a --exclude '*.o' --exclude '.DS_Store' --exclude client --exclude router --exclude server \
	"$REPO_DIR/factory_src" "$REPO_DIR/datasets" "$KUSER@$ROUTER_HOST.$DOMAIN:$REMOTE_BASE/" \
	|| fail "copy to Khoury failed"

log "Building on $ROUTER_HOST: make clean && make"
rsh "$ROUTER_HOST" "cd $BIN && make clean && make" > "$WORK/build.txt" 2>&1 \
	|| fail "build failed (see build.txt)"
rsh "$ROUTER_HOST" "test -x $BIN/server && test -x $BIN/router && test -x $BIN/client" \
	|| fail "binaries missing in ~/$BIN after build"
log "Build OK"

log "Checking dataset on Khoury"
sha=$(rsh "$ROUTER_HOST" "sha256sum $REMOTE_BASE/$DATASET" | cut -d' ' -f1)
[ "$sha" = "$DATASET_SHA256" ] || fail "dataset checksum $sha does not match $DATASET_SHA256"
log "Dataset checksum OK"

log "Checking ports 52000-52199 are free"
for h in "${ALL_HOSTS[@]}"; do
	busy=$(rsh "$h" "ss -ltn | grep -c ':52[01][0-9][0-9] '")
	[ "$busy" = "0" ] || fail "a port in 52000-52199 is already in use on $h"
done

rsh "$ROUTER_HOST" "mkdir -p $REMOTE_RUN"

# ---------------------------------------------------------------- one trial
CSV_HEADER="run_id,trial,shards,repeat,completed_writes,avg_latency_us,min_latency_us,max_latency_us,writes_per_s,put_seconds"
ALL_COMPLETE=yes                 # every trial completed all CLIENTS x OPS writes
CSV_ROWS=""

run_trial() {   # run_trial <number of shards> <repeat>
	local n=$1 rep=$2
	local trial=n${n}_r${rep}
	local trial_dir=$REMOTE_RUN/$trial
	local node_tmp=$NODE_TMP_BASE/$trial
	local s i h

	log "=== Trial $trial: $n shard(s) x 3 nodes, repeat $rep"

	# config for this trial
	local config_text=""
	for ((s = 0; s < n; s++)); do
		read -r -a hosts <<< "${SHARD_HOSTS[$s]}"
		for i in 0 1 2; do
			config_text+="$s $(ip_of "${hosts[$i]}") $((NODE_PORT_BASE + s * 10 + i)) ${ROLES[$i]}"$'\n'
		done
	done
	rsh "$ROUTER_HOST" "mkdir -p $trial_dir/logs && cat > $trial_dir/config.txt" <<< "$config_text"

	# router; only nohup is put in the background, so the SSH call returns at once
	rsh "$ROUTER_HOST" "cd $trial_dir || exit 1; nohup ~/$BIN/router $ROUTER_PORT config.txt \
		> logs/router_$ROUTER_HOST.log 2>&1 < /dev/null &"

	# nodes in chain order, each waits until it prints its recovery time
	for ((s = 0; s < n; s++)); do
		read -r -a hosts <<< "${SHARD_HOSTS[$s]}"
		for i in 0 1 2; do
			h=${hosts[$i]}
			local r=${ROLES[$i]}
			local log_file=$trial_dir/logs/server_${s}_${r}_$h.log
			rsh "$h" "mkdir -p $node_tmp/${s}_$r && cd $node_tmp/${s}_$r || exit 1; nohup ~/$BIN/server \
				~/$trial_dir/config.txt $s $r > ~/$log_file 2>&1 < /dev/null &"
			local ready=0
			for _ in $(seq 1 60); do
				if rsh "$h" "grep -q 'Recovery time' ~/$log_file" 2>/dev/null; then ready=1; break; fi
				sleep 0.5
			done
			[ "$ready" = "1" ] || fail "trial $trial: shard $s $r on $h did not become ready"
		done
	done
	log "  router and $((n * 3)) nodes ready"
	sleep 1

	# measured part: 8 clients x 10,000 Puts
	log "  Put: $CLIENTS clients x $OPS writes"
	rsh "$CLIENT_HOST" "cd $trial_dir && timeout 900 ~/$BIN/client $(ip_of "$ROUTER_HOST") $ROUTER_PORT \
		$CLIENTS $OPS 1 ~/$REMOTE_BASE/$DATASET > put.txt 2>&1"
	local stats
	stats=$(rsh "$ROUTER_HOST" "head -1 $trial_dir/put.txt")
	local avg mn mx tput
	read -r avg mn mx tput <<< "$stats"
	[ -n "${tput:-}" ] || fail "trial $trial: no stats line from the client"
	local done_ops
	done_ops=$(rsh "$ROUTER_HOST" "awk '\$1 == \"ops\" { print \$2 }' $trial_dir/put.txt")
	[ -n "$done_ops" ] || fail "trial $trial: no completed-operation count from the client"
	[ "$done_ops" = "$((CLIENTS * OPS))" ] || ALL_COMPLETE=no
	local secs
	secs=$(awk -v ops="$done_ops" -v t="$tput" 'BEGIN { printf "%.1f", ops / t }')
	log "  $tput writes/s (avg latency $avg us, $secs s, $done_ops writes completed)"
	CSV_ROWS+="$RUN_ID,$trial,$n,$rep,$done_ops,$avg,$mn,$mx,$tput,$secs"$'\n'

	# stop everything and wipe the WAL folders before the next trial
	stop_all
	for h in "${ALL_HOSTS[@]}"; do
		left=$(rsh "$h" "pgrep -u $KUSER -fc '$BIN/(server|router|client) '")
		[ "$left" = "0" ] || fail "trial $trial: processes still running on $h after stop"
	done
}

# ---------------------------------------------------------------- experiment
for ((rep = 1; rep <= REPEATS; rep++)); do
	for n in "${SHARD_COUNTS[@]}"; do
		run_trial "$n" "$rep"
	done
done

# ---------------------------------------------------------------- result
printf "%s\n%s" "$CSV_HEADER" "$CSV_ROWS" > "$WORK/results.csv"

MEANS=$(printf "%s" "$CSV_ROWS" | awk -F, '
	{ sum[$3] += $9; cnt[$3]++; if (!($3 in mn) || $9 < mn[$3]) mn[$3] = $9; if ($9 > mx[$3]) mx[$3] = $9 }
	END { for (n = 1; n <= 3; n++) printf "%d %.3f %.3f %.3f\n", n, sum[n] / cnt[n], mn[n], mx[n] }')
m1=$(echo "$MEANS" | awk '$1 == 1 { print $2 }')
m2=$(echo "$MEANS" | awk '$1 == 2 { print $2 }')
m3=$(echo "$MEANS" | awk '$1 == 3 { print $2 }')
ratio=$(awk -v a="$m3" -v b="$m1" 'BEGIN { printf "%.3f", a / b }')
increases=$(awk -v a="$m1" -v b="$m2" -v c="$m3" 'BEGIN { print (b > a && c > b) ? "yes" : "no" }')
ratio_ok=$(awk -v r="$ratio" 'BEGIN { print (r >= 1.8) ? "yes" : "no" }')
if [ "$increases" = "yes" ] && [ "$ratio_ok" = "yes" ]; then RESULT=PASS; else RESULT=FAIL; fi

{
	echo "shards,mean_writes_per_s,min_writes_per_s,max_writes_per_s,speedup_vs_1_shard"
	echo "$MEANS" | awk -v b="$m1" '{ printf "%d,%s,%s,%s,%.3f\n", $1, $2, $3, $4, $2 / b }'
} > "$WORK/summary.csv"

SUMMARY="E2 Write Scalability  run $RUN_ID
topology        1, 2, 3 shards x 3 nodes; router $ROUTER_HOST, client $CLIENT_HOST
                shard 0 = ${SHARD_HOSTS[0]}, shard 1 = ${SHARD_HOSTS[1]}, shard 2 = ${SHARD_HOSTS[2]}
dataset         $DATASET (sha256 $DATASET_SHA256)
workload        $CLIENTS clients x $OPS Puts per trial, $REPEATS repeats per shard count
all completed   $ALL_COMPLETE (every trial completed $((CLIENTS * OPS)) writes)
mean writes/s   1 shard $m1, 2 shards $m2, 3 shards $m3
3 vs 1 shard    ${ratio}x (needs >= 1.8)
increases       $increases (1 < 2 < 3 shards)
pass rule       throughput increases with shard count and 3 shards >= 1.8 x 1 shard
result          $RESULT"
echo "$SUMMARY" > "$WORK/summary.txt"

echo
cat "$WORK/results.csv"
echo
cat "$WORK/summary.csv"
echo
echo "$SUMMARY"

COMPLETED=1

# keep only the latest result on Khoury (on the Mac, publish replaces output/e2/)
rsh "$ROUTER_HOST" "cd $REMOTE_BASE/runs && for d in e2_*; do [ \"\$d\" = $RUN_ID ] || rm -rf \"\$d\"; done"
