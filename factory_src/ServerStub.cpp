#include <arpa/inet.h>

#include "ServerStub.h"

ServerStub::ServerStub() {}

void ServerStub::Init(std::unique_ptr<ServerSocket> socket) {
	this->socket = std::move(socket);
}

int ServerStub::ReceiveIdentity() {
	int net_identity;
	if (!socket->Recv((char *) &net_identity, sizeof(net_identity), 0)) {
		return -1;
	}
	return ntohl(net_identity);
}

KVRequest ServerStub::ReceiveRequest() {
	char buffer[KV_MAX_MESSAGE];
	KVRequest request;
	int body_size;
	if (socket->Recv(buffer, KV_REQUEST_HEADER, 0)) {
		body_size = KVRequest::BodySize(buffer);
		if (body_size < 0) {
			return request;
		}
		if (socket->Recv(buffer + KV_REQUEST_HEADER, body_size, 0)) {
			request.Unmarshal(buffer);
		}
	}
	return request;
}

int ServerStub::SendResponse(KVResponse response) {
	char buffer[KV_MAX_MESSAGE];
	response.Marshal(buffer);
	return socket->Send(buffer, response.Size(), 0);
}

int ServerStub::SendCount(int count) {
	int net_count = htonl(count);
	return socket->Send((char *) &net_count, sizeof(net_count), 0);
}

int ServerStub::SendEntry(KVRequest entry) {
	char buffer[KV_MAX_MESSAGE];
	entry.Marshal(buffer);
	return socket->Send(buffer, entry.Size(), 0);
}

int ServerStub::ReceiveReady() {
	int net_ready;
	return socket->Recv((char *) &net_ready, sizeof(net_ready), 0);
}
