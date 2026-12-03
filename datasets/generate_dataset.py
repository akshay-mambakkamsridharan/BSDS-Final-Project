#!/usr/bin/env python3
"""Generate a mock dataset for the sharded KV store experiments.

Output format: one record per line, "key<TAB>value\n".
Every key is unique. Keys are 1-256 bytes and values 0-4096 bytes
(the limits in the instruction set). Keys and values never contain a tab,
newline or carriage return.

The same --profile, --records and --seed always produce the same file.

Profiles:
  correctness  (E1) varied key and value sizes plus edge cases at the limits
  throughput   (E2, E3) fixed 16-byte keys and 128-byte values, so every run
               does the same amount of work per operation

The client splits the file by thread: thread c uses records
c * ops ... (c + 1) * ops - 1, so --records must be at least clients * ops.

Usage:
  python3 generate_dataset.py --profile correctness --records 80000 --seed 1 --out e1_correctness.tsv
  python3 generate_dataset.py --profile throughput  --records 80000 --seed 2 --out e2_e3_throughput.tsv
"""

import argparse
import hashlib
import random
import string

MAX_KEY = 256
MAX_VALUE = 4096

KEY_CHARS = string.ascii_letters + string.digits + "-_.:/@#$%^&*()+=[]{};,<>?!~|"
VALUE_CHARS = KEY_CHARS + " "

# correctness profile: how many edge-case records of each kind
SINGLE_CHAR_KEYS = string.ascii_letters + string.digits   # 62 one-byte keys
NUM_MAX_KEYS = 500        # keys exactly 256 bytes
NUM_EMPTY_VALUES = 200    # values of 0 bytes
NUM_MAX_VALUES = 500      # values exactly 4096 bytes


def random_text(rng, chars, length):
    return "".join(rng.choice(chars) for _ in range(length))


def unique_key(rng, index, length):
    # the index makes the key unique; random characters pad it to the length
    base = "k%07d_" % index
    assert length >= len(base)
    return base + random_text(rng, KEY_CHARS, length - len(base))


def correctness_value_length(rng):
    # mostly small values, a tail of large ones
    r = rng.random()
    if r < 0.70:
        return rng.randint(16, 256)
    if r < 0.95:
        return rng.randint(257, 1024)
    return rng.randint(1025, MAX_VALUE)


def correctness_key_length(rng):
    r = rng.random()
    if r < 0.90:
        return rng.randint(9, 64)
    return rng.randint(65, MAX_KEY)


def make_correctness(rng, records):
    data = []
    used = set()

    def add(key, value):
        assert key not in used and 1 <= len(key) <= MAX_KEY and len(value) <= MAX_VALUE
        used.add(key)
        data.append((key, value))

    # edge cases
    for ch in SINGLE_CHAR_KEYS:
        add(ch, random_text(rng, VALUE_CHARS, correctness_value_length(rng)))
    for i in range(NUM_MAX_KEYS):
        add(unique_key(rng, len(data), MAX_KEY),
            random_text(rng, VALUE_CHARS, correctness_value_length(rng)))
    for i in range(NUM_EMPTY_VALUES):
        add(unique_key(rng, len(data), correctness_key_length(rng)), "")
    for i in range(NUM_MAX_VALUES):
        add(unique_key(rng, len(data), correctness_key_length(rng)),
            random_text(rng, VALUE_CHARS, MAX_VALUE))

    # the rest: random sizes
    while len(data) < records:
        add(unique_key(rng, len(data), correctness_key_length(rng)),
            random_text(rng, VALUE_CHARS, correctness_value_length(rng)))

    # spread the edge cases across all client threads
    rng.shuffle(data)
    return data[:records]


def make_throughput(rng, records):
    data = []
    for i in range(records):
        data.append((unique_key(rng, i, 16), random_text(rng, VALUE_CHARS, 128)))
    rng.shuffle(data)
    return data


def main():
    parser = argparse.ArgumentParser(description="Generate a KV store mock dataset")
    parser.add_argument("--profile", choices=["correctness", "throughput"], required=True)
    parser.add_argument("--records", type=int, required=True)
    parser.add_argument("--seed", type=int, required=True)
    parser.add_argument("--out", required=True)
    args = parser.parse_args()

    rng = random.Random(args.seed)
    if args.profile == "correctness":
        data = make_correctness(rng, args.records)
    else:
        data = make_throughput(rng, args.records)

    with open(args.out, "w", newline="\n") as f:
        for key, value in data:
            f.write(key + "\t" + value + "\n")

    key_sizes = [len(k) for k, _ in data]
    value_sizes = [len(v) for _, v in data]
    with open(args.out, "rb") as f:
        digest = hashlib.sha256(f.read()).hexdigest()

    print("file            %s" % args.out)
    print("profile         %s" % args.profile)
    print("seed            %d" % args.seed)
    print("records         %d" % len(data))
    print("unique keys     %d" % len(set(k for k, _ in data)))
    print("key bytes       min %d  max %d  avg %.1f" %
          (min(key_sizes), max(key_sizes), sum(key_sizes) / len(key_sizes)))
    print("value bytes     min %d  max %d  avg %.1f" %
          (min(value_sizes), max(value_sizes), sum(value_sizes) / len(value_sizes)))
    print("1-byte keys     %d" % sum(1 for s in key_sizes if s == 1))
    print("256-byte keys   %d" % sum(1 for s in key_sizes if s == MAX_KEY))
    print("empty values    %d" % sum(1 for s in value_sizes if s == 0))
    print("4096-byte values %d" % sum(1 for s in value_sizes if s == MAX_VALUE))
    print("sha256          %s" % digest)


if __name__ == "__main__":
    main()
