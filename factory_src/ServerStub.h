#ifndef __SERVER_STUB_H__
#define __SERVER_STUB_H__

#include <memory>

#include "ServerSocket.h"
#include "Messages.h"

class ServerStub {
private:
	std::unique_ptr<ServerSocket> socket;
public:
	ServerStub();
	void Init(std::unique_ptr<ServerSocket> socket);
	int ReceiveIdentity();
	KVRequest ReceiveRequest();
	int SendResponse(KVResponse response);
	int SendCount(int count);
	int SendEntry(KVRequest entry);
	int ReceiveReady();
};

#endif
