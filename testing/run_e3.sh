#!/bin/bash
# E3 - Read Scalability
#
# Runs on the Mac. Copies the code and datasets to ~/bsds_kv on Khoury, runs
# make clean && make there, then for 1 shard with 1, 2 and 3 replicas
# (primary; primary + backup1; primary + backup1 + backup2) starts a fresh
# cluster plus a router, loads the fixed dataset with 8 clients x 10,000 Puts
# (not measured), then runs Gets of the same keys through the router from
# several client machines at the same time (each 8 clients x 10,000 Gets) and
# records total reads per second as the sum of the machines' stats lines.
# The router spreads reads round-robin over all replicas of the shard.
# Each replica count is run REPEATS times; trials alternate between replica
# counts (1, 2, 3, 1, 2, 3, ...). Every trial starts from empty WAL folders.
# Results are written flat to output/e3/ on the Mac: e3_results.csv (one row
# per trial), e3_summary.csv (one row per replica count), e3_summary.txt
# (PASS/FAIL) and e3_raw.txt (configs, client output and server logs).
#
# Pass (instruction set): read throughput increases with more replicas
# (means used: 1 < 2 < 3 replicas).
#
# Keeps only the latest completed run in output/e3/ and ~/bsds_kv/runs/. A run
# that does not complete leaves the previous results and adds e3_failed.txt.
# Needs passwordless SSH.

set -u

# ---------------------------------------------------------------- settings
KUSER=YOUR_KHOURY_USERNAME      # replace with your Khoury username (passwordless SSH key required)
DOMAIN=khoury.northeastern.edu

ROUTER_HOST=linux-071
CLIENT_HOST=linux-072                          # load client
READ_CLIENT_HOSTS=(linux-072 linux-076 linux-077 linux-078)   # read clients, run at the same time
NODE_HOSTS=(linux-073 linux-074 linux-075)     # primary backup1 backup2 of shard 0
ROLES=(primary backup1 backup2)

REPLICA_COUNTS=(1 2 3)
REPEATS=3

ROUTER_PORT=52000              # instruction set: ports in 10000-65535
NODE_PORT_BASE=52100            # node port = base + role index (shard 0)

CLIENTS=8
OPS=10000
DATASET=datasets/e2_e3_throughput.tsv
DATASET_SHA256=7638a3998821feae51b6a8a558e7872d413411a373a68a280dc6af715ab002ce

REMOTE_BASE=bsds_kv                                  # in the Khoury home directory
BIN=$REMOTE_BASE/factory_src
RUN_ID=e3_$(date +%Y%m%d_%H%M%S)
REMOTE_RUN=$REMOTE_BASE/runs/$RUN_ID                 # shared home: configs, logs, outputs
NODE_TMP_BASE=/tmp/bsds_kv_$KUSER/$RUN_ID            # local disk on each node: WAL, snapshot

REPO_DIR=$(cd "$(dirname "$0")/.." && pwd)
EXP=e3
OUT_DIR=$REPO_DIR/output/e3      # flat: e3_results.csv, e3_summary.csv, e3_summary.txt, e3_raw.txt
WORK=$(mktemp -d)                # run files are collected here, then written flat to OUT_DIR
COMPLETED=0

ALL_HOSTS=("$ROUTER_HOST" "${READ_CLIENT_HOSTS[@]}" "${NODE_HOSTS[@]}")   # includes CLIENT_HOST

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

