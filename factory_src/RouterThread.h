#ifndef __ROUTER_THREAD_H__
#define __ROUTER_THREAD_H__

#include <memory>
#include <vector>

#include "ClientStub.h"
#include "Messages.h"
#include "ServerSocket.h"
#include "ShardConfig.h"

// One RouterThread serves one client connection. It keeps its own
// connections to the shard nodes. A connection that fails with a socket
// error is dropped and the node is skipped; the next request that needs
// that node tries to connect to it again.
class RouterThread {
private:
	ShardConfig config;
	// node_stubs[shard][i] is the connection to the i-th node in chain order
	std::vector<std::vector<std::unique_ptr<ClientStub>>> node_stubs;
	// next replica to read from, per shard
	std::vector<int> read_next;

	KVResponse SendToNode(int shard, int i, KVRequest request);
	KVResponse Write(int shard, KVRequest request);
	KVResponse Read(int shard, KVRequest request);

public:
	RouterThread(ShardConfig cfg);
	void ThreadBody(std::unique_ptr<ServerSocket> socket);
};

#endif
