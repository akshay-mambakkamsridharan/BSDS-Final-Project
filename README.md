PA3 extension · review notes

# Sharded KV Store Review

What has been built on top of the PA3 codebase: a sharded key-value store with 3-node replication chains and a write-ahead log. This covers what each module does, what was added beyond the plan, what is not built, known weaknesses, and what was tested.

**Built**All 7 modules from the plan, plus tooling for E1, E4 and E5

**Tested**Localhost only: 2 shards × 3 nodes, router and clients

**Not yet done**Runs of E1–E5 on the Khoury cluster

## System in one paragraph

Clients connect to a router over TCP. The router computes `hash(key) % N` to pick the shard. Writes (Put, Delete) go to the shard's primary, which appends to its WAL with fsync, updates its in-memory map and forwards to backup 1. Backup 1 does the same and forwards to backup 2, and the ack travels back up the chain to the client. Reads (Get) go to any live replica of the shard, round-robin. A restarted node loads its snapshot, replays its WAL, then catches up from a live peer.

## Modules

All code is in `factory_src/`. Each module is listed with its files and what it does.

### 1. Messages (modified)

`Messages.h`, `Messages.cpp`

- `KVRequest` (operation, key, value) and `KVResponse` (status, value) replace `CustomerRequest`, `RobotInfo`, `CustomerRecord` and `ReplicationRequest`.
- Same Marshal/Unmarshal pattern as PA3, with integers in network byte order.
- Request header is 12 bytes (operation, key length, value length), followed by the key and value bytes. Response header is 8 bytes (status, value length), followed by the value.
- Operations: Put = 1, Get = 2, Delete = 3. Status: OK = 0, NOT_FOUND = 1, ERROR = 2.
- Keys are limited to 256 bytes and values to 4 KB. Lengths outside these limits are rejected on receive.
- Connection identities: `CLIENT_IDENTITY` = 1 (normal requests), `SYNC_IDENTITY` = 2 (recovery copy).

### 2. Shard Config + Key Hashing (new)

`ShardConfig.h`, `ShardConfig.cpp`

- Reads a config file with one node per line: `shard_id node_ip port role`, where role is `primary`, `backup1` or `backup2`.
- Sorts each shard's nodes into chain order: primary → backup1 → backup2.
- The number of shards is the number of shard ids in the file, fixed at startup.
- Fewer than 3 nodes per shard is allowed, which is how E3 varies replicas from 1 to 3.
- `ShardForKey(key)` = `std::hash<std::string>()(key) % N`. Only the router uses it for routing; verify mode uses it to check routing.

### 3. Router + Shard Map (new)

`RouterMain.cpp`, `RouterThread.h`, `RouterThread.cpp`

- Accepts client connections and starts one thread per client, like PA3's EngineerThread.
- Each router thread keeps its own connections to every node.
- **Writes:** sent to the first live node in chain order, which acts as the current primary. If the primary is dead, backup 1 takes writes.
- **Reads:** round-robin across all replicas of the shard. On a socket error the router skips that node and retries on the next one.
- **Dead nodes:** detected through socket errors. There is no permanent dead list; the next request that needs the node tries to connect again, so restarted nodes are picked up automatically.
- If no node in a shard can be reached, the client gets status ERROR.

### 4. Client (modified)

`ClientMain.cpp`, `ClientThread.h`, `ClientThread.cpp`, `ClientStub.*`

- Connects to the router instead of a server.
- Operation 1 = Put, 2 = Get, 3 = Delete. Each client thread uses keys `key_<client>_<i>` and values `value_<client>_<i>`.
- Prints the same stats line as PA3: average latency, min, max (µs), throughput (ops/s).
- **Operation 4 = Verify** (added for the evaluation; see below).

### 5. WAL + Snapshot (new)

`ServerPersistence.h`, `ServerPersistence.cpp`

