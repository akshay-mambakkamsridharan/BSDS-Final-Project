#include <iostream>
#include <memory>
#include <thread>
#include <vector>

#include <signal.h>

#include "RouterThread.h"
#include "ServerSocket.h"
#include "ShardConfig.h"

int main(int argc, char *argv[]) {
	int port;
	ShardConfig config;
	ServerSocket socket;
	std::unique_ptr<ServerSocket> new_socket;
	std::vector<std::thread> thread_vector;

	if (argc < 3) {
		std::cout << "not enough arguments" << std::endl;
		std::cout << argv[0] << " [port #] [config file]" << std::endl;
		return 0;
	}

	port = atoi(argv[1]);
	if (!config.Load(argv[2])) {
		return 0;
	}

	// a dead node or client must not kill the router with SIGPIPE
	signal(SIGPIPE, SIG_IGN);

	if (!socket.Init(port)) {
		std::cout << "Socket initialization failed" << std::endl;
		return 0;
	}

	while ((new_socket = socket.Accept())) {
		std::shared_ptr<RouterThread> router(new RouterThread(config));
		std::thread router_thread(&RouterThread::ThreadBody, router,
				std::move(new_socket));
		thread_vector.push_back(std::move(router_thread));
	}
	return 0;
}
