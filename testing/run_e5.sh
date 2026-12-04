#!/bin/bash
# E5 - Fault Tolerance
#
# Runs on the Mac. SSHes into the Khoury Linux machines, starts a fresh
# 2-shard x 3-node cluster plus a router, writes 50K keys through the
# router, then kills the nodes of shard 0 one at a time (backup2 first,
# then backup1, then primary) while shard 1 keeps serving. At each stage
# a small probe read confirms the router is still responding. After all
# shard 0 nodes are down, they are restarted (primary first, so the node
# with the most recent WAL is available for catch-up) and a full verify
# checks that no committed writes were lost.
# Results are written flat to output/e5/ on the Mac: e5_results.csv,
# e5_summary.txt (PASS/FAIL) and e5_raw.txt (config, client output,
# server logs including recovery times).
#
# Pass (instruction set): no committed writes lost, other shards serve
# requests throughout, and after restart: wrong 0, misrouted 0, disagree 0.
#
# Copies the code and datasets to ~/bsds_kv on Khoury and runs
# make clean && make there before the run. Needs passwordless SSH.
# Keeps only the latest completed run in output/e5/ and ~/bsds_kv/runs/.
# A run that does not complete leaves the previous results and adds
# e5_failed.txt.

set -u

# ---------------------------------------------------------------- settings
KUSER=YOUR_KHOURY_USERNAME      # replace with your Khoury username (passwordless SSH key required)
DOMAIN=khoury.northeastern.edu

ROUTER_HOST=linux-071
CLIENT_HOST=linux-072
SHARD0_HOSTS=(linux-073 linux-074 linux-075)   # primary backup1 backup2
SHARD1_HOSTS=(linux-076 linux-077 linux-078)   # primary backup1 backup2
ROLES=(primary backup1 backup2)

ROUTER_PORT=52000              # instruction set: ports in 10000-65535
NODE_PORT_BASE=52100            # node port = base + shard * 10 + role index

CLIENTS=5
OPS=10000                       # 5 clients x 10,000 = 50K keys
PROBE_CLIENTS=1
PROBE_OPS=50                    # small probe at each degradation stage
DATASET=datasets/e1_correctness.tsv
DATASET_SHA256=b2912915a5440e96fb2ceda6e9726d564359bb91d2daa6ed0fb80bb6f8edef6f
QUIESCE_SECONDS=2

REMOTE_BASE=bsds_kv                                  # in the Khoury home directory
BIN=$REMOTE_BASE/factory_src
RUN_ID=e5_$(date +%Y%m%d_%H%M%S)
REMOTE_RUN=$REMOTE_BASE/runs/$RUN_ID                 # shared home: config, logs, outputs
NODE_TMP=/tmp/bsds_kv_$KUSER/$RUN_ID                 # local disk on each node: WAL, snapshot

REPO_DIR=$(cd "$(dirname "$0")/.." && pwd)
EXP=e5
OUT_DIR=$REPO_DIR/output/e5      # flat: e5_results.csv, e5_summary.txt, e5_raw.txt
WORK=$(mktemp -d)                # run files are collected here, then written flat to OUT_DIR
COMPLETED=0

ALL_HOSTS=("$ROUTER_HOST" "$CLIENT_HOST" "${SHARD0_HOSTS[@]}" "${SHARD1_HOSTS[@]}")

# ---------------------------------------------------------------- helpers
rsh() {   # rsh <host> <command>
	ssh -o BatchMode=yes -o StrictHostKeyChecking=no -o ConnectTimeout=10 "$KUSER@$1.$DOMAIN" "$2"
}

log() {
	echo "[$(date +%H:%M:%S)] $*"
}

kill_node() {   # kill_node <host>: kill the server process on one host
	rsh "$1" "pkill -9 -u $KUSER -f '$BIN/server '" 2>/dev/null
}

stop_all() {
	for h in "${ALL_HOSTS[@]}"; do
		rsh "$h" "pkill -9 -u $KUSER -f '$BIN/(server|router|client) ' ; rm -rf $NODE_TMP" 2>/dev/null
	done
}

fetch_results() {
	log "Copying run files from Khoury"
	rsync -a -e 'ssh -o StrictHostKeyChecking=no' "$KUSER@$ROUTER_HOST.$DOMAIN:$REMOTE_RUN/" "$WORK/"
}

