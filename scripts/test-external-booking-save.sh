#!/usr/bin/env bash
# Testuje skutecne ulozeni doplnenych dat z externi rezervace a opakovane nacteni.
set -euo pipefail
tmp=$(mktemp -d)
folder=".hlinenka-private"
host="http://127.0.0.1:8782"
sid="hlinenkaqaexternal20261202001"
pid=""
cleanup(){
  if test -n "$pid";then kill "$pid" 2>/dev/null||true;fi
  rm -rf "$tmp" "$folder"
}
trap cleanup EXIT
mkdir -p "$tmp/sessions" "$folder"
printf 'admin|b:1;' > "$tmp/sessions/sess_$sid"
python3 - "$folder/reservations.json" <<'PY'
import json,sys
data={
 "records":[
  {"id":"qa-external-2026","start":"2026-12-30","end":"2027-01-02","status":"external_incomplete","name":"","email":"","phone":"","source":"MegaUbytko","externalCalendar":"megaubytko","createdAt":"2026-12-02T07:03:00+01:00"}
 ],"invoices":[],"pricing":{}
}
with open(sys.argv[1],"w",encoding="utf-8") as file:json.dump(data,file)
PY
php -d "session.save_path=$tmp/sessions" -S 127.0.0.1:8782 -t dist > "$tmp/server.log" 2>&1 &
pid=$!
for i in {1..30}; do if curl -fsS "$host/api/rezervace.php?action=health" >/dev/null 2>&1;then break;fi;sleep 1;done
api="$host/api/rezervace.php"
post(){ curl -fsS "$api?action=external-booking-complete" -H "Cookie: HLINENKA_ADMIN=$sid" -H 'Content-Type: application/json' --data "$1"; }
admin(){ curl -fsS "$api?action=admin" -H "Cookie: HLINENKA_ADMIN=$sid"; }
admin | jq -e '.records|length==1'
post '{"id":"qa-external-2026","name":"Testovací host","email":"","phone":"","adults":"","children":"","price":"","billingAddress":""}' | jq -e '.ok==true and .complete==false and .savedRecord.name=="Testovací host"'
admin | jq -e '.records[0].name=="Testovací host" and .records[0].status=="external_incomplete"'
post '{"id":"qa-external-2026","name":"Testovací host","email":"test@example.com","phone":"+420123456789","adults":"2","children":"0","price":"40000","billingAddress":"Testovací 123, 12345 Testov"}' | jq -e '.ok==true and .complete==true and .savedRecord.status=="pending"'
admin | jq -e '.records[0].name=="Testovací host" and .records[0].email=="test@example.com" and .records[0].phone=="+420123456789" and .records[0].price==40000 and .records[0].status=="pending"'
# Po opakovanem dotazu data zustavaji zachovana, bez vytvoreni faktury.
admin | jq -e '.records[0].billingAddress=="Testovací 123, 12345 Testov" and (.invoices|length)==0'
post '{"id":"qa-external-2026","name":"Nové testovací jméno","email":"test@example.com","phone":"+420123456789","adults":"2","children":"0","price":"40000","billingAddress":"Testovací 123, 12345 Testov"}' | jq -e '.ok==true and .complete==true'
admin | jq -e '.records[0].name=="Nové testovací jméno" and .records[0].billingName=="Nové testovací jméno"'
echo "PASS: rozpracovana, kompletni i opravena rezervace se skutecne zapsala a zustala po opakovanem nacteni."
