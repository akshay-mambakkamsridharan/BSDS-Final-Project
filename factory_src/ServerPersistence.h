#ifndef __SERVER_PERSISTENCE_H__
#define __SERVER_PERSISTENCE_H__

#include <map>
#include <string>

#include "Messages.h"

#define SNAPSHOT_INTERVAL	10000

// One value in the KV map. Deleted keys are kept as tombstones.
struct KVEntry {
	std::string value;
	bool deleted;
};

// Write-ahead log + snapshot.
// Both files hold a sequence of marshalled KVRequests (Put or Delete).
// A Delete record is a tombstone.
class Persistence {
private:
	std::string wal_path;
	std::string snapshot_path;
	int wal_fd = -1;
	int appends_since_snapshot = 0;

	long LoadFile(std::string path, std::map<std::string, KVEntry> &kv_map);

public:
	static void Apply(KVRequest op, std::map<std::string, KVEntry> &kv_map);

	bool Init(std::string wal_file, std::string snapshot_file);
	bool Recover(std::map<std::string, KVEntry> &kv_map);
	bool Append(KVRequest op);
	bool NeedsSnapshot();
	bool Snapshot(std::map<std::string, KVEntry> &kv_map);
};

#endif