publish() {   # replace output/e3/ with the flat files of this run
	rm -rf "$OUT_DIR"
	mkdir -p "$OUT_DIR"
	cp "$WORK/results.csv" "$OUT_DIR/e3_results.csv"
	cp "$WORK/summary.csv" "$OUT_DIR/e3_summary.csv"
	cp "$WORK/summary.txt" "$OUT_DIR/e3_summary.txt"
	build_raw "$WORK" > "$OUT_DIR/e3_raw.txt"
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
CSV_HEADER="run_id,trial,replicas,repeat,completed_reads,avg_latency_us,min_latency_us,max_latency_us,reads_per_s,get_seconds,load_completed_writes,load_writes_per_s,per_machine_reads_per_s,per_machine_get_seconds,cpu_busy_pct_router,cpu_busy_pct_replicas,cpu_busy_pct_client_072,router_net_mb_per_s,router_core_busy_pct,router_max_core_busy_pct,router_busiest_core_softirq_pct,replica_max_core_busy_pct"
ALL_COMPLETE=yes                 # every trial loaded and read all CLIENTS x OPS records
CSV_ROWS=""

snapshot() {   # snapshot <file> <host>...: time, CPU counters and eth0 bytes of each host
	local out=$1 h
	shift
	: > "$out"
	for h in "$@"; do
		echo "host $h" >> "$out"
		rsh "$h" "date +%s.%N; head -1 /proc/stat; awk '\$1 == \"eth0:\" { print \$2, \$10 }' /proc/net/dev; grep '^cpu[0-9]' /proc/stat" >> "$out"
	done
}

usage() {   # usage <before file> <after file> <host>: "cpu_busy_pct net_mb_per_s" between the snapshots
	awk -v h="$3" '
		$1 == "host" { cur = $2; line = 0; next }
		cur == h {
			line++
			f = (FILENAME == ARGV[1]) ? 1 : 2
			if (line == 1) t[f] = $1
			if (line == 2) { tot = 0; for (i = 2; i <= 9; i++) tot += $i; T[f] = tot; B[f] = $2 + $3 + $4 + $7 + $8 }
			if (line == 3 && $1 !~ /^cpu/) N[f] = $1 + $2
		}
		END { printf "%.1f %.1f\n", 100 * (B[2] - B[1]) / (T[2] - T[1]), (N[2] - N[1]) / (t[2] - t[1]) / 1e6 }
	' "$1" "$2"
}

core_usage() {   # core_usage <before file> <after file> <host>: "max_core_busy_pct busiest_core softirq_pct_of_busiest busy_pct_per_core(a;b;...)"
	awk -v h="$3" '
		$1 == "host" { cur = $2; next }
		cur == h && $1 ~ /^cpu[0-9]+$/ {
			f = (FILENAME == ARGV[1]) ? 1 : 2
			c = substr($1, 4) + 0
			tot = 0; for (i = 2; i <= 9; i++) tot += $i
			T[f, c] = tot; B[f, c] = $2 + $3 + $4 + $7 + $8; S[f, c] = $8
			if (c + 1 > n) n = c + 1
		}
		END {
			best = -1; list = ""
			for (c = 0; c < n; c++) {
				dt = T[2, c] - T[1, c]
				busy = (dt > 0) ? 100 * (B[2, c] - B[1, c]) / dt : 0
				soft = (dt > 0) ? 100 * (S[2, c] - S[1, c]) / dt : 0
				list = list (c ? ";" : "") sprintf("%.1f", busy)
				if (busy > best) { best = busy; bc = c; bs = soft }
			}
			printf "%.1f cpu%d %.1f %s\n", best, bc, bs, list
		}
	' "$1" "$2"
}

client_stats() {   # client_stats <file>: "avg min max throughput ops" from a client output file
	rsh "$ROUTER_HOST" "awk 'NR == 1 { s = \$1 \" \" \$2 \" \" \$3 \" \" \$4 } \$1 == \"ops\" { o = \$2 } END { print s, o }' $1"
}

run_trial() {   # run_trial <number of replicas> <repeat>
	local n=$1 rep=$2
	local trial=n${n}_r${rep}
	local trial_dir=$REMOTE_RUN/$trial
	local node_tmp=$NODE_TMP_BASE/$trial
	local i h

	log "=== Trial $trial: 1 shard x $n replica(s), repeat $rep"

	# config for this trial: the first n nodes of the chain
	local config_text=""
	for ((i = 0; i < n; i++)); do
		config_text+="0 $(ip_of "${NODE_HOSTS[$i]}") $((NODE_PORT_BASE + i)) ${ROLES[$i]}"$'\n'
	done
	rsh "$ROUTER_HOST" "mkdir -p $trial_dir/logs && cat > $trial_dir/config.txt" <<< "$config_text"

	# router; only nohup is put in the background, so the SSH call returns at once
	rsh "$ROUTER_HOST" "cd $trial_dir || exit 1; nohup ~/$BIN/router $ROUTER_PORT config.txt \
		> logs/router_$ROUTER_HOST.log 2>&1 < /dev/null &"

	# nodes in chain order, each waits until it prints its recovery time
	for ((i = 0; i < n; i++)); do
		h=${NODE_HOSTS[$i]}
		local r=${ROLES[$i]}
		local log_file=$trial_dir/logs/server_0_${r}_$h.log
		rsh "$h" "mkdir -p $node_tmp/0_$r && cd $node_tmp/0_$r || exit 1; nohup ~/$BIN/server \
			~/$trial_dir/config.txt 0 $r > ~/$log_file 2>&1 < /dev/null &"
		local ready=0
		for _ in $(seq 1 60); do
			if rsh "$h" "grep -q 'Recovery time' ~/$log_file" 2>/dev/null; then ready=1; break; fi
			sleep 0.5
		done
		[ "$ready" = "1" ] || fail "trial $trial: $r on $h did not become ready"
	done
	log "  router and $n node(s) ready"
	sleep 1

	local client_cmd="~/$BIN/client $(ip_of "$ROUTER_HOST") $ROUTER_PORT $CLIENTS $OPS"

	# load the fixed dataset (not measured)
	log "  Load: $CLIENTS clients x $OPS Puts (not measured)"
	rsh "$CLIENT_HOST" "cd $trial_dir && timeout 900 $client_cmd 1 ~/$REMOTE_BASE/$DATASET > load.txt 2>&1"
	local l_avg l_mn l_mx l_tput l_ops
	read -r l_avg l_mn l_mx l_tput l_ops <<< "$(client_stats "$trial_dir/load.txt")"
	[ -n "${l_ops:-}" ] || fail "trial $trial: no stats from the load client"
	[ "$l_ops" = "$((CLIENTS * OPS))" ] || ALL_COMPLETE=no
	log "  loaded $l_ops records at $l_tput writes/s"

	# measured part: every read client machine runs 8 clients x 10,000 Gets of
	# the same keys, all machines at the same time
	log "  Get: ${#READ_CLIENT_HOSTS[@]} machines x $CLIENTS clients x $OPS reads, at the same time"
	# CPU and network counters right before and right after the read phase
	local sample_hosts=("$ROUTER_HOST" "${NODE_HOSTS[@]:0:$n}" "$CLIENT_HOST")
	snapshot "$WORK/usage_${trial}_before.txt" "${sample_hosts[@]}"
	for h in "${READ_CLIENT_HOSTS[@]}"; do
		rsh "$h" "cd $trial_dir && timeout 900 $client_cmd 2 ~/$REMOTE_BASE/$DATASET > get_$h.txt 2>&1" &
	done
	wait
	snapshot "$WORK/usage_${trial}_after.txt" "${sample_hosts[@]}"
	local u_router u_net u_client u_replicas="" u_r
	read -r u_router u_net <<< "$(usage "$WORK/usage_${trial}_before.txt" "$WORK/usage_${trial}_after.txt" "$ROUTER_HOST")"
	read -r u_client _ <<< "$(usage "$WORK/usage_${trial}_before.txt" "$WORK/usage_${trial}_after.txt" "$CLIENT_HOST")"
	for ((i = 0; i < n; i++)); do
		read -r u_r _ <<< "$(usage "$WORK/usage_${trial}_before.txt" "$WORK/usage_${trial}_after.txt" "${NODE_HOSTS[$i]}")"
		u_replicas+="${u_replicas:+;}$u_r"
	done
	local rc_max rc_core rc_soft rc_list rep_max="" r_max
	read -r rc_max rc_core rc_soft rc_list <<< "$(core_usage "$WORK/usage_${trial}_before.txt" "$WORK/usage_${trial}_after.txt" "$ROUTER_HOST")"
	for ((i = 0; i < n; i++)); do
		read -r r_max _ <<< "$(core_usage "$WORK/usage_${trial}_before.txt" "$WORK/usage_${trial}_after.txt" "${NODE_HOSTS[$i]}")"
		rep_max+="${rep_max:+;}$r_max"
	done
	log "  CPU busy: router $u_router%, replicas $u_replicas%, client $CLIENT_HOST $u_client%; router network $u_net MB/s"
	log "  Router per core: $rc_list% (busiest $rc_core at $rc_max%, of which softirq $rc_soft%); busiest core per replica: $rep_max%"
	local per_machine="" tput=0 done_ops=0 avg_sum=0 mn="" mx=0 secs=0 secs_list=""
	local m_avg m_mn m_mx m_tput m_ops m_secs
	for h in "${READ_CLIENT_HOSTS[@]}"; do
		read -r m_avg m_mn m_mx m_tput m_ops <<< "$(client_stats "$trial_dir/get_$h.txt")"
		[ -n "${m_ops:-}" ] || fail "trial $trial: no stats from the read client on $h"
		[ "$m_ops" = "$((CLIENTS * OPS))" ] || ALL_COMPLETE=no
		m_secs=$(awk -v o="$m_ops" -v t="$m_tput" 'BEGIN { printf "%.1f", o / t }')
		per_machine+="${per_machine:+;}$m_tput"
		secs_list+="${secs_list:+;}$m_secs"
		tput=$(awk -v a="$tput" -v b="$m_tput" 'BEGIN { printf "%.3f", a + b }')
		done_ops=$((done_ops + m_ops))
		avg_sum=$(awk -v a="$avg_sum" -v b="$m_avg" 'BEGIN { printf "%.3f", a + b }')
		mn=$(awk -v a="$mn" -v b="$m_mn" 'BEGIN { printf "%.3f", (a == "" || b < a) ? b : a }')
		mx=$(awk -v a="$mx" -v b="$m_mx" 'BEGIN { printf "%.3f", (b > a) ? b : a }')
		secs=$(awk -v a="$secs" -v b="$m_secs" 'BEGIN { printf "%.1f", (b > a) ? b : a }')
		log "    $h: $m_tput reads/s, $m_ops reads in $m_secs s"
	done
	# every machine does the same number of reads, so the average latency is the mean of the machines' averages
	local avg
	avg=$(awk -v a="$avg_sum" -v n="${#READ_CLIENT_HOSTS[@]}" 'BEGIN { printf "%.3f", a / n }')
	log "  $tput reads/s total (avg latency $avg us, longest machine $secs s, $done_ops reads completed)"
	CSV_ROWS+="$RUN_ID,$trial,$n,$rep,$done_ops,$avg,$mn,$mx,$tput,$secs,$l_ops,$l_tput,$per_machine,$secs_list,$u_router,$u_replicas,$u_client,$u_net,$rc_list,$rc_max,$rc_soft,$rep_max"$'\n'

	# stop everything and wipe the WAL folders before the next trial
	stop_all
	for h in "${ALL_HOSTS[@]}"; do
		left=$(rsh "$h" "pgrep -u $KUSER -fc '$BIN/(server|router|client) '")
		[ "$left" = "0" ] || fail "trial $trial: processes still running on $h after stop"
	done
}

# ---------------------------------------------------------------- experiment
for ((rep = 1; rep <= REPEATS; rep++)); do
	for n in "${REPLICA_COUNTS[@]}"; do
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
if [ "$increases" = "yes" ]; then RESULT=PASS; else RESULT=FAIL; fi

{
	echo "replicas,mean_reads_per_s,min_reads_per_s,max_reads_per_s,speedup_vs_1_replica"
	echo "$MEANS" | awk -v b="$m1" '{ printf "%d,%s,%s,%s,%.3f\n", $1, $2, $3, $4, $2 / b }'
} > "$WORK/summary.csv"

SUMMARY="E3 Read Scalability  run $RUN_ID
topology        1 shard with 1, 2, 3 replicas; router $ROUTER_HOST, client $CLIENT_HOST
                replicas = ${NODE_HOSTS[*]} (primary backup1 backup2)
dataset         $DATASET (sha256 $DATASET_SHA256)
workload        per trial: load $CLIENTS x $OPS Puts from $CLIENT_HOST (not measured), then Gets from ${#READ_CLIENT_HOSTS[@]} machines
                at the same time (${READ_CLIENT_HOSTS[*]}), each $CLIENTS clients x $OPS Gets
                ($(( ${#READ_CLIENT_HOSTS[@]} * CLIENTS )) clients, $(( ${#READ_CLIENT_HOSTS[@]} * CLIENTS * OPS )) reads per trial); $REPEATS repeats per replica count
all completed   $ALL_COMPLETE (every trial loaded $((CLIENTS * OPS)) records and every read machine completed $((CLIENTS * OPS)) reads)
mean reads/s    1 replica $m1, 2 replicas $m2, 3 replicas $m3 (sum over the read machines)
3 vs 1 replica  ${ratio}x
increases       $increases (1 < 2 < 3 replicas)
pass rule       read throughput increases with more replicas
result          $RESULT"
echo "$SUMMARY" > "$WORK/summary.txt"

echo
cat "$WORK/results.csv"
echo
cat "$WORK/summary.csv"
echo
echo "$SUMMARY"

COMPLETED=1

# keep only the latest result on Khoury (on the Mac, publish replaces output/e3/)
rsh "$ROUTER_HOST" "cd $REMOTE_BASE/runs && for d in e3_*; do [ \"\$d\" = $RUN_ID ] || rm -rf \"\$d\"; done"
