#include <iostream>

#include "RouterThread.h"
#include "ServerStub.h"

RouterThread::RouterThread(ShardConfig cfg) {
	config = cfg;
	node_stubs.resize(config.NumShards());
	read_next.resize(config.NumShards(), 0);
	for (int s = 0; s < config.NumShards(); s++) {
		node_stubs[s].resize(config.GetShard(s).size());
	}
}

// Sends the request to one node. Returns an invalid response if the node
// cannot be reached or the socket fails.
KVResponse RouterThread::SendToNode(int shard, int i, KVRequest request) {
	KVResponse response;
	std::unique_ptr<ClientStub> &stub = node_stubs[shard][i];
	if (!stub) {
		NodeInfo node = config.GetShard(shard)[i];
		std::unique_ptr<ClientStub> new_stub(new ClientStub);
		if (!new_stub->Init(node.ip, node.port)) {
			return response;
		}
		stub = std::move(new_stub);
	}
	response = stub->Request(request);
	if (!response.IsValid()) {
		stub.reset();
	}
	return response;
}

// Writes go to the shard primary: the first live node in chain order.
KVResponse RouterThread::Write(int shard, KVRequest request) {
	KVResponse response;
	int num_nodes = node_stubs[shard].size();
	for (int i = 0; i < num_nodes; i++) {
		response = SendToNode(shard, i, request);
		if (response.IsValid()) {
			return response;
		}
	}
	response.SetResponse(KV_ERROR, "");
	return response;
}

// Reads are spread across all replicas of the shard (round robin).
// If a replica fails with a socket error, skip it and retry on the next one.
KVResponse RouterThread::Read(int shard, KVRequest request) {
	KVResponse response;
	int num_nodes = node_stubs[shard].size();
	int start = read_next[shard];
	read_next[shard] = (start + 1) % num_nodes;
	for (int k = 0; k < num_nodes; k++) {
		int i = (start + k) % num_nodes;
		response = SendToNode(shard, i, request);
		if (response.IsValid()) {
			return response;
		}
	}
	response.SetResponse(KV_ERROR, "");
	return response;
}

void RouterThread::ThreadBody(std::unique_ptr<ServerSocket> socket) {
	ServerStub stub;
	stub.Init(std::move(socket));

	if (stub.ReceiveIdentity() != CLIENT_IDENTITY) {
		return;
	}

	while (true) {
		KVRequest request = stub.ReceiveRequest();
		if (!request.IsValid()) {
			break;
		}
		KVResponse response;
		int shard = config.ShardForKey(request.GetKey());
		switch (request.GetOperation()) {
			case KV_PUT:
			case KV_DELETE:
				response = Write(shard, request);
				break;
			case KV_GET:
				response = Read(shard, request);
				break;
			default:
				std::cout << "Undefined operation: "
					<< request.GetOperation() << std::endl;
				return;
		}
		if (!stub.SendResponse(response)) {
			break;
		}
	}
}
