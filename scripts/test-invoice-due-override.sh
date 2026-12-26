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
sid=vyjimkasplatnostiadmin
printf 'admin|b:1;' > "$tmp/sessions/sess_$sid"
php -d "session.save_path=$tmp/sessions" -S 127.0.0.1:8787 -t dist >"$tmp/server.log" 2>&1 &
pid=$!
api='http://127.0.0.1:8787/api/rezervace.php'
for i in {1..30}; do if curl -sf "$api?action=health" >/dev/null;then break;fi;sleep 1;done
python3 - <<'PY'
import json
d={
'records':[{'id':'filip-test','name':'Filip Pěnička','start':'2026-12-30','end':'2027-01-02','status':'approved',
 'price':40000,'email':'filip@example.com','depositPaidAt':'2026-12-22T11:00:00+01:00','depositAmountPaid':20000,
 'paymentVs':'2026001'}],
'invoices':[{'id':'deposit-test','reservationId':'filip-test','status':'paid','type':'deposit','amount':20000,'number':'2026001'}]
}
with open('.hlinenka-private/reservations.json','w',encoding='utf-8') as f:json.dump(d,f,ensure_ascii=False)
PY
# Bez prihlaseni: zakaz zmeny splatnosti.
code=$(curl -sS -o "$tmp/unauth" -w '%{http_code}' -H 'Content-Type: application/json' \
 --data '{"id":"deposit-test","due":"2026-12-28"}' "$api?action=update-invoice-due")
test "$code" = 401
# Vystavena vyzva k doplatku: defaultni vyjimka pro Filipa 28.12.2026.
curl -fsS -H "Cookie: HLINENKA_ADMIN=$sid" -H 'Content-Type: application/json' \
 --data '{"id":"filip-test"}' "$api?action=issue-balance" |
 jq -e '.ok==true and .due=="2026-12-28"'
curl -fsS -H "Cookie: HLINENKA_ADMIN=$sid" "$api?action=admin" |
 jq -e '(.invoices|length)==2 and .invoices[1].due=="2026-12-28" and .invoices[1].amount==20000 and ((.sentEmails//[])|length)==0'
doc=$(curl -fsS -H "Cookie: HLINENKA_ADMIN=$sid" "$api?action=admin" | jq -r '.invoices[1].id')
curl -fsS -H "Cookie: HLINENKA_ADMIN=$sid" -H 'Content-Type: application/json' \
 --data "$(jq -nc --arg id "$doc" '{id:$id,due:"2026-12-29"}')" "$api?action=update-invoice-due" |
 jq -e '.ok==true and .due=="2026-12-29"'
curl -fsS -H "Cookie: HLINENKA_ADMIN=$sid" -H 'Content-Type: application/json' \
 --data "$(jq -nc --arg id "$doc" '{id:$id,due:"2026-12-28"}')" "$api?action=update-invoice-due" |
 jq -e '.ok==true and .due=="2026-12-28"'
code=$(curl -sS -o "$tmp/invalid" -w '%{http_code}' -H "Cookie: HLINENKA_ADMIN=$sid" -H 'Content-Type: application/json' \
 --data "$(jq -nc --arg id "$doc" '{id:$id,due:"2027-02-01"}')" "$api?action=update-invoice-due")
test "$code" = 409
code=$(curl -sS -o "$tmp/duplicate" -w '%{http_code}' -H "Cookie: HLINENKA_ADMIN=$sid" -H 'Content-Type: application/json' \
 --data '{"id":"filip-test"}' "$api?action=issue-balance")
test "$code" = 409
# V obou transportech odesilani hostovi prijde kopie na OWNER_MAIL.
grep -Fq "strcasecmp(\$to, OWNER_MAIL) !== 0" dist/api/rezervace.php
grep -Fq "'Cc: <'.OWNER_MAIL.'>'" dist/api/rezervace.php
grep -Fq "'RCPT TO:<'.OWNER_MAIL.'>'" dist/api/rezervace.php
echo 'PASS: Filipova vyjimka, uprava splatnosti, bez duplicity, CC pro SMTP i PHP-mail.'
