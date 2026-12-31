#!/usr/bin/env bash
set -euo pipefail
tmp=$(mktemp -d)
pid=""
cleanup(){
 if test -n "$pid";then kill "$pid" 2>/dev/null || true;fi
 rm -rf "$tmp" .hlinenka-private
}
trap cleanup EXIT
mkdir -p "$tmp/sessions" .hlinenka-private
sid=testcislovanizaloh2026
printf 'admin|b:1;' > "$tmp/sessions/sess_$sid"
api='http://127.0.0.1:8793/api/rezervace.php'
php -d "session.save_path=$tmp/sessions" -S 127.0.0.1:8793 -t dist >"$tmp/server.log" 2>&1 &
pid=$!
for i in {1..30}; do if curl -fsS "$api?action=health" >/dev/null 2>&1;then break;fi;sleep 1;done
python3 - <<'PY'
import json
d={
 'records':[{
  'id':'ruckova','name':'Pavlína Ručková','start':'2027-07-07','end':'2027-07-10',
  'email':'test@example.com','status':'awaiting_deposit','price':20000,'source':'Test'
 }],
 'invoices':[
  {'id':'first','reservationId':'filip','type':'deposit','number':'2026001','status':'paid','amount':20000},
  {'id':'ruckova-doc','reservationId':'ruckova','type':'deposit','number':'Z2026-0001','status':'issued','amount':10000,
   'customerName':'Pavlína Ručková','customerEmail':'test@example.com'}
 ],
 'invoiceSequences':{'2026-deposit':1}
}
with open('.hlinenka-private/reservations.json','w',encoding='utf-8') as f:json.dump(d,f,ensure_ascii=False)
PY
code=$(curl -sS -o "$tmp/unauth" -w '%{http_code}' -H 'Content-Type: application/json' \
 --data '{"id":"ruckova-doc"}' "$api?action=correct-ruckova-deposit-number")
test "$code" = 401
curl -fsS -H "Cookie: HLINENKA_ADMIN=$sid" -H 'Content-Type: application/json' \
 --data '{"id":"ruckova-doc"}' "$api?action=correct-ruckova-deposit-number" |
 jq -e '.ok==true and .number=="20260002"'
curl -fsS -H "Cookie: HLINENKA_ADMIN=$sid" "$api?action=admin" |
 jq -e '.invoices[0].number=="2026001" and .invoices[1].number=="20260002" and .invoices[1].numberCorrection.previous=="Z2026-0001" and .invoiceSequences==null'
code=$(curl -sS -o "$tmp/retry" -w '%{http_code}' -H "Cookie: HLINENKA_ADMIN=$sid" -H 'Content-Type: application/json' \
 --data '{"id":"ruckova-doc"}' "$api?action=correct-ruckova-deposit-number")
test "$code" = 409
echo 'PASS: oprava dokladu Pavliny na 20260002, zachovani Filipova cisla a auditni historie.'