publish() {   # replace output/e5/ with the flat files of this run
	rm -rf "$OUT_DIR"
	mkdir -p "$OUT_DIR"
	cp "$WORK/summary.csv" "$OUT_DIR/e5_results.csv"
	cp "$WORK/summary.txt" "$OUT_DIR/e5_summary.txt"
	build_raw "$WORK" > "$OUT_DIR/e5_raw.txt"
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
rsync -a -e 'ssh -o StrictHostKeyChecking=no' --exclude '*.o' --exclude '.DS_Store' --exclude client --exclude router --exclude server \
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


# ---------------------------------------------------------------- config
CONFIG_TEXT=""
for i in 0 1 2; do
	CONFIG_TEXT+="0 $(ip_of "${SHARD0_HOSTS[$i]}") $((NODE_PORT_BASE + 0 * 10 + i)) ${ROLES[$i]}"$'\n'
done
for i in 0 1 2; do
	CONFIG_TEXT+="1 $(ip_of "${SHARD1_HOSTS[$i]}") $((NODE_PORT_BASE + 1 * 10 + i)) ${ROLES[$i]}"$'\n'
done
rsh "$ROUTER_HOST" "mkdir -p $REMOTE_RUN/logs && cat > $REMOTE_RUN/config.txt" <<< "$CONFIG_TEXT"
log "Config:"
printf "%s" "$CONFIG_TEXT"

# ---------------------------------------------------------------- start cluster
start_node() {   # start_node <host> <shard> <role> [log_suffix]
	local h=$1 s=$2 r=$3 suffix=${4:-}
	local log_file=$REMOTE_RUN/logs/server_${s}_${r}_${h}${suffix}.log
	rsh "$h" "mkdir -p $NODE_TMP/${s}_$r && cd $NODE_TMP/${s}_$r || exit 1; nohup ~/$BIN/server \
		~/$REMOTE_RUN/config.txt $s $r > ~/$log_file 2>&1 < /dev/null &"
	for _ in $(seq 1 60); do
		if rsh "$h" "grep -q 'Recovery time' ~/$log_file" 2>/dev/null; then
			log "  shard $s $r on $h ready: $(rsh "$h" "grep 'Recovery time' ~/$log_file")"
			return 0
		fi
		sleep 0.5
	done
	fail "shard $s $r on $h did not become ready"
}

log "Starting router on $ROUTER_HOST"
rsh "$ROUTER_HOST" "cd $REMOTE_RUN || exit 1; nohup ~/$BIN/router $ROUTER_PORT config.txt \
	> logs/router_$ROUTER_HOST.log 2>&1 < /dev/null &"

log "Starting shard nodes (primary -> backup1 -> backup2)"
for i in 0 1 2; do start_node "${SHARD0_HOSTS[$i]}" 0 "${ROLES[$i]}"; done
for i in 0 1 2; do start_node "${SHARD1_HOSTS[$i]}" 1 "${ROLES[$i]}"; done
sleep 1

# ---------------------------------------------------------------- write initial data
CLIENT_CMD="~/$BIN/client $(ip_of "$ROUTER_HOST") $ROUTER_PORT $CLIENTS $OPS"
PROBE_CMD="~/$BIN/client $(ip_of "$ROUTER_HOST") $ROUTER_PORT $PROBE_CLIENTS $PROBE_OPS"

log "Put: $CLIENTS clients x $OPS records from $DATASET (50K keys)"
rsh "$CLIENT_HOST" "cd $REMOTE_RUN && timeout 900 $CLIENT_CMD 1 ~/$REMOTE_BASE/$DATASET > put.txt 2>&1"
rsh "$ROUTER_HOST" "cat $REMOTE_RUN/put.txt"

log "Quiesce: waiting $QUIESCE_SECONDS s"
sleep "$QUIESCE_SECONDS"

# ---------------------------------------------------------------- kill sequence: shard 0 backup2 -> backup1 -> primary
log "Killing shard 0 backup2 (${SHARD0_HOSTS[2]})"
kill_node "${SHARD0_HOSTS[2]}"
sleep 1

log "Probe: $PROBE_CLIENTS x $PROBE_OPS Gets after killing backup2"
rsh "$CLIENT_HOST" "cd $REMOTE_RUN && timeout 300 $PROBE_CMD 2 ~/$REMOTE_BASE/$DATASET > probe_no_b2.txt 2>&1" || true
rsh "$ROUTER_HOST" "cat $REMOTE_RUN/probe_no_b2.txt" || true

log "Killing shard 0 backup1 (${SHARD0_HOSTS[1]})"
kill_node "${SHARD0_HOSTS[1]}"
sleep 1

log "Probe: $PROBE_CLIENTS x $PROBE_OPS Gets after killing backup1"
rsh "$CLIENT_HOST" "cd $REMOTE_RUN && timeout 300 $PROBE_CMD 2 ~/$REMOTE_BASE/$DATASET > probe_no_b1.txt 2>&1" || true
rsh "$ROUTER_HOST" "cat $REMOTE_RUN/probe_no_b1.txt" || true

log "Killing shard 0 primary (${SHARD0_HOSTS[0]}). Shard 0 is now fully down."
kill_node "${SHARD0_HOSTS[0]}"
sleep 1

log "Probe: $PROBE_CLIENTS x $PROBE_OPS Gets with shard 0 fully down (errors on shard 0 keys expected)"
rsh "$CLIENT_HOST" "cd $REMOTE_RUN && timeout 300 $PROBE_CMD 2 ~/$REMOTE_BASE/$DATASET > probe_shard0_down.txt 2>&1" || true
rsh "$ROUTER_HOST" "cat $REMOTE_RUN/probe_shard0_down.txt" || true

# ---------------------------------------------------------------- restart shard 0 (primary first)
log "Restarting shard 0 (primary -> backup1 -> backup2)"
for i in 0 1 2; do start_node "${SHARD0_HOSTS[$i]}" 0 "${ROLES[$i]}" "_restart"; done
sleep 1

# ---------------------------------------------------------------- final verify
log "Final verify: every key through the router and from all 6 replicas"
rsh "$CLIENT_HOST" "cd $REMOTE_RUN && timeout 900 $CLIENT_CMD 4 ~/$REMOTE_BASE/$DATASET config.txt > verify.txt 2>&1"
rsh "$ROUTER_HOST" "cat $REMOTE_RUN/verify.txt"

# ---------------------------------------------------------------- result
put_stats=$(rsh "$ROUTER_HOST" "head -1 $REMOTE_RUN/put.txt")
verify_line=$(rsh "$ROUTER_HOST" "grep '^keys ' $REMOTE_RUN/verify.txt")
[ -n "$verify_line" ] || fail "verify produced no result line"

field() { echo "$verify_line" | tr '\t' '\n' | awk -v k="$1" '$1 == k { print $2 }'; }
keys=$(field keys); wrong=$(field wrong); misrouted=$(field misrouted)
disagree=$(field disagree); unreachable=$(field unreachable)

log "Recovery times (restarted shard 0 nodes):"
RECOVERY_CSV=""
for i in 0 1 2; do
	h=${SHARD0_HOSTS[$i]}
	r=${ROLES[$i]}
	rt_line=$(rsh "$h" "grep 'Recovery time' ~/$REMOTE_RUN/logs/server_0_${r}_${h}_restart.log" 2>/dev/null || echo "")
	rt_ms=$(echo "$rt_line" | awk 'NF { printf "%d", $NF + 0.5 }')   # whole ms, rounded
	[ -z "$rt_ms" ] && rt_ms=0
	log "  shard 0 $r on $h: ${rt_ms} ms"
	RECOVERY_CSV+="${RECOVERY_CSV:+,}$rt_ms"
done

if [ "$wrong" = "0" ] && [ "$misrouted" = "0" ] && [ "$disagree" = "0" ]; then RESULT=PASS; else RESULT=FAIL; fi

read -r put_avg put_min put_max put_tput <<< "$put_stats"

SUMMARY="E5 Fault Tolerance  run $RUN_ID
topology        2 shards x 3 nodes, router $ROUTER_HOST, client $CLIENT_HOST
dataset         $DATASET (sha256 $DATASET_SHA256)
put             $CLIENTS clients x $OPS ops (50K keys): avg ${put_avg} us, min ${put_min} us, max ${put_max} us, ${put_tput} ops/s
kill sequence   shard 0: backup2 -> backup1 -> primary (${SHARD0_HOSTS[2]}, ${SHARD0_HOSTS[1]}, ${SHARD0_HOSTS[0]})
probe           $PROBE_CLIENTS x $PROBE_OPS Gets at each degradation stage (shard 1 serves throughout)
restart order   shard 0: primary -> backup1 -> backup2
verify          keys $keys, wrong $wrong, misrouted $misrouted, disagree $disagree, unreachable $unreachable
pass rule       wrong = 0, misrouted = 0, disagree = 0 after full restart
result          $RESULT"

rsh "$ROUTER_HOST" "cat > $REMOTE_RUN/summary.txt" <<< "$SUMMARY"
rsh "$ROUTER_HOST" "cat > $REMOTE_RUN/summary.csv" <<< "run_id,keys,wrong,misrouted,disagree,unreachable,put_avg_us,put_min_us,put_max_us,put_ops_per_s,s0_pri_recovery_ms,s0_b1_recovery_ms,s0_b2_recovery_ms,result
$RUN_ID,$keys,$wrong,$misrouted,$disagree,$unreachable,$put_avg,$put_min,$put_max,$put_tput,$RECOVERY_CSV,$RESULT"

echo
echo "$SUMMARY"

COMPLETED=1

# keep only the latest result on Khoury (on the Mac, publish replaces output/e5/)
rsh "$ROUTER_HOST" "cd $REMOTE_BASE/runs && for d in e5_*; do [ \"\$d\" = $RUN_ID ] || rm -rf \"\$d\"; done"
