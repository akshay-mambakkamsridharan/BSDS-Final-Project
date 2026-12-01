#include <fstream>
#include <iostream>
#include <iterator>
#include <vector>

#include <fcntl.h>
#include <stdio.h>
#include <unistd.h>

#include "ServerPersistence.h"

static bool WriteAll(int fd, char *buffer, int size) {
	int offset = 0;
	while (size > 0) {
		int written = write(fd, buffer + offset, size);
		if (written < 0) {
			return false;
		}
		size -= written;
		offset += written;
	}
	return true;
}

void Persistence::Apply(KVRequest op, std::map<std::string, KVEntry> &kv_map) {
	KVEntry entry;
	if (op.GetOperation() == KV_PUT) {
		entry.value = op.GetValue();
		entry.deleted = false;
	} else {
		entry.deleted = true;
	}
	kv_map[op.GetKey()] = entry;
}

bool Persistence::Init(std::string wal_file, std::string snapshot_file) {
	wal_path = wal_file;
	snapshot_path = snapshot_file;
	return true;
}

// Applies every complete record in the file to the map.
// Returns the byte length of the complete records (a crash can leave a
// partial record at the end of the WAL).
long Persistence::LoadFile(std::string path, std::map<std::string, KVEntry> &kv_map) {
	std::ifstream file(path, std::ios::binary);
	if (!file.is_open()) {
		return 0;
	}
	std::vector<char> data((std::istreambuf_iterator<char>(file)),
			std::istreambuf_iterator<char>());

	long offset = 0;
	long size = data.size();
	while (size - offset >= KV_REQUEST_HEADER) {
		int body_size = KVRequest::BodySize(&data[offset]);
		if (body_size < 0 || size - offset < KV_REQUEST_HEADER + body_size) {
			break;
		}
		KVRequest op;
		op.Unmarshal(&data[offset]);
		Apply(op, kv_map);
		offset += KV_REQUEST_HEADER + body_size;
	}
	return offset;
}

// Load the latest snapshot, then replay the WAL on top of it.
bool Persistence::Recover(std::map<std::string, KVEntry> &kv_map) {
	LoadFile(snapshot_path, kv_map);
	long valid_length = LoadFile(wal_path, kv_map);

	wal_fd = open(wal_path.c_str(), O_WRONLY | O_CREAT | O_APPEND, 0644);
	if (wal_fd < 0) {
		perror("ERROR: failed to open WAL");
		return false;
	}
	// drop a partial record left by a crash so new appends start clean
	if (ftruncate(wal_fd, valid_length) < 0) {
		perror("ERROR: failed to truncate WAL");
		return false;
	}
	return true;
}

// Append one write to the WAL and flush it to disk.
bool Persistence::Append(KVRequest op) {
	char buffer[KV_MAX_MESSAGE];
	op.Marshal(buffer);
	if (!WriteAll(wal_fd, buffer, op.Size())) {
		perror("ERROR: failed to write WAL");
		return false;
	}
	if (fsync(wal_fd) < 0) {
		perror("ERROR: failed to fsync WAL");
		return false;
	}
	appends_since_snapshot++;
	return true;
}

bool Persistence::NeedsSnapshot() {
	return appends_since_snapshot >= SNAPSHOT_INTERVAL;
}

// Write the full map (including tombstones) to a new snapshot file,
// then truncate the WAL.
bool Persistence::Snapshot(std::map<std::string, KVEntry> &kv_map) {
	std::string tmp_path = snapshot_path + ".tmp";
	int fd = open(tmp_path.c_str(), O_WRONLY | O_CREAT | O_TRUNC, 0644);
	if (fd < 0) {
		perror("ERROR: failed to open snapshot");
		return false;
	}

	char buffer[KV_MAX_MESSAGE];
	for (auto &it : kv_map) {
		KVRequest op;
		if (it.second.deleted) {
			op.SetRequest(KV_DELETE, it.first, "");
		} else {
			op.SetRequest(KV_PUT, it.first, it.second.value);
		}
		op.Marshal(buffer);
		if (!WriteAll(fd, buffer, op.Size())) {
			perror("ERROR: failed to write snapshot");
			close(fd);
			return false;
		}
	}
	if (fsync(fd) < 0) {
		perror("ERROR: failed to fsync snapshot");
		close(fd);
		return false;
	}
	close(fd);

	if (rename(tmp_path.c_str(), snapshot_path.c_str()) < 0) {
		perror("ERROR: failed to rename snapshot");
		return false;
	}

	if (ftruncate(wal_fd, 0) < 0 || fsync(wal_fd) < 0) {
		perror("ERROR: failed to truncate WAL");
		return false;
	}
	appends_since_snapshot = 0;
	return true;
}