- Every Put and Delete is appended to the WAL and flushed with `fsync` before the in-memory map is updated.
- Deletes are written as tombstones, and the map keeps them, so replay does not bring deleted keys back.
- Every 10,000 WAL appends, a snapshot of the full map, tombstones included, is written to a temp file, fsynced and renamed into place. Then the WAL is truncated.
- WAL and snapshot records use the same marshalled `KVRequest` format.
- On replay, a partial record left at the end of the WAL by a crash is cut off.
- Files are named per node, `wal_<shard>_<role>.log` and `snapshot_<shard>_<role>.dat`, because Khoury home directories are shared across machines.

### 6. PA3 Chain Replication (modified)

`ServerThread.h`, `ServerThread.cpp`, `ServerMain.cpp`, `ServerStub.*`

- The PA3 threading model is reused: one EngineerThread per connection plus the producer-consumer queue feeding the `AdminThread`.
- Gets are answered directly from the map by the EngineerThread.
- Puts and Deletes are queued to the single `AdminThread`, which runs: WAL append + fsync → map update → forward to the next node with a `ClientStub` and wait for its ack → maybe snapshot → reply.
- Writes from the router and writes from the previous node are handled the same way, so any node can act as head.
- If the next node fails with a socket error, it is skipped and the one after is tried, so the chain shortens. The tail acks itself.
- The class `RobotFactory` was renamed `KVStore`. `ServerPfaStub` was removed; it is replaced by chain forwarding through `ClientStub`.
- Server command line: `server [config file] [shard id] [role]`. The node's port comes from the config.

### 7. Recovery (modified)

`ServerThread.cpp` (`Recover`, `CatchUpFromPeer`, `SyncRole`)

1. Load the latest snapshot.
2. Replay the WAL on top of it.
3. Catch up from a live peer:
   - The nearest live predecessor in chain order is tried first; if none is alive, the nearest live successor is used.
   - The peer takes its write lock and sends its whole map, tombstones included.
   - The restarted node replaces its map with the copy and saves it as a snapshot.
   - Only then does it start listening, and it tells the peer it is ready.
   - The peer drops its connections to the next nodes and releases its write lock. Its next write connects fresh and reaches the restarted node.

Holding the lock until the node is listening means no write can arrive between the copy and the node rejoining the chain. Listening only after the copy avoids a deadlock: otherwise the peer could connect to the restarted node and wait for a reply, while the restarted node waits for the peer's lock.

## Added beyond the plan

None of these contradict the plan. Each one fills a gap the plan leaves open or provides tooling the evaluation needs.

| Addition | Why |
| --- | --- |
| verify Client operation 4: `client ... 4 config.txt` | E1, E4 and E5 need to read every key from every replica. For each key it reads through the router and directly from every node. It prints `wrong` (router value ≠ written value), `misrouted` (key found on another shard), `disagree` (a replica of the right shard lacks the value) and `unreachable` (nodes skipped). |
| timing Each server prints `Recovery time (ms)` | For E4. Measured from process start to ready to serve reads, after snapshot, WAL replay and peer catch-up. |
| rejoin Write lock + "ready" handshake during recovery | The plan does not say how a restarted node starts getting new writes again. This closes the gap without missed writes. |
| snapshot The recovery copy is saved as one snapshot | Avoids one fsync per entry during recovery. The fsync-before-forward rule covers chain writes, and these are not chain writes. |
| failover Writes go to backup 1 if the primary is dead | Consistent with "the router keeps track of who the current primary is". The router treats the first live node as primary. |

## Differences from the plan's wording

- **Thread name:** the plan says "ExpertThread". The PA3 code has no such thread; `AdminThread` plays that role and keeps its name.
- **Who writes the WAL:** Figure 2 says the EngineerThread calls the Persistence module. In the code, the EngineerThread puts the write on the producer-consumer queue and the AdminThread does the WAL append. The Modules section says to reuse that queue, and a single writer thread keeps writes in order down the chain.
- **"Operations it missed":** recovery copies the peer's whole map, a superset of the missed operations. A peer's WAL may already have been truncated by a snapshot, so the full map is the simplest reliable source.
- **Recovery time:** measured on the server up to ready-to-serve, not from the client's first successful read. This avoids comparing clocks on two machines.

