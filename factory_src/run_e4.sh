#!/bin/bash
# E4 - Durability
#
# Write 50K keys, kill -9 all nodes, restart, verify all keys recovered.
# Measures recovery time from each server's stdout.
#
# Usage:
#   ./run_e4.sh ROUTER S0_PRI S0_B1 S0_B2 S1_PRI S1_B1 S1_B2 CLIENT
#   (8 Khoury machine hostnames)
#
# Pass criteria:
#   - wrong 0, misrouted 0, disagree 0
#   - Recovery time < 5 seconds per node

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
CONFIG="$DIR/config_e4.txt"
NUM_CLIENTS=5
NUM_OPS=10000  # 5 clients x 10000 = 50K keys

ssh_cmd() { ssh -n -o BatchMode=yes -o StrictHostKeyChecking=no "$@"; }
ssh_bg()  { local h=$1; shift; ssh -n -f -o BatchMode=yes -o StrictHostKeyChecking=no "$h" "nohup $* </dev/null >/dev/null 2>&1 &"; }

get_ip() { ssh_cmd "$1" "hostname -i" | awk '{print $1}'; }

echo "=== E4: Durability ==="
echo

# --- resolve IPs ---
echo "[1] Resolving IPs..."
ROUTER_IP=$(get_ip "$ROUTER_HOST")
S0_PRI_IP=$(get_ip "$S0_PRI"); S0_B1_IP=$(get_ip "$S0_B1"); S0_B2_IP=$(get_ip "$S0_B2")
S1_PRI_IP=$(get_ip "$S1_PRI"); S1_B1_IP=$(get_ip "$S1_B1"); S1_B2_IP=$(get_ip "$S1_B2")

# --- generate config ---
cat > "$CONFIG" <<EOF
0 $S0_PRI_IP $((BASE_PORT))     primary
0 $S0_B1_IP  $((BASE_PORT + 1)) backup1
0 $S0_B2_IP  $((BASE_PORT + 2)) backup2
1 $S1_PRI_IP $((BASE_PORT + 10)) primary
1 $S1_B1_IP  $((BASE_PORT + 11)) backup1
1 $S1_B2_IP  $((BASE_PORT + 12)) backup2
EOF
echo "    Config written to $CONFIG"
cat "$CONFIG"
echo

# --- helper: start all nodes ---
start_all() {
	echo "[*] Starting router on $ROUTER_HOST:$ROUTER_PORT"
	ssh_bg "$ROUTER_HOST" "'$DIR/router' $ROUTER_PORT '$CONFIG'"
	sleep 1

	echo "[*] Starting shard 0 nodes..."
	ssh_bg "$S0_PRI" "'$DIR/server' '$CONFIG' 0 primary  > '$DIR/e4_s0_primary.log' 2>&1"
	ssh_bg "$S0_B1"  "'$DIR/server' '$CONFIG' 0 backup1  > '$DIR/e4_s0_backup1.log' 2>&1"
	ssh_bg "$S0_B2"  "'$DIR/server' '$CONFIG' 0 backup2  > '$DIR/e4_s0_backup2.log' 2>&1"

	echo "[*] Starting shard 1 nodes..."
	ssh_bg "$S1_PRI" "'$DIR/server' '$CONFIG' 1 primary  > '$DIR/e4_s1_primary.log' 2>&1"
	ssh_bg "$S1_B1"  "'$DIR/server' '$CONFIG' 1 backup1  > '$DIR/e4_s1_backup1.log' 2>&1"
	ssh_bg "$S1_B2"  "'$DIR/server' '$CONFIG' 1 backup2  > '$DIR/e4_s1_backup2.log' 2>&1"
	sleep 2
}

# --- helper: kill all nodes ---
kill_all() {
	echo "[*] Killing all nodes with kill -9..."
	for h in "$S0_PRI" "$S0_B1" "$S0_B2" "$S1_PRI" "$S1_B1" "$S1_B2"; do
		ssh_cmd "$h" "pkill -9 -u \$(whoami) -x server" 2>/dev/null || true
	done
	ssh_cmd "$ROUTER_HOST" "pkill -9 -u \$(whoami) -x router" 2>/dev/null || true
	sleep 2
}

# --- clean up on exit ---
cleanup() {
	kill_all 2>/dev/null
	rm -f "$CONFIG"
}
trap cleanup EXIT

# --- step 1: start cluster ---
echo "[2] Starting cluster..."
kill_all 2>/dev/null
start_all

# --- step 2: write 50K keys ---
echo "[3] Writing 50K keys ($NUM_CLIENTS clients x $NUM_OPS ops)..."
WRITE_OUT=$(ssh_cmd "$CLIENT_HOST" "'$DIR/client' $ROUTER_IP $ROUTER_PORT $NUM_CLIENTS $NUM_OPS 1")
echo "    Write stats: $WRITE_OUT"
sleep 2

# --- step 3: kill -9 all nodes ---
echo "[4] Killing all nodes with kill -9..."
for h in "$S0_PRI" "$S0_B1" "$S0_B2" "$S1_PRI" "$S1_B1" "$S1_B2"; do
	ssh_cmd "$h" "pkill -9 -u \$(whoami) -x server" 2>/dev/null || true
done
ssh_cmd "$ROUTER_HOST" "pkill -9 -u \$(whoami) -x router" 2>/dev/null || true
sleep 2

# --- step 4: restart everything ---
echo "[5] Restarting cluster..."
start_all

# --- step 5: collect recovery times ---
echo "[6] Recovery times:"
for host_label in "$S0_PRI:s0_primary" "$S0_B1:s0_backup1" "$S0_B2:s0_backup2" \
                  "$S1_PRI:s1_primary" "$S1_B1:s1_backup1" "$S1_B2:s1_backup2"; do
	host="${host_label%%:*}"
	label="${host_label##*:}"
	recovery=$(ssh_cmd "$host" "cat '$DIR/e4_${label}.log'" 2>/dev/null | grep "Recovery time" | tail -1)
	echo "    $label: $recovery"
done

# --- step 6: verify ---
echo "[7] Verifying all 50K keys..."
VERIFY_OUT=$(ssh_cmd "$CLIENT_HOST" "'$DIR/client' $ROUTER_IP $ROUTER_PORT $NUM_CLIENTS $NUM_OPS 4 '$CONFIG'")
echo "    $VERIFY_OUT"

# --- result ---
echo
echo "=== E4 RESULT ==="
if echo "$VERIFY_OUT" | grep -q "wrong 0" && echo "$VERIFY_OUT" | grep -q "misrouted 0" && echo "$VERIFY_OUT" | grep -q "disagree 0"; then
	echo "PASS: All 50K keys recovered correctly."
else
	echo "FAIL: Data loss detected."
fi
echo
