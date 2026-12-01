#ifndef __SERVERTHREAD_H__
#define __SERVERTHREAD_H__

#include <condition_variable>
#include <future>
#include <map>
#include <memory>
#include <mutex>
#include <queue>
#include <string>
#include <thread>
#include <vector>

#include "ClientStub.h"
#include "Messages.h"
#include "ServerPersistence.h"
#include "ServerSocket.h"
#include "ServerStub.h"
#include "ShardConfig.h"

struct AdminRequest {
	KVRequest request;
	std::promise<KVResponse> prom;
};

class KVStore {
private:
	std::queue<std::unique_ptr<AdminRequest>> arq;
	std::mutex arq_lock;
	std::condition_variable arq_cv;

	// held by the AdminThread for each write, and by SyncRole while a
	// restarted node copies this node's map and rejoins the chain
	std::mutex write_lock;

	std::mutex rec_lock;
	std::map<std::string, KVEntry> kv_map;

	Persistence persistence;

	// all nodes of this shard in chain order, and this node's position
	std::vector<NodeInfo> chain;
	int my_index = -1;
	// next_stubs[i] is the connection to chain[my_index + 1 + i]
	std::vector<std::unique_ptr<ClientStub>> next_stubs;

	KVResponse Get(std::string key);
	KVResponse Write(KVRequest request);
	void ForwardToChain(KVRequest request);
	void SyncRole(ServerStub &stub);
	bool CatchUpFromPeer(ServerSocket &socket, int port);

public:
	bool Init(std::vector<NodeInfo> shard_nodes, int index,
			std::string wal_file, std::string snapshot_file);
	bool Recover(ServerSocket &socket, int port);
	void EngineerThread(std::unique_ptr<ServerSocket> socket, int id);
	void AdminThread(int id);
};

#endif
