#!/bin/sh
mode="$1"
if [ "$2" != wifi-add ]; then
    flows="$(uci -q get 'network.@globals[0].steering_flows')"
    set -- "$mode"
    [ "${flows:-0}" -gt 0 ] && set -- -l "$flows" "$mode"
    /usr/libexec/network/packet-steering.uc "$@" || exit $?
fi
[ "$mode" = 1 ] || exit 0
[ "$(cat /tmp/sysinfo/board_name)" = xiaomi,redmi-router-ax6000 ] || exit 0
[ "$(cat /sys/devices/system/cpu/online)" = 0-3 ] || exit 0
rps=/sys/class/net/wlan1/queues/rx-0/rps_cpus
if [ -w "$rps" ] && [ "$(cat "$rps")" != 2 ]; then
    echo 2 > "$rps"
fi
for tid in $(pidof 'mt76-tx phy0'); do
    [ "$(cat /proc/"$tid"/comm 2>/dev/null)" = 'mt76-tx phy0' ] || continue
    grep -q '^PPid:[[:space:]]*2$' "/proc/$tid/status" || continue
    taskset -p 2 "$tid" >/dev/null
done
exit 0
