#!/usr/bin/env bash
# Test: schvalene cislo faktury 2026001 pro konkretni rezervaci, bez odeslani.
set -euo pipefail
tmp=$(mktemp -d)
pid=""
cleanup(){
 if test -n "$pid";then kill "$pid" 2>/dev/null||true;fi
 rm -rf "$tmp" .hlinenka-private
}
trap cleanup EXIT
mkdir -p "$tmp/sessions" .hlinenka-private
sid="penickatest2026001"
printf 'admin|b:1;' > "$tmp/sessions/sess_$sid"
python3 - <<'PY'
import json
d={
 "records":[
  {"id":"p1","start":"2026-12-30","end":"2027-01-02","name":"Filip Pěnička",
   "billingName":"Filip Pěnička","billingAddress":"Testovací adresa 123, 12345 Testov",
   "email":"test@example.com","phone":"+420123456789",
   "people":6,"adults":4,"children":2,"price":40000,
   "status":"pending","source":"MegaUbytko","externalCalendar":"megaubytko"},
 ],
 "megaubytkoOccupied":[{"start":"2026-12-30","end":"2027-01-02"}],
 "invoices":[],"pricing":{}
}
with open(".hlinenka-private/reservations.json","w",encoding="utf-8") as f:json.dump(d,f,ensure_ascii=False)
PY
php -d "session.save_path=$tmp/sessions" -S 127.0.0.1:8791 -t dist > "$tmp/server.log" 2>&1 &
pid=$!
api='http://127.0.0.1:8791/api/rezervace.php'
for i in {1..30}; do if curl -fsS "$api?action=health" >/dev/null 2>&1;then break;fi;sleep 1;done
res=$(curl -fsS "$api?action=decision" -H "Cookie: HLINENKA_ADMIN=$sid" -H "Content-Type: application/json" -d '{"id":"p1","status":"awaiting_deposit"}')
printf '%s' "$res" | jq -e '.ok==true and .invoice=="2026001" and .notified==null'
data=$(curl -fsS "$api?action=admin" -H "Cookie: HLINENKA_ADMIN=$sid")
printf '%s' "$data" | jq -e '.invoices|length==1'
printf '%s' "$data" | jq -e '.invoices[0].number=="2026001" and .invoices[0].amount==20000 and .invoices[0].type=="deposit"'
status=$(curl -sS -o "$tmp/retry.json" -w '%{http_code}' "$api?action=decision" -H "Cookie: HLINENKA_ADMIN=$sid" -H "Content-Type: application/json" -d '{"id":"p1","status":"awaiting_deposit"}')
test "$status" = "409"
echo "PASS: Pěnička 2026001, 20000 Kč, 1 faktura, bez odeslání a bez duplicity"
