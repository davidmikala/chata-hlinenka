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
sid=testmazanidokladu2026
printf 'admin|b:1;' > "$tmp/sessions/sess_$sid"
api='http://127.0.0.1:8792/api/rezervace.php'
php -d "session.save_path=$tmp/sessions" -S 127.0.0.1:8792 -t dist >"$tmp/server.log" 2>&1 &
pid=$!
for i in {1..30}; do if curl -fsS "$api?action=health" >/dev/null 2>&1;then break;fi;sleep 1;done
python3 - <<'PY'
import json
d={
 'records':[{
  'id':'ruckova','name':'Pavlína Ručková','start':'2027-07-17','end':'2027-07-23',
  'email':'test@example.com','status':'awaiting_deposit','price':33000,'source':'Web',
  'billingName':'Pavlína Ručková','billingAddress':'Testovací 123, Třebíč',
  'invoiceDepositId':'ruckova-doc','paymentVs':'2026000002'
 }],
 'invoices':[
  {'id':'first','reservationId':'filip','type':'deposit','number':'2026001','status':'paid','amount':20000},
  {'id':'ruckova-doc','reservationId':'ruckova','type':'deposit','number':'Z2026-0001','status':'issued','amount':16500,
   'customerName':'Pavlína Ručková','customerEmail':'test@example.com'}
 ],
 'invoiceSequences':{'2026-deposit':1}
}
with open('.hlinenka-private/reservations.json','w',encoding='utf-8') as f:json.dump(d,f,ensure_ascii=False)
PY
code=$(curl -sS -o "$tmp/unauth" -w '%{http_code}' -H 'Content-Type: application/json' \
 --data '{"id":"ruckova-doc"}' "$api?action=delete-invoice")
test "$code" = 401
curl -fsS -H "Cookie: HLINENKA_ADMIN=$sid" -H 'Content-Type: application/json' \
 --data '{"id":"ruckova-doc"}' "$api?action=delete-invoice" |
 jq -e '.ok==true and .deletedNumber=="Z2026-0001" and .nextAction=="issue-deposit"'
curl -fsS -H "Cookie: HLINENKA_ADMIN=$sid" "$api?action=admin" |
 jq -e '(.records|length)==1 and .records[0].status=="pending" and (.invoices|length)==1 and .invoices[0].number=="2026001"'
python3 - <<'PY'
import json
with open('.hlinenka-private/reservations.json',encoding='utf-8') as f:d=json.load(f)
assert d['records'][0]['status']=='pending'
assert 'invoiceDepositId' not in d['records'][0]
assert len(d['deletedInvoices'])==1
assert d['deletedInvoices'][0]['invoice']['number']=='Z2026-0001'
assert d['invoices'][0]['number']=='2026001'
PY
echo 'PASS: smazani jen neodeslaneho dokladu, rezervace a cislo 2026001 zachovano.'
