#include <iostream>
#include <memory>

#include "ServerThread.h"
#include "ServerStub.h"

bool KVStore::Init(std::vector<NodeInfo> shard_nodes, int index,
		std::string wal_file, std::string snapshot_file) {
	chain = shard_nodes;
	my_index = index;
	next_stubs.resize(chain.size() - my_index - 1);
	return persistence.Init(wal_file, snapshot_file);
}

// Recovery: load snapshot -> replay WAL -> catch up from a live peer.
bool KVStore::Recover(ServerSocket &socket, int port) {
	if (!persistence.Recover(kv_map)) {
		return false;
	}
	return CatchUpFromPeer(socket, port);
}

// Catch up from a live peer of this shard. The nearest live predecessor in
// chain order is tried first (it has every write this node should have);
// if no predecessor is alive, the nearest live successor is used.
// The peer sends its whole map (including tombstones) and holds its write
// lock until this node is listening, so no write can slip in between the
// copy and this node rejoining the chain. The copy is saved as a snapshot
// so it is durable without one fsync per entry.
// This node starts listening on the port here, once it is caught up.
bool KVStore::CatchUpFromPeer(ServerSocket &socket, int port) {
	std::vector<int> peer_order;
	for (int i = my_index - 1; i >= 0; i--) {
		peer_order.push_back(i);
	}
	for (int i = my_index + 1; i < (int) chain.size(); i++) {
		peer_order.push_back(i);
	}

	for (int i : peer_order) {
		ClientStub stub;
		if (!stub.Init(chain[i].ip, chain[i].port, SYNC_IDENTITY)) {
			continue;
		}
		int count = stub.ReceiveCount();
		if (count < 0) {
			continue;
		}
		std::map<std::string, KVEntry> peer_map;
		int received = 0;
		for (; received < count; received++) {
			KVRequest entry = stub.ReceiveEntry();
			if (!entry.IsValid()) {
				break;
			}
			Persistence::Apply(entry, peer_map);
		}
		if (received < count) {
			continue;
		}
		rec_lock.lock();
		kv_map = peer_map;
		persistence.Snapshot(kv_map);
		rec_lock.unlock();

		if (!socket.Init(port)) {
			std::cout << "Socket initialization failed" << std::endl;
			return false;
		}
		// the peer releases its write lock once it gets this
		stub.SendReady();
		return true;
	}

	// no live peer: this node's own snapshot + WAL is all there is
	if (!socket.Init(port)) {
		std::cout << "Socket initialization failed" << std::endl;
		return false;
	}
	return true;
}

KVResponse KVStore::Get(std::string key) {
	KVResponse response;
	std::lock_guard<std::mutex> lg(rec_lock);
	auto it = kv_map.find(key);
	if (it == kv_map.end() || it->second.deleted) {
		response.SetResponse(KV_NOT_FOUND, "");
	} else {
		response.SetResponse(KV_OK, it->second.value);
	}
	return response;
}

// Hands a Put/Delete to the AdminThread and waits for it to finish.
KVResponse KVStore::Write(KVRequest request) {
	std::promise<KVResponse> prom;
	std::future<KVResponse> fut = prom.get_future();

	std::unique_ptr<AdminRequest> req = std::unique_ptr<AdminRequest>(new AdminRequest);
	req->request = request;
	req->prom = std::move(prom);

	arq_lock.lock();
	arq.push(std::move(req));
	arq_cv.notify_one();
	arq_lock.unlock();

	return fut.get();
}

void KVStore::EngineerThread(std::unique_ptr<ServerSocket> socket, int id) {
	ServerStub stub;

	stub.Init(std::move(socket));

	int identity = stub.ReceiveIdentity();
	if (identity == SYNC_IDENTITY) {
		SyncRole(stub);
		return;
	}
	if (identity != CLIENT_IDENTITY) {
		return;
	}

	// requests come from the router or from the previous node in the chain
	while (true) {
		KVRequest request = stub.ReceiveRequest();
		if (!request.IsValid()) {
			break;
		}
		KVResponse response;
		switch (request.GetOperation()) {
			case KV_PUT:
			case KV_DELETE:
				response = Write(request);
				break;
			case KV_GET:
				response = Get(request.GetKey());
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

// A restarted peer asks for everything this node has. Writes are blocked
// (write_lock) from the copy until the peer is listening again. Then the
// connections to the next nodes are dropped, so the next write connects
// fresh and reaches the restarted peer if it comes after this node.
void KVStore::SyncRole(ServerStub &stub) {
	std::lock_guard<std::mutex> wl(write_lock);
	rec_lock.lock();
	if (!stub.SendCount(kv_map.size())) {
		rec_lock.unlock();
		return;
	}
	for (auto &it : kv_map) {
		KVRequest entry;
		if (it.second.deleted) {
			entry.SetRequest(KV_DELETE, it.first, "");
		} else {
			entry.SetRequest(KV_PUT, it.first, it.second.value);
		}
		if (!stub.SendEntry(entry)) {
			rec_lock.unlock();
			return;
		}
	}
	rec_lock.unlock();

	if (!stub.ReceiveReady()) {
		return;
	}
	for (auto &next_stub : next_stubs) {
		next_stub.reset();
	}
}

// Forwards a write to the next live node in the chain and waits for its ack
// (which only comes after the rest of the chain has acked). A node that fails
// with a socket error is skipped, so the chain shortens. The original next
// node is tried again on every write, so it rejoins once it is back.
void KVStore::ForwardToChain(KVRequest request) {
	for (int i = 0; i < (int) next_stubs.size(); i++) {
		if (!next_stubs[i]) {
			NodeInfo node = chain[my_index + 1 + i];
			std::unique_ptr<ClientStub> stub(new ClientStub);
			if (!stub->Init(node.ip, node.port)) {
				continue;
			}
			next_stubs[i] = std::move(stub);
		}
		KVResponse ack = next_stubs[i]->Request(request);
		if (ack.IsValid()) {
			return;
		}
		next_stubs[i].reset();
	}
	// no live node after this one: this node is the tail
}

void KVStore::AdminThread(int id) {
	std::unique_lock<std::mutex> ul(arq_lock, std::defer_lock);
	while (true) {
		ul.lock();

		if (arq.empty()) {
			arq_cv.wait(ul, [this]{ return !arq.empty(); });
		}

		auto req = std::move(arq.front());
		arq.pop();

		ul.unlock();

		KVResponse response;
		std::unique_lock<std::mutex> wl(write_lock);

		// 1. append to the WAL and fsync
		if (!persistence.Append(req->request)) {
			wl.unlock();
			response.SetResponse(KV_ERROR, "");
			req->prom.set_value(response);
			continue;
		}

		// 2. update the in-memory map
		rec_lock.lock();
		Persistence::Apply(req->request, kv_map);
		rec_lock.unlock();

		// 3. forward to the next node in the chain and wait for the ack
		ForwardToChain(req->request);

		// periodic snapshot: full map (including tombstones), then truncate the WAL
		if (persistence.NeedsSnapshot()) {
			rec_lock.lock();
			persistence.Snapshot(kv_map);
			rec_lock.unlock();
		}
		wl.unlock();

		response.SetResponse(KV_OK, "");
		req->prom.set_value(response);
	}
}
