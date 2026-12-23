#!/usr/bin/env bash
# spatial_fabric_contract.sh [asyncapi.yaml] -- the events the AsyncAPI document names are the actions the code
# serves, and the other way round. A request the code serves and the document leaves out fails, and so does one
# the document names and the code does not serve.
set -euo pipefail
export LC_ALL=C
document=${1:-fdbserver/spatial_fabric/design/asyncapi.yaml}
guest=fdbserver/spatial_fabric/guest/map_guest.c
dispatch=fdbserver/spatial_fabric/map_dispatch.h

# What a client may send: every event the document names but the two the host sends.
named=$(grep -E '^ +event: ' "$document" | sed -E 's/^ +event: //' | grep -vE '^(refresh|recover)$' | sort -u)
# What the code serves: the guest's actions, but the host's own (msf:), and the four the hub answers itself.
served=$({
	grep -oE 'same_text\(request_action, request_action_length, "[^"]+"\)' "$guest" | sed -E 's/.*"([^"]+)"\)/\1/' | grep -v '^msf:'
	grep -oE 'action\.action == "[^"]+"' "$dispatch" | sed -E 's/.*"([^"]+)"/\1/'
} | sort -u)
if [ -z "$named" ] || [ -z "$served" ]; then
	echo "FAIL: found no events in the document, or no actions in the code"
	exit 1
fi
if [ "$named" != "$served" ]; then
	echo "FAIL: the document and the code differ (< only in the document, > only in the code):"
	diff <(echo "$named") <(echo "$served") || true
	exit 1
fi
echo "spatial_fabric_contract: $(echo "$named" | wc -l) client events, the same in the document and the code"
