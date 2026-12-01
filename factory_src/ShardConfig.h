#ifndef __SHARD_CONFIG_H__
#define __SHARD_CONFIG_H__

#include <string>
#include <vector>

#define ROLE_PRIMARY	0
#define ROLE_BACKUP1	1
#define ROLE_BACKUP2	2

struct NodeInfo {
	int shard_id;
	std::string ip;
	int port;
	int role;
};

// Config file format, one node per line:
//   shard_id node_ip port role
// role is primary, backup1, or backup2
class ShardConfig {
private:
	// shards[i] holds the nodes of shard i in chain order
	// (primary -> backup1 -> backup2)
	std::vector<std::vector<NodeInfo>> shards;

public:
	bool Load(std::string file_name);
	int NumShards();
	std::vector<NodeInfo> GetShard(int shard_id);
	int ShardForKey(std::string key);

	static int RoleFromString(std::string role);
	static std::string RoleToString(int role);
};

#endif