## Not built

- **Strong reads from the tail.** The plan mentions that a client can read from backup 2 for strong consistency. It was left out on purpose because no experiment (E1–E5) needs it. All reads are round-robin and eventually consistent.

## Known weaknesses

Fixing either of these would need a version or sequence number on every write. That would add a field to `KVRequest`, which the plan defines as (operation, key, value), and change the WAL format and chain write path. So they are documented, not fixed.

**1. A whole shard down, restarted in the wrong order.** If a node with older data starts first, the others can copy its old values. Procedure: start first the node that died last. In E5 that is the primary, so config order works. In E4 all nodes die at the same moment, so any order works.

**2. Primary restarted while its backups are still taking writes.** A write that reaches a backup just before the restarted primary starts listening can be missed on the primary. This comes from reasoning about the code; the local test did not hit it. No experiment does this, because E5 kills the primary last.

Other limits from the plan's assumptions: the router is a single point of failure, and the number of shards is fixed at startup.

## Local test results

Localhost, 2 shards × 3 nodes, 1 router. Throughput numbers come from one machine with a local SSD and will differ on Khoury, where home directories are network-mounted and every write is fsynced at 3 nodes.

| Test | Result |  |
| --- | --- | --- |
| Put then verify, 60,000 keys, through the router and every replica | wrong 0 · misrouted 0 · disagree 0 | pass |
| 4 backups killed and restarted while 60,000 writes were running, then verify | wrong 0 · misrouted 0 · disagree 0 | pass |
| E4 style: `kill -9` on all 6 nodes, restart, verify | all keys correct · recovery 79–226 ms per node | pass |
| E5 sequence on shard 0 (kill tail, write, kill backup 1, write, kill primary) | shard 1 fully served while shard 0 was down | pass |
| Shard 0 restarted in config order, then verify | wrong 0 · misrouted 0 · disagree 0 | pass |
| Primary restarted while its backups kept serving writes | wrong 0 · misrouted 0 · disagree 0 | pass |
| Deletes, then `kill -9` all and restart | deleted keys stayed deleted | pass |
| Verify mode catches errors (10,000 keys deleted on purpose) | wrong 10,000 · disagree 30,000 | as expected |
| 8 clients × 10,000 writes / reads | \~13.6K writes/s · \~88K reads/s | local only |

## Build and run

```
cd factory_src
make            # builds server, router, client

# config.txt, one line per node:  shard_id node_ip port role
0 <ip> 20000 primary
0 <ip> 20001 backup1
0 <ip> 20002 backup2
1 <ip> 20010 primary
...

./router [port] config.txt                                   # start first
./server config.txt [shard id] [primary|backup1|backup2]     # then each node
./client [router ip] [router port] [# clients] [# ops] [1|2|3]
./client [router ip] [router port] [# clients] [# ops] 4 config.txt   # verify
```

- Get each machine's IP with `hostname -i`. Ports in 10000–65535.
- The router and every node use the same config file. The parser does not accept comment lines.
- Run verify with the same client count and op count used for the Put run, so it checks the same keys.
- Pass condition for E1, E4 and E5: `wrong 0 misrouted 0 disagree 0`.
- When restarting a whole shard, start first the node that died last.

## Experiment readiness

| Experiment | How to run it |
| --- | --- |
| E1 Correctness | Put with op 1, wait for writes to finish, then verify with op 4. |
| E2 Write scalability | `client ... 8 10000 1` with configs for 1, 2 and 3 shards. |
| E3 Read scalability | Put the dataset with op 1, then read with op 2, using configs with 1, 2 and 3 replicas per shard. |
| E4 Durability | Put 50K keys, `kill -9` all nodes, restart, read each server's recovery-time line, verify with op 4. |
| E5 Fault tolerance | Kill nodes in the plan's order and check with op 4 at each stage. Restart the shard primary first. |
