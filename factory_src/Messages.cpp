#include <cstring>
#include <iostream>

#include <arpa/inet.h>
#include "Messages.h"

static void PutInt(char *buffer, int value) {
	int net_value = htonl(value);
	memcpy(buffer, &net_value, sizeof(net_value));
}

static int GetInt(char *buffer) {
	int net_value;
	memcpy(&net_value, buffer, sizeof(net_value));
	return ntohl(net_value);
}

KVRequest::KVRequest() {
	operation = -1;
}

void KVRequest::SetRequest(int op, std::string k, std::string v) {
	operation = op;
	key = k;
	value = v;
}

int KVRequest::GetOperation() { return operation; }
std::string KVRequest::GetKey() { return key; }
std::string KVRequest::GetValue() { return value; }

int KVRequest::Size() {
	return KV_REQUEST_HEADER + key.size() + value.size();
}

// header layout: operation, key length, value length
// returns -1 if the lengths are out of bounds
int KVRequest::BodySize(char *header) {
	int key_len = GetInt(header + 4);
	int value_len = GetInt(header + 8);
	if (key_len < 0 || key_len > MAX_KEY_SIZE ||
			value_len < 0 || value_len > MAX_VALUE_SIZE) {
		return -1;
	}
	return key_len + value_len;
}

void KVRequest::Marshal(char *buffer) {
	PutInt(buffer, operation);
	PutInt(buffer + 4, key.size());
	PutInt(buffer + 8, value.size());
	memcpy(buffer + KV_REQUEST_HEADER, key.data(), key.size());
	memcpy(buffer + KV_REQUEST_HEADER + key.size(), value.data(), value.size());
}

void KVRequest::Unmarshal(char *buffer) {
	int key_len = GetInt(buffer + 4);
	int value_len = GetInt(buffer + 8);
	operation = GetInt(buffer);
	key.assign(buffer + KV_REQUEST_HEADER, key_len);
	value.assign(buffer + KV_REQUEST_HEADER + key_len, value_len);
}

bool KVRequest::IsValid() {
	return (operation != -1);
}

void KVRequest::Print() {
	std::cout << "op " << operation << " ";
	std::cout << "key " << key << " ";
	std::cout << "value " << value << std::endl;
}

KVResponse::KVResponse() {
	status = -1;
}

void KVResponse::SetResponse(int s, std::string v) {
	status = s;
	value = v;
}

int KVResponse::GetStatus() { return status; }
std::string KVResponse::GetValue() { return value; }

int KVResponse::Size() {
	return KV_RESPONSE_HEADER + value.size();
}

// header layout: status, value length
// returns -1 if the length is out of bounds
int KVResponse::BodySize(char *header) {
	int value_len = GetInt(header + 4);
	if (value_len < 0 || value_len > MAX_VALUE_SIZE) {
		return -1;
	}
	return value_len;
}

void KVResponse::Marshal(char *buffer) {
	PutInt(buffer, status);
	PutInt(buffer + 4, value.size());
	memcpy(buffer + KV_RESPONSE_HEADER, value.data(), value.size());
}

void KVResponse::Unmarshal(char *buffer) {
	int value_len = GetInt(buffer + 4);
	status = GetInt(buffer);
	value.assign(buffer + KV_RESPONSE_HEADER, value_len);
}

bool KVResponse::IsValid() {
	return (status != -1);
}

void KVResponse::Print() {
	std::cout << "status " << status << " ";
	std::cout << "value " << value << std::endl;
}
