#ifndef __CLIENT_THREAD_H__
#define __CLIENT_THREAD_H__

#include <chrono>
#include <ctime>
#include <memory>
#include <string>
#include <vector>

#include "ClientStub.h"
#include "ClientTimer.h"
#include "ShardConfig.h"

#define KV_VERIFY	4

class ClientThreadClass {
	int customer_id;
	int num_orders;
	int request_type;
	ClientStub stub;

	ClientTimer timer;

	// verify mode: direct connections to every node, node_stubs[shard][i]
	ShardConfig config;
	std::vector<std::vector<std::unique_ptr<ClientStub>>> node_stubs;
	int wrong = 0;
	int misrouted = 0;
	int disagree = 0;
	int unreachable = 0;

	void ConnectAllNodes();
	void VerifyKey(std::string key, std::string value, KVResponse response);
public:
	ClientThreadClass();
	void ThreadBody(std::string ip, int port, int id, int orders, int type,
			ShardConfig cfg);

	ClientTimer GetTimer();
	int GetWrong();
	int GetMisrouted();
	int GetDisagree();
	int GetUnreachable();
};


#endif
