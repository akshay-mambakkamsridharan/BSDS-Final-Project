#ifndef __CLIENT_STUB_H__
#define __CLIENT_STUB_H__

#include <string>

#include "ClientSocket.h"
#include "Messages.h"

class ClientStub {


private:
	ClientSocket socket;


public:
	ClientStub();
	int Init(std::string ip, int port, int identity = CLIENT_IDENTITY);
	KVResponse Request(KVRequest request);
	int ReceiveCount();
	KVRequest ReceiveEntry();
	int SendReady();
	bool IsConnected();
};


#endif
