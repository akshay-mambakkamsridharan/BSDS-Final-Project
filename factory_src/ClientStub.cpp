#include <arpa/inet.h>

#include "ClientStub.h"

ClientStub::ClientStub() {}

int ClientStub::Init(std::string ip, int port, int identity) {
	if (!socket.Init(ip, port)) {
		return 0;
	}


	int net_identity = htonl(identity);
	return socket.Send((char *) &net_identity, sizeof(net_identity), 0);
}

KVResponse ClientStub::Request(KVRequest request) {
	KVResponse response;
	char buffer[KV_MAX_MESSAGE];
	int body_size;
	request.Marshal(buffer);


	if (socket.Send(buffer, request.Size(), 0)) {
		if (socket.Recv(buffer, KV_RESPONSE_HEADER, 0)) {
			body_size = KVResponse::BodySize(buffer);
			if (body_size < 0) {
				socket.Close();
				return response;
			}
			if (socket.Recv(buffer + KV_RESPONSE_HEADER, body_size, 0)) {
				response.Unmarshal(buffer);
			}
		}
	}
	return response;
}

// used during recovery: number of entries a live peer is about to send
int ClientStub::ReceiveCount() {
	int net_count;
	if (!socket.Recv((char *) &net_count, sizeof(net_count), 0)) {
		return -1;
	}
	return ntohl(net_count);
}

// used during recovery: one map entry (Put or Delete tombstone) from a live peer
KVRequest ClientStub::ReceiveEntry() {
	KVRequest entry;
	char buffer[KV_MAX_MESSAGE];
	int body_size;
	if (socket.Recv(buffer, KV_REQUEST_HEADER, 0)) {
		body_size = KVRequest::BodySize(buffer);
		if (body_size < 0) {
			socket.Close();
			return entry;
		}
		if (socket.Recv(buffer + KV_REQUEST_HEADER, body_size, 0)) {
			entry.Unmarshal(buffer);
		}
	}
	return entry;
}

// used during recovery: tells the live peer this node is listening again
int ClientStub::SendReady() {
	int net_ready = htonl(1);
	return socket.Send((char *) &net_ready, sizeof(net_ready), 0);
}

bool ClientStub::IsConnected() {

	return socket.IsConnected();
}
