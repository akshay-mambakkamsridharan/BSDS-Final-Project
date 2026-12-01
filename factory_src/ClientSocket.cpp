#include <string.h>
#include <errno.h>
#include <fcntl.h>
#include <arpa/inet.h>
#include <net/if.h>
#include <netdb.h>
#include <netinet/tcp.h>
#include <sys/types.h>
#include <unistd.h>

#include "ClientSocket.h"

#define CONNECT_TIMEOUT_MS	2000

int ClientSocket::Init(std::string ip, int port) {
	if (is_initialized_) {
		return 0;
	}
	struct sockaddr_in addr;
	fd_ = socket(AF_INET, SOCK_STREAM, 0);
	if (fd_ < 0) {
		perror("ERROR: failed to create a socket");
		return 0;
	}

	memset(&addr, '\0', sizeof(addr));
	addr.sin_family = AF_INET;
	addr.sin_addr.s_addr = inet_addr(ip.c_str());
	addr.sin_port = htons(port);

	int flags = fcntl(fd_, F_GETFL, 0);
	fcntl(fd_, F_SETFL, flags | O_NONBLOCK);

	int ret = connect(fd_, (struct sockaddr *) &addr, sizeof(addr));
	if (ret < 0 && errno != EINPROGRESS) {
		close(fd_);
		return 0;
	}
	if (ret < 0) {
		struct pollfd pfd;
		pfd.fd = fd_;
		pfd.events = POLLOUT;
		if (poll(&pfd, 1, CONNECT_TIMEOUT_MS) <= 0) {
			close(fd_);
			return 0;
		}
		int err = 0;
		socklen_t len = sizeof(err);
		getsockopt(fd_, SOL_SOCKET, SO_ERROR, &err, &len);
		if (err != 0) {
			close(fd_);
			return 0;
		}
	}

	fcntl(fd_, F_SETFL, flags);
	is_initialized_ = true;
	return 1;
}

