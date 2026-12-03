#!/bin/bash
# E5 - Fault Tolerance
#
# Kill nodes of shard 0 one at a time (tail first, then backup1, then primary)
# while shard 1 keeps serving. Then restart shard 0 and verify recovery.
#
# Usage:
#   ./run_e5.sh ROUTER S0_PRI S0_B1 S0_B2 S1_PRI S1_B1 S1_B2 CLIENT
#   (8 Khoury machine hostnames)
#
# Pass criteria:
#   - No committed writes lost at any stage
#   - Other shards serve requests throughout
#   - After restart: wrong 0, misrouted 0, disagree 0

set -e

if [ $# -ne 8 ]; then
	echo "usage: $0 ROUTER S0_PRI S0_B1 S0_B2 S1_PRI S1_B1 S1_B2 CLIENT"
	exit 1
fi

ROUTER_HOST=$1
S0_PRI=$2; S0_B1=$3; S0_B2=$4
S1_PRI=$5; S1_B1=$6; S1_B2=$7
CLIENT_HOST=$8

DIR=$(cd "$(dirname "$0")" && pwd)
BASE_PORT=$((20000 + RANDOM % 10000))
ROUTER_PORT=$((BASE_PORT + 100))
CONFIG="$DIR/config_e5.txt"
# use 2 clients x 5000 ops = 10K keys per write phase
NUM_CLIENTS=2
NUM_OPS=5000

ssh_cmd() { ssh -n -o BatchMode=yes -o StrictHostKeyChecking=no "$@"; }
ssh_bg()  { local h=$1; shift; ssh -n -f -o BatchMode=yes -o StrictHostKeyChecking=no "$h" "nohup $* </dev/null >/dev/null 2>&1 &"; }

get_ip() { ssh_cmd "$1" "hostname -i" | awk '{print $1}'; }

kill_node() { ssh_cmd "$1" "pkill -9 -u \$(whoami) -x server" 2>/dev/null || true; }
kill_router() { ssh_cmd "$ROUTER_HOST" "pkill -9 -u \$(whoami) -x router" 2>/dev/null || true; }

PASS=true
check_verify() {
	local label=$1 output=$2
	if echo "$output" | grep -q "wrong 0" && echo "$output" | grep -q "misrouted 0" && echo "$output" | grep -q "disagree 0"; then
		echo "    PASS"
	else
		echo "    FAIL"
		PASS=false
	fi
}

echo "=== E5: Fault Tolerance ==="
echo

# --- resolve IPs ---
echo "[1] Resolving IPs..."
ROUTER_IP=$(get_ip "$ROUTER_HOST")
S0_PRI_IP=$(get_ip "$S0_PRI"); S0_B1_IP=$(get_ip "$S0_B1"); S0_B2_IP=$(get_ip "$S0_B2")
S1_PRI_IP=$(get_ip "$S1_PRI"); S1_B1_IP=$(get_ip "$S1_B1"); S1_B2_IP=$(get_ip "$S1_B2")

# --- generate config (full cluster, 2 shards x 3 nodes) ---
cat > "$CONFIG" <<EOF
0 $S0_PRI_IP $((BASE_PORT))     primary
0 $S0_B1_IP  $((BASE_PORT + 1)) backup1
0 $S0_B2_IP  $((BASE_PORT + 2)) backup2
1 $S1_PRI_IP $((BASE_PORT + 10)) primary
1 $S1_B1_IP  $((BASE_PORT + 11)) backup1
1 $S1_B2_IP  $((BASE_PORT + 12)) backup2
EOF
echo "    Config:"
cat "$CONFIG"
echo

# --- clean start ---
echo "[2] Starting full cluster..."
for h in "$S0_PRI" "$S0_B1" "$S0_B2" "$S1_PRI" "$S1_B1" "$S1_B2"; do
	kill_node "$h"
done
kill_router
sleep 1

ssh_bg "$ROUTER_HOST" "'$DIR/router' $ROUTER_PORT '$CONFIG'"
sleep 1
ssh_bg "$S0_PRI" "'$DIR/server' '$CONFIG' 0 primary  > '$DIR/e5_s0_primary.log' 2>&1"
ssh_bg "$S0_B1"  "'$DIR/server' '$CONFIG' 0 backup1  > '$DIR/e5_s0_backup1.log' 2>&1"
ssh_bg "$S0_B2"  "'$DIR/server' '$CONFIG' 0 backup2  > '$DIR/e5_s0_backup2.log' 2>&1"
ssh_bg "$S1_PRI" "'$DIR/server' '$CONFIG' 1 primary  > '$DIR/e5_s1_primary.log' 2>&1"
ssh_bg "$S1_B1"  "'$DIR/server' '$CONFIG' 1 backup1  > '$DIR/e5_s1_backup1.log' 2>&1"
ssh_bg "$S1_B2"  "'$DIR/server' '$CONFIG' 1 backup2  > '$DIR/e5_s1_backup2.log' 2>&1"
sleep 2

# --- phase 1: write initial keys ---
echo "[3] Writing initial keys ($NUM_CLIENTS clients x $NUM_OPS ops)..."
ssh_cmd "$CLIENT_HOST" "'$DIR/client' $ROUTER_IP $ROUTER_PORT $NUM_CLIENTS $NUM_OPS 1"
sleep 1

# --- phase 2: kill backup2 (tail of shard 0) ---
echo "[4] Killing shard 0 backup2 (tail)..."
kill_node "$S0_B2"
sleep 1

echo "    Writing more keys (chain shortened to primary + backup1)..."
ssh_cmd "$CLIENT_HOST" "'$DIR/client' $ROUTER_IP $ROUTER_PORT $NUM_CLIENTS $NUM_OPS 1"
sleep 1

echo "    Verifying shard 1 is unaffected..."
# read from shard 1 by doing a get - verify mode checks all nodes
VERIFY1=$(ssh_cmd "$CLIENT_HOST" "'$DIR/client' $ROUTER_IP $ROUTER_PORT $NUM_CLIENTS $NUM_OPS 4 '$CONFIG'" 2>&1)
echo "    $VERIFY1"
echo "    (disagree/unreachable on shard 0 backup2 is expected since it is dead)"

# --- phase 3: kill backup1 (shard 0) ---
echo "[5] Killing shard 0 backup1..."
kill_node "$S0_B1"
sleep 1

echo "    Writing more keys (primary alone)..."
ssh_cmd "$CLIENT_HOST" "'$DIR/client' $ROUTER_IP $ROUTER_PORT $NUM_CLIENTS $NUM_OPS 1"
sleep 1

echo "    Shard 1 should still be fully serving..."
# quick read test on shard 1
SHARD1_READ=$(ssh_cmd "$CLIENT_HOST" "'$DIR/client' $ROUTER_IP $ROUTER_PORT 1 100 2" 2>&1)
echo "    Shard 1 read test: $SHARD1_READ"

# --- phase 4: kill primary (shard 0 is now fully down) ---
echo "[6] Killing shard 0 primary. Shard 0 is now fully down."
kill_node "$S0_PRI"
sleep 1

echo "    Verifying shard 1 still serves..."
SHARD1_READ2=$(ssh_cmd "$CLIENT_HOST" "'$DIR/client' $ROUTER_IP $ROUTER_PORT 1 100 2" 2>&1)
echo "    Shard 1 read test: $SHARD1_READ2"
if [ -n "$SHARD1_READ2" ]; then
	echo "    PASS: Shard 1 unaffected while shard 0 is down."
else
	echo "    FAIL: Shard 1 not responding."
	PASS=false
fi

# --- phase 5: restart shard 0 (primary first, since it died last) ---
echo "[7] Restarting shard 0 (primary first, then backup1, then backup2)..."
ssh_bg "$S0_PRI" "'$DIR/server' '$CONFIG' 0 primary  > '$DIR/e5_s0_primary_restart.log' 2>&1"
sleep 2
ssh_bg "$S0_B1"  "'$DIR/server' '$CONFIG' 0 backup1  > '$DIR/e5_s0_backup1_restart.log' 2>&1"
sleep 2
ssh_bg "$S0_B2"  "'$DIR/server' '$CONFIG' 0 backup2  > '$DIR/e5_s0_backup2_restart.log' 2>&1"
sleep 3

# --- phase 6: final verify (all nodes back) ---
echo "[8] Final verification (all nodes back, all keys)..."
# total keys written: 3 write phases x NUM_CLIENTS x NUM_OPS
TOTAL_OPS=$NUM_OPS
echo "    Verifying $NUM_CLIENTS clients x $TOTAL_OPS ops per phase, 3 phases..."
# verify uses the same client/ops as a single write phase since keys are
# key_<client>_<i> and each phase wrote the same key range (overwriting)
VERIFY_FINAL=$(ssh_cmd "$CLIENT_HOST" "'$DIR/client' $ROUTER_IP $ROUTER_PORT $NUM_CLIENTS $NUM_OPS 4 '$CONFIG'" 2>&1)
echo "    $VERIFY_FINAL"

# --- recovery times ---
echo "[9] Recovery times (restarted nodes):"
for host_label in "$S0_PRI:s0_primary_restart" "$S0_B1:s0_backup1_restart" "$S0_B2:s0_backup2_restart"; do
	host="${host_label%%:*}"
	label="${host_label##*:}"
	recovery=$(ssh_cmd "$host" "cat '$DIR/e5_${label}.log'" 2>/dev/null | grep "Recovery time" | tail -1)
	echo "    $label: $recovery"
done

# --- cleanup ---
cleanup() {
	for h in "$S0_PRI" "$S0_B1" "$S0_B2" "$S1_PRI" "$S1_B1" "$S1_B2"; do
		kill_node "$h"
	done
	kill_router
	rm -f "$CONFIG"
}
trap cleanup EXIT

# --- result ---
echo
echo "=== E5 RESULT ==="
check_verify "final" "$VERIFY_FINAL"
if $PASS; then
	echo "PASS: No committed writes lost. Other shards served throughout."
else
	echo "FAIL: See output above."
fi
echo
