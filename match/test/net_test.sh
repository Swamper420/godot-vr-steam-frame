#!/usr/bin/env bash
# Host + client in two processes. PORT may be set to avoid clashes.
cd "$(dirname "$0")/../.."; P=${PORT:-24911}; D=$(mktemp -d)
T=90 tools/run.sh --headless --scene res://match/test/net_test.tscn -- --host "--set=net/port:$P" "$@" > $D/host.log 2>&1 & h=$!
sleep 2.5
T=90 tools/run.sh --headless --scene res://match/test/net_test.tscn -- --join=127.0.0.1 --join-port=$P "$@" > $D/client.log 2>&1; c=$?
wait $h; h=$?
grep -hE "^(host|client|HOST|CLIENT|NET)|ERROR|   at: " $D/host.log $D/client.log | grep -v get_setting
echo "exit host=$h client=$c"; exit $((h + c))
