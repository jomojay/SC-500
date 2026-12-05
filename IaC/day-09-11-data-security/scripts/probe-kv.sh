#!/usr/bin/env bash
# Run INSIDE the probe VM via Run Command:
#   az vm run-command invoke -g <rg> -n <vm> --command-id RunShellScript --scripts @probe-kv.sh \
#     --parameters <vault-name> [<allowed-secret>] [<decoy-secret>]
# Proves: private DNS answer, managed-identity token, ONE secret readable, other secret + list denied.
# Prints only the value LENGTH, never the value.
KV="$1"; ALLOWED="${2:-pathfinder-day10-synthetic}"; DECOY="${3:-pathfinder-other-secret}"
[ -z "$KV" ] && { echo "usage: probe-kv.sh <vault-name> [allowed-secret] [decoy-secret]"; exit 1; }
HOST="$KV.vault.azure.net"
echo "== 1. DNS from inside the VNet (expect privatelink CNAME + 10.x address)"
getent hosts "$HOST" || echo "DNS lookup failed"
nslookup "$HOST" 2>/dev/null | sed -n '/Name:/,$p'

echo "== 2. Managed identity token from IMDS (no secret stored on the VM)"
TOKEN=$(curl -s -H Metadata:true \
  "http://169.254.169.254/metadata/identity/oauth2/token?api-version=2018-02-01&resource=https%3A%2F%2Fvault.azure.net" \
  | python3 -c 'import sys,json;print(json.load(sys.stdin).get("access_token",""))')
[ -z "$TOKEN" ] && { echo "No token: is the system-assigned identity On?"; exit 1; }
echo "token acquired (length ${#TOKEN})"

call() { # $1 = label, $2 = path
  RESP=$(curl -s -w '\n%{http_code}' -H "Authorization: Bearer $TOKEN" "https://$HOST$2?api-version=7.5")
  CODE=$(echo "$RESP" | tail -1); BODY=$(echo "$RESP" | sed '$d')
  echo "-- $1 -> HTTP $CODE"
  echo "$BODY" | python3 -c '
import sys,json
try: d=json.load(sys.stdin)
except Exception: print("   (no JSON body)"); sys.exit()
if "value" in d and isinstance(d["value"],str): print("   secret value length:",len(d["value"]),"(value not printed)")
elif "error" in d: print("   error:",d["error"].get("code"),"-",d["error"].get("message","")[:160])
else: print("   ",str(d)[:160])'
}
echo "== 3. Data-plane calls with the identity"
call "GET authorized secret $ALLOWED (expect 200)" "/secrets/$ALLOWED"
call "GET other secret $DECOY (expect 403)" "/secrets/$DECOY"
call "LIST secrets (expect 403: role is scoped to one secret)" "/secrets"
