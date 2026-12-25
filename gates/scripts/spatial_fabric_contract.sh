#!/usr/bin/env bash
# spatial_fabric_contract.sh [asyncapi.yaml] -- the events the AsyncAPI document names are the actions the code
# serves, and the other way round. A request the code serves and the document leaves out fails, and so does one
# the document names and the code does not serve. The HTTP routes are held the same way: the addresses the document
# gives under /api/v1 and at /device, and the table ACCOUNT_ROUTES.
set -euo pipefail
export LC_ALL=C
document=${1:-fdbserver/spatial_fabric/design/asyncapi.yaml}
guest=fdbserver/spatial_fabric/guest/map_guest.c
dispatch=fdbserver/spatial_fabric/map_dispatch.h
router=fdbserver/spatial_fabric/account_routes.h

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

# A parameter with a fixed list of values stands for one address each; any other is a segment, written `:`. The
# address with {rest} is the document's word for every path no route has.
addresses=$(awk '
	/^    address: / { address = $2; gsub(/\047/, "", address); if (address ~ /\{/) { waiting = 1 } else { print address; waiting = 0 } }
	waiting && /^        enum: \[/ {
		list = $0; sub(/^[^\[]*\[/, "", list); sub(/\].*/, "", list); gsub(/[\047 ]/, "", list)
		count = split(list, values, ",")
		for (place = 1; place <= count; place++) { one = address; sub(/\{[a-z_]*\}/, values[place], one); print one }
		waiting = 0
	}
	waiting && /^    messages:/ { print address; waiting = 0 }
' "$document" | grep -E '^(/api/v1/|/device$)' | grep -vF '{rest}' | sed -E 's/\{[a-z_]*\}/:/g' | sort -u)
routes=$(sed -n '/ACCOUNT_ROUTES\[\]/,/^};/p' "$router" | grep -oE '"/[^"]*"' | tr -d '"' | sed -E 's/:[a-z_]+/:/g' | sort -u)
if [ -z "$addresses" ] || [ -z "$routes" ]; then
	echo "FAIL: found no HTTP address in the document, or no route in the code"
	exit 1
fi
if [ "$addresses" != "$routes" ]; then
	echo "FAIL: the document and the router differ (< only in the document, > only in the code):"
	diff <(echo "$addresses") <(echo "$routes") || true
	exit 1
fi
echo "spatial_fabric_contract: $(echo "$routes" | wc -l) HTTP routes, the same in the document and the code"
