#!/usr/bin/env bash
# Runs INSIDE a RedZone box: one PASS/FAIL line per hardening rule (spec section 7).
# The checks are single-quoted on purpose: eval runs them inside check().
# shellcheck disable=SC2016
fail=0
check() {
    if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fail=1; fi
}

check "not root"              '[[ "$(id -u)" != 0 ]]'
check "no new privileges"     'grep -q "^NoNewPrivs:[[:space:]]*1$" /proc/self/status'
check "only NET_RAW ($(grep ^CapEff /proc/self/status | tr -s "\t " " "))" 'grep -q "^CapEff:[[:space:]]*0000000000002000$" /proc/self/status'
check "root fs read-only"     '! touch /etc/rz-probe 2>/dev/null'
check "toolkit read-only"     '! touch /opt/toolkit/rz-probe 2>/dev/null'
check "data writable"         'touch /data/rz-probe && rm -f /data/rz-probe'
check "home is tmp"           '[[ "${HOME}" == /tmp ]] && touch /tmp/rz-probe'
check "host homes hidden"     '[[ "$(ls -A /home)" == redzone ]]'
check "UTF-8 width"           's="─"; [[ ${#s} -eq 1 ]]'
exit "${fail}"
