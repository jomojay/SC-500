#!/usr/bin/env bash
# Run INSIDE the probe VM via Run Command:
#   az vm run-command invoke -g <rg> -n <vm> --command-id RunShellScript --scripts @probe-sql.sh \
#     --parameters <server-name> <database-name> [<sql-login-to-test>]
# Proves: private DNS, MI login to the DB with least privilege, a denied SELECT, and SQL-auth refusal.
SERVER="$1"; DB="$2"; SQLLOGIN="${3:-sqladminuser}"
[ -z "$DB" ] && { echo "usage: probe-sql.sh <server> <db> [sql-login]"; exit 1; }
FQDN="$SERVER.database.windows.net"
VER=v1.10.0
if [ ! -x /opt/sqlcmd/sqlcmd ]; then
  echo "== installing go-sqlcmd $VER (lab only: needs outbound internet)"
  mkdir -p /opt/sqlcmd && curl -sSL -o /tmp/sqlcmd.tar.bz2 \
    "https://github.com/microsoft/go-sqlcmd/releases/download/$VER/sqlcmd-linux-amd64.tar.bz2" \
    && tar -xjf /tmp/sqlcmd.tar.bz2 -C /opt/sqlcmd || { echo "download failed: check outbound access on the subnet"; exit 1; }
fi
S=/opt/sqlcmd/sqlcmd

echo "== 1. DNS from inside the VNet (expect privatelink CNAME + 10.x address)"
nslookup "$FQDN" 2>/dev/null | sed -n '/Non-authoritative/,$p'

echo "== 2. Managed identity login + allowed query (expect your VM name, 10 rows, a 10.x client address)"
$S -S "$FQDN" -d "$DB" --authentication-method ActiveDirectoryManagedIdentity  -h -1 -W -Q "
SET NOCOUNT ON;
SELECT 'whoami=' + USER_NAME() + '  rows=' + CAST(COUNT(*) AS varchar(10)) FROM dbo.CaseRecords;
SELECT 'client_ip=' + CAST(CONNECTIONPROPERTY('client_net_address') AS varchar(48)) + '  transport=' + CAST(CONNECTIONPROPERTY('net_transport') AS varchar(20));"

echo "== 3. Least privilege: SELECT on a table the identity was NOT granted (expect error 229)"
$S -S "$FQDN" -d "$DB" --authentication-method ActiveDirectoryManagedIdentity -h -1 -W -Q "SELECT TOP 1 * FROM dbo.CaseNotesInternal;"

echo "== 4. SQL authentication is refused (expect 18456 ... only Microsoft Entra authentication is allowed)"
$S -S "$FQDN" -d "$DB" -U "$SQLLOGIN" -P 'Not-The-Password-1!' -h -1 -Q "SELECT 1;" 2>&1 | head -3

echo "== 5. Always Encrypted column seen by a client WITHOUT the column master key (expect ciphertext/varbinary)"
$S -S "$FQDN" -d "$DB" --authentication-method ActiveDirectoryManagedIdentity -h -1 -W -Q "SET NOCOUNT ON; SELECT TOP 2 CaseId, ClientRef FROM dbo.CaseRecords;" 2>&1 | head -5
