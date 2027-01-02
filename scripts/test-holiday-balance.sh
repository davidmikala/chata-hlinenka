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
sid="svatkytest20261223abc"
printf 'admin|b:1;' > "$tmp/sessions/sess_$sid"
php -d "session.save_path=$tmp/sessions" -S 127.0.0.1:8799 -t dist >"$tmp/server.log" 2>&1 &
pid=$!
api='http://127.0.0.1:8799/api/rezervace.php'
for i in {1..30}; do if curl -fsS "$api?action=health" >/dev/null 2>&1;then break;fi; sleep 1;done
test_price(){
  local a="$1" b="$2" expected="$3" extra="$4"
  curl -fsS "$api?action=quote&start=$a&end=$b" |
  jq -e --argjson price "$expected" --argjson extra "$extra" '.ok==true and .total==$price and .holidaySurchargeApplied==$extra'
}
test_price 2027-07-03 2027-07-07 27000 2000
test_price 2027-07-03 2027-07-10 34000 2000
test_price 2027-07-07 2027-07-10 20000 0
test_price 2027-03-26 2027-03-29 22000 2000
test_price 2027-03-29 2027-03-31 22000 2000
test_price 2027-05-10 2027-05-12 20000 0
test_price 2026-12-30 2027-01-02 40000 0
curl -fsS "$api?action=quote&start=2027-12-24&end=2027-12-27" |
 jq -e '.total==null and .holidaySurchargeApplied==0'
curl -fsS "$api?action=calendar" |
 jq -e '.pricing.holidaySurcharge==2000 and .pricing.holidaySurchargeEnabled==true'
# Zvlastni zmena nastaveni pouze v izolovanem testovacim ulozisti.
payload='{"offShort":20000,"offWeek":28000,"extraNight":5000,"summerShort":25000,"summerThree":20000,"summerWeek":32000,"holidaySurcharge":3500,"holidaySurchargeEnabled":true}'
curl -fsS "$api?action=pricing" -H "Cookie: HLINENKA_ADMIN=$sid" -H 'Content-Type: application/json' --data "$payload" | jq -e '.ok==true'
test_price 2027-07-03 2027-07-07 28500 3500
payload='{"offShort":20000,"offWeek":28000,"extraNight":5000,"summerShort":25000,"summerThree":20000,"summerWeek":32000,"holidaySurcharge":3500,"holidaySurchargeEnabled":false}'
curl -fsS "$api?action=pricing" -H "Cookie: HLINENKA_ADMIN=$sid" -H 'Content-Type: application/json' --data "$payload" | jq -e '.ok==true'
test_price 2027-07-03 2027-07-07 25000 0
# Test nove výzvy k doplatku: prijata zaloha, jinak bez dokladu.
python3 - <<'PY'
import json
p=".hlinenka-private/reservations.json"
with open(p,encoding='utf-8') as f:d=json.load(f)
d['records']=[{
 'id':'test-balance','start':'2027-07-02','end':'2027-07-06','status':'approved',
 'name':'Testovací host','email':'test@example.com','price':27000,'source':'Test',
 'depositPaidAt':'2026-12-20T12:00:00+01:00','depositAmountPaid':13500,'paymentVs':'2026009001'}]
d['invoices']=[{
 'id':'test-deposit','reservationId':'test-balance','type':'deposit','status':'paid',
 'amount':13500,'number':'Z2026-0900'}]
with open(p,'w',encoding='utf-8') as f:json.dump(d,f,ensure_ascii=False)
PY
curl -fsS "$api?action=admin" -H "Cookie: HLINENKA_ADMIN=$sid" |
 jq -e '(.invoices|length)==1'
curl -fsS "$api?action=issue-balance" -H "Cookie: HLINENKA_ADMIN=$sid" -H 'Content-Type: application/json' -d '{"id":"test-balance"}' |
 jq -e '.ok==true and .due=="2027-06-27"'
curl -fsS "$api?action=admin" -H "Cookie: HLINENKA_ADMIN=$sid" |
 jq -e '(.invoices|length)==2 and .invoices[1].type=="balance" and .invoices[1].amount==13500 and .invoices[1].due=="2027-06-27" and ((.sentEmails//[])|length)==0'
code=$(curl -sS -o "$tmp/retry.json" -w '%{http_code}' "$api?action=issue-balance" -H "Cookie: HLINENKA_ADMIN=$sid" -H 'Content-Type: application/json' -d '{"id":"test-balance"}')
test "$code" = 409
echo 'PASS: serverove ceny, zmena v DM, doplatek 5 dni pred pobytem, bez duplicity a odesilani.'
