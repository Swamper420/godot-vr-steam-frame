#!/usr/bin/env bash
# Simulated OpenXR headset + controllers with a null compositor. start|stop
M=/tmp/claude-1000/-home-terry/8c37b5d4-d47d-44b3-b2d1-af593cd79bfb/scratchpad/monado; P=/tmp/claude-1000/-home-terry/8c37b5d4-d47d-44b3-b2d1-af593cd79bfb/scratchpad/monado.pid
case "$1" in
 start) export XRT_COMPOSITOR_NULL=1 P_OVERRIDE_ACTIVE_CONFIG= SIMULATED_ENABLE=1 SIMULATED_LEFT=${LEFT:-wmr} SIMULATED_RIGHT=${RIGHT:-wmr}
   [ -p $M/stdin ] || mkfifo $M/stdin
   setsid nohup $M/b/src/xrt/targets/service/monado-service <> $M/stdin > $M/service.log 2>&1 & echo $! > $P; sleep 2; tail -3 $M/service.log;;
 stop) kill "$(cat $P)";;
esac
