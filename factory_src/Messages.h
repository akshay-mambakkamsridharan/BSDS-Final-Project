#ifndef __MESSAGES_H__
#define __MESSAGES_H__

#include <string>

#define CLIENT_IDENTITY		1
#define SYNC_IDENTITY		2

#define KV_PUT			1
#define KV_GET			2
#define KV_DELETE		3

#define KV_OK			0
#define KV_NOT_FOUND		1
#define KV_ERROR		2

#define MAX_KEY_SIZE		256
#define MAX_VALUE_SIZE		4096
#define KV_REQUEST_HEADER	12
#define KV_RESPONSE_HEADER	8
#define KV_MAX_MESSAGE		(KV_REQUEST_HEADER + MAX_KEY_SIZE + MAX_VALUE_SIZE)

class KVRequest {
private:
	int operation;
	std::string key;
	std::string value;

public:
	KVRequest();
	void SetRequest(int op, std::string k, std::string v);
	int GetOperation();
	std::string GetKey();
	std::string GetValue();

	int Size();
	static int BodySize(char *header);

	void Marshal(char *buffer);
	void Unmarshal(char *buffer);

	bool IsValid();

	void Print();
};

class KVResponse {
private:
	int status;
	std::string value;

public:
	KVResponse();
	void SetResponse(int s, std::string v);
	int GetStatus();
	std::string GetValue();

	int Size();
	static int BodySize(char *header);

	void Marshal(char *buffer);
	void Unmarshal(char *buffer);

	bool IsValid();

	void Print();
};

#endif
