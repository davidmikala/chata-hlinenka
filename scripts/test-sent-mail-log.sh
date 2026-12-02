#!/usr/bin/env bash
# Bezpecny integracni test kopie a poštovní evidence; žádný skutečný e-mail.
set -euo pipefail
tmp=$(mktemp -d)
pid=""
cleanup(){
 if test -n "$pid";then kill "$pid" 2>/dev/null||true;fi
 rm -rf "$tmp" .hlinenka-private
}
trap cleanup EXIT
mkdir -p "$tmp/sessions" .hlinenka-private
sid="hlinenkasentmailqa2026"
printf 'admin|b:1;' > "$tmp/sessions/sess_$sid"
export HLINENKA_QA_MAIL_FILE="$tmp/mail.eml"
cat > "$tmp/fake-sendmail.sh" <<'SH'
#!/bin/sh
cat > "$HLINENKA_QA_MAIL_FILE"
SH
chmod +x "$tmp/fake-sendmail.sh"
php -d "sendmail_path=$tmp/fake-sendmail.sh" -d "session.save_path=$tmp/sessions" -S 127.0.0.1:8795 -t dist > "$tmp/server.log" 2>&1 &
pid=$!
api='http://127.0.0.1:8795/api/rezervace.php'
for i in {1..30}; do if curl -fsS "$api?action=health" >/dev/null 2>&1;then break;fi;sleep 1;done
unauth=$(curl -sS -o "$tmp/rejected.json" -w '%{http_code}' "$api?action=sent-mails")
test "$unauth" = "401"
curl -fsS "$api?action=sent-mails" -H "Cookie: HLINENKA_ADMIN=$sid" | jq -e '.items|length==0'
# Vytvorime pouze soukromy testovaci doklad pro e-mail BEZ skutecne fakturace.
python3 - <<'PY'
import json
d={
 "records":[],"pricing":{},"invoices":[{
  "id":"qa-document-mail","reservationId":"qa-reservation","type":"balance",
  "number":"D2026-0001","status":"issued","dateStart":"2026-12-20",
  "dateEnd":"2026-12-22","token":"qa-token-for-privatetests",
  "customerEmail":"host@example.com"
 }]
}
with open(".hlinenka-private/reservations.json","w",encoding="utf-8") as f:json.dump(d,f,ensure_ascii=False)
PY
curl -fsS "$api?action=resend-invoice" -H "Cookie: HLINENKA_ADMIN=$sid" \
 -H 'Content-Type: application/json' -d '{"id":"qa-document-mail"}' | jq -e '.ok==true and .notified==true'
grep -Fiq 'Cc: <david@mikala.cz>' "$tmp/mail.eml"
curl -fsS "$api?action=sent-mails" -H "Cookie: HLINENKA_ADMIN=$sid" |
 jq -e '.items|length==1 and .[0].to=="host@example.com" and .[0].cc=="david@mikala.cz" and .[0].accepted==true' 2>/dev/null || \
 curl -fsS "$api?action=sent-mails" -H "Cookie: HLINENKA_ADMIN=$sid" |
 jq -e '.items|length==1 and .items[0].to=="host@example.com" and .items[0].cc=="david@mikala.cz" and .items[0].accepted==true'
# OTP přímo provozovateli – bez druhé kopie a bez uložení kódu do historie.
curl -fsS "$api?action=request-code" -H 'Content-Type: application/json' -d '{}' | jq -e '.ok==true'
if grep -Fiq 'Cc: <david@mikala.cz>' "$tmp/mail.eml";then
 echo "OTP pro provozovatele se nesmi kopirovat dvakrat" >&2; exit 1
fi
curl -fsS "$api?action=sent-mails" -H "Cookie: HLINENKA_ADMIN=$sid" | jq -e '
 .items|length==2 and .[0].to=="david@mikala.cz" and .[0].cc=="" and
 (.[0].body|contains("Obsah ověřovacího e-mailu se neukládá"))'
echo "PASS: kopie provozovateli, evidence odeslani, pristup pouze pro admina, skryty OTP."
