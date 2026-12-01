#include <chrono>
#include <iostream>
#include <mutex>
#include <thread>
#include <vector>

#include <signal.h>

#include "ServerSocket.h"
#include "ServerThread.h"
#include "ShardConfig.h"

int main(int argc, char *argv[]) {
	auto start_time = std::chrono::steady_clock::now();
	int port;
	int engineer_cnt = 0;
	int shard_id;
	int role;
	int my_index = -1;
	ServerSocket socket;
	ShardConfig config;
	KVStore store;
	std::unique_ptr<ServerSocket> new_socket;
	std::vector<std::thread> thread_vector;
	std::vector<NodeInfo> shard_nodes;

	if (argc < 4) {
		std::cout << "not enough arguments" << std::endl;
		std::cout << argv[0] << " [config file] [shard id] "
			<< "[role primary, backup1, or backup2]" << std::endl;
		return 0;
	}

	if (!config.Load(argv[1])) {
		return 0;
	}
	shard_id = atoi(argv[2]);
	role = ShardConfig::RoleFromString(argv[3]);
	if (shard_id < 0 || shard_id >= config.NumShards()) {
		std::cout << "shard id not in config" << std::endl;
		return 0;
	}
	shard_nodes = config.GetShard(shard_id);
	for (int i = 0; i < (int) shard_nodes.size(); i++) {
		if (shard_nodes[i].role == role) {
			my_index = i;
		}
	}
	if (my_index < 0) {
		std::cout << "role not in config for this shard" << std::endl;
		return 0;
	}
	port = shard_nodes[my_index].port;

	// a dead peer or client must not kill the server with SIGPIPE
	signal(SIGPIPE, SIG_IGN);

	std::string name = std::to_string(shard_id) + "_" + ShardConfig::RoleToString(role);
	if (!store.Init(shard_nodes, my_index, "wal_" + name + ".log",
			"snapshot_" + name + ".dat")) {
		return 0;
	}
	std::thread admin_thread(&KVStore::AdminThread, &store, engineer_cnt++);
	thread_vector.push_back(std::move(admin_thread));

	// recovery starts listening on the port once this node is caught up
	if (!store.Recover(socket, port)) {
		std::cout << "Recovery failed" << std::endl;
		return 0;
	}

	// recovery time: process start -> ready to serve reads
	std::chrono::duration<double, std::milli> recovery_time =
		std::chrono::steady_clock::now() - start_time;
	std::cout << "Recovery time (ms): " << recovery_time.count() << std::endl;

	while ((new_socket = socket.Accept())) {
		std::thread engineer_thread(&KVStore::EngineerThread, &store,
				std::move(new_socket), engineer_cnt++);
		thread_vector.push_back(std::move(engineer_thread));
	}
	return 0;
}
