#include "ClientThread.h"
#include "Messages.h"

#include <iostream>

ClientThreadClass::ClientThreadClass() {}

void ClientThreadClass::ThreadBody(std::string ip, int port, int id, int orders, int type,
		ShardConfig cfg, std::shared_ptr<const Dataset> data) {
	customer_id = id;
	num_orders = orders;
	request_type = type;
	config = cfg;
	dataset = data;
	if (!stub.Init(ip, port)) {
		std::cout << "Thread " << customer_id << " failed to connect" << std::endl;
		return;
	}
	if (request_type == KV_VERIFY) {
		ConnectAllNodes();
	}


	for (int i = 0; i < num_orders; i++) {
		KVRequest request;
		// thread c uses records c * ops ... (c + 1) * ops - 1 of the dataset
		const std::pair<std::string, std::string> &record =
			(*dataset)[customer_id * num_orders + i];
		std::string key = record.first;
		std::string value = record.second;

		if (request_type == KV_PUT) {
			request.SetRequest(KV_PUT, key, value);
		} else if (request_type == KV_DELETE) {
			request.SetRequest(KV_DELETE, key, "");
		} else {
			request.SetRequest(KV_GET, key, "");
		}

		timer.Start();
		KVResponse response = stub.Request(request);
		timer.EndAndMerge();
		if (!response.IsValid()) {
			break;
		}
		if (request_type == KV_VERIFY) {
			VerifyKey(key, value, response);
		}
	}
}

// verify mode: connect directly to every node of every shard (bypassing the router)
void ClientThreadClass::ConnectAllNodes() {
	node_stubs.resize(config.NumShards());
	for (int s = 0; s < config.NumShards(); s++) {
		for (NodeInfo node : config.GetShard(s)) {
			std::unique_ptr<ClientStub> node_stub(new ClientStub);
			if (!node_stub->Init(node.ip, node.port)) {
				node_stub.reset();
				unreachable++;
			}
			node_stubs[s].push_back(std::move(node_stub));
		}
	}
}

// verify mode:
//   wrong     - the router did not return the value that was written
//   misrouted - the key exists on a shard other than hash(key) % N
//   disagree  - a replica of the key's shard does not hold the written value
// nodes that cannot be reached are skipped
void ClientThreadClass::VerifyKey(std::string key, std::string value, KVResponse response) {
	if (response.GetStatus() != KV_OK || response.GetValue() != value) {
		wrong++;
	}

	KVRequest request;
	request.SetRequest(KV_GET, key, "");
	int key_shard = config.ShardForKey(key);
	for (int s = 0; s < (int) node_stubs.size(); s++) {
		for (auto &node_stub : node_stubs[s]) {
			if (!node_stub) {
				continue;
			}
			KVResponse replica = node_stub->Request(request);
			if (!replica.IsValid()) {
				node_stub.reset();
				unreachable++;
				continue;
			}
			bool has_value = (replica.GetStatus() == KV_OK);
			if (s != key_shard && has_value) {
				misrouted++;
			}
			if (s == key_shard && (!has_value || replica.GetValue() != value)) {
				disagree++;
			}
		}
	}
}

ClientTimer ClientThreadClass::GetTimer() {
	return timer;
}

int ClientThreadClass::GetWrong() { return wrong; }
int ClientThreadClass::GetMisrouted() { return misrouted; }
int ClientThreadClass::GetDisagree() { return disagree; }
int ClientThreadClass::GetUnreachable() { return unreachable; }
