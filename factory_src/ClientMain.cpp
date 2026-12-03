#include <array>
#include <fstream>
#include <iostream> 
#include <iomanip> 
#include <memory> 
#include <thread> 
#include <vector> 
#include <signal.h>

#include "ClientSocket.h"
#include "ClientThread.h"
#include "ClientTimer.h"
#include "ShardConfig.h"

// Loads the mock dataset: one "key<TAB>value" record per line.
static bool LoadDataset(std::string file_name, Dataset &data) {
	std::ifstream file(file_name);
	if (!file.is_open()) {
		std::cout << "Cannot open dataset file " << file_name << std::endl;
		return false;
	}
	std::string line;
	int line_number = 0;
	while (std::getline(file, line)) {
		line_number++;
		size_t tab = line.find('\t');
		if (tab == std::string::npos) {
			std::cout << "Dataset line " << line_number << " has no tab" << std::endl;
			return false;
		}
		std::string key = line.substr(0, tab);
		std::string value = line.substr(tab + 1);
		if (key.empty() || key.size() > MAX_KEY_SIZE || value.size() > MAX_VALUE_SIZE) {
			std::cout << "Dataset line " << line_number
				<< " has a key or value outside the size limits" << std::endl;
			return false;
		}
		data.push_back(std::make_pair(key, value));
	}
	return true;
}

int main(int argc, char *argv[]) {
	std::string ip;
	int port;
	int num_customers;
	int num_orders;
	int request_type;
	ClientTimer timer;
	ShardConfig config;
	std::shared_ptr<Dataset> dataset(new Dataset);

	std::vector<std::shared_ptr<ClientThreadClass>> client_vector;
	std::vector<std::thread> thread_vector;
	
	if (argc < 7) {
		std::cout << "not enough arguments" << std::endl;
		std::cout << argv[0] << "[router ip] [router port #] [# clients] ";
		std::cout << "[# operations] [operation 1 (Put), 2 (Get), 3 (Delete), "
			<< "or 4 (Verify)] [dataset file] [config file, only for 4]" << std::endl;
		return 0;
	}

	ip = argv[1];
	port = atoi(argv[2]);
	num_customers = atoi(argv[3]);
	num_orders = atoi(argv[4]);

	request_type = atoi(argv[5]);
	if (request_type < 1 || request_type > 4) {
		std::cout << "operation must be 1 (Put), 2 (Get), 3 (Delete), or 4 (Verify)" << std::endl;
		return 0;
	}
	if (!LoadDataset(argv[6], *dataset)) {
		return 0;
	}
	if ((long) dataset->size() < (long) num_customers * num_orders) {
		std::cout << "dataset has " << dataset->size() << " records, need "
			<< (long) num_customers * num_orders << std::endl;
		return 0;
	}
	if (request_type == KV_VERIFY) {
		if (argc < 8) {
			std::cout << "operation 4 (Verify) needs the config file" << std::endl;
			return 0;
		}
		if (!config.Load(argv[7])) {
			return 0;
		}
	}

	signal(SIGPIPE, SIG_IGN);


	timer.Start();
	for (int i = 0; i < num_customers; i++) {
		auto client_cls = std::shared_ptr<ClientThreadClass>(new ClientThreadClass());
		std::thread client_thread(&ClientThreadClass::ThreadBody, client_cls,
				ip, port, i, num_orders, request_type, config, dataset);

		client_vector.push_back(std::move(client_cls));
		thread_vector.push_back(std::move(client_thread));
	}


	for (auto& th : thread_vector) {
		th.join();
	}

	timer.End();

	for (auto& cls : client_vector) {
		timer.Merge(cls->GetTimer());	
	}

	timer.PrintStats();
	// completed operations: the count the throughput above is computed from
	std::cout << "ops " << timer.op_count << std::endl;

	if (request_type == KV_VERIFY) {
		int wrong = 0, misrouted = 0, disagree = 0, unreachable = 0;
		for (auto& cls : client_vector) {
			wrong += cls->GetWrong();
			misrouted += cls->GetMisrouted();
			disagree += cls->GetDisagree();
			unreachable += cls->GetUnreachable();
		}
		std::cout << "keys " << num_customers * num_orders
			<< "\twrong " << wrong
			<< "\tmisrouted " << misrouted
			<< "\tdisagree " << disagree
			<< "\tunreachable " << unreachable << std::endl;
	}



	
	return 0;
}
