#include <algorithm>
#include <fstream>
#include <functional>
#include <iostream>

#include "ShardConfig.h"

bool ShardConfig::Load(std::string file_name) {
	std::ifstream file(file_name);
	if (!file.is_open()) {
		std::cout << "Cannot open config file " << file_name << std::endl;
		return false;
	}

	NodeInfo node;
	std::string role;
	while (file >> node.shard_id >> node.ip >> node.port >> role) {
		node.role = RoleFromString(role);
		if (node.shard_id < 0 || node.role < 0) {
			std::cout << "Bad config line for shard " << node.shard_id
				<< " role " << role << std::endl;
			return false;
		}
		if (node.shard_id >= (int) shards.size()) {
			shards.resize(node.shard_id + 1);
		}
		shards[node.shard_id].push_back(node);
	}

	for (auto &shard : shards) {
		if (shard.empty()) {
			std::cout << "Config has a shard with no nodes" << std::endl;
			return false;
		}
		std::sort(shard.begin(), shard.end(),
			[](const NodeInfo &a, const NodeInfo &b) { return a.role < b.role; });
	}
	return !shards.empty();
}

int ShardConfig::NumShards() {
	return shards.size();
}

std::vector<NodeInfo> ShardConfig::GetShard(int shard_id) {
	return shards[shard_id];
}

// hash(key) % N
int ShardConfig::ShardForKey(std::string key) {
	return std::hash<std::string>()(key) % shards.size();
}

int ShardConfig::RoleFromString(std::string role) {
	if (role == "primary") return ROLE_PRIMARY;
	if (role == "backup1") return ROLE_BACKUP1;
	if (role == "backup2") return ROLE_BACKUP2;
	return -1;
}

std::string ShardConfig::RoleToString(int role) {
	if (role == ROLE_PRIMARY) return "primary";
	if (role == ROLE_BACKUP1) return "backup1";
	if (role == ROLE_BACKUP2) return "backup2";
	return "unknown";
}
