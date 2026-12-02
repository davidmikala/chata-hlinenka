#!/usr/bin/env bash
# Test iCal exportu potvrzene obsazenosti z MegaUbytka pri nezpracovane fakturaci.
set -euo pipefail
tmp=$(mktemp -d)
pid=""
cleanup(){
 if test -n "$pid";then kill "$pid" 2>/dev/null||true;fi
 rm -rf "$tmp" .hlinenka-private
}
trap cleanup EXIT
mkdir -p .hlinenka-private
python3 - <<'PY'
import json,time
data={
 "records":[
  {"id":"mega-pending","start":"2026-12-30","end":"2027-01-02","name":"Soukromý host","status":"pending","source":"MegaUbytko","externalCalendar":"megaubytko"},
  {"id":"echa-confirmed","start":"2027-03-10","end":"2027-03-13","name":"Host e-chalupy","status":"approved","externalCalendar":"echalupy","source":"e-chalupy.cz"},
  {"id":"own-confirmed","start":"2027-04-10","end":"2027-04-12","name":"Přímý host","status":"approved","source":"Ruční zadání"},
  {"id":"own-rejected","start":"2027-05-10","end":"2027-05-12","name":"Storno","status":"rejected","source":"Ruční zadání"},
 ],
 "megaubytkoUrl":"https://www.megaubytko.cz/ical-export/test.ics",
 "megaubytkoLastAttempt":int(time.time()),
 "megaubytkoLastOk":int(time.time()),
 "megaubytkoOccupied":[{"start":"2026-12-30","end":"2027-01-02"}],
 "echalupyOccupied":[{"start":"2027-03-10","end":"2027-03-13"}],
 "pricing":{}
}
with open(".hlinenka-private/reservations.json","w",encoding="utf-8") as f:json.dump(data,f,ensure_ascii=False)
PY
php -S 127.0.0.1:8796 -t dist > "$tmp/server.log" 2>&1 &
pid=$!
url='http://127.0.0.1:8796/api/rezervace.php?action=ical'
for i in {1..30}; do if curl -sf "$url" > "$tmp/feed.ics";then break;fi;sleep 1;done
grep -Fq 'DTSTART;VALUE=DATE:20261230' "$tmp/feed.ics"
grep -Fq 'DTEND;VALUE=DATE:20270102' "$tmp/feed.ics"
grep -Fq 'DTSTART;VALUE=DATE:20270410' "$tmp/feed.ics"
if grep -Fq 'DTSTART;VALUE=DATE:20270310' "$tmp/feed.ics";then echo "e-chalupy returned back to its own calendar" >&2;exit 1;fi
if grep -Fq 'DTSTART;VALUE=DATE:20270510' "$tmp/feed.ics";then echo "cancelled stay exported" >&2;exit 1;fi
if grep -Fq 'Soukromý host' "$tmp/feed.ics";then echo "guest data leak" >&2;exit 1;fi
test "$(grep -c 'BEGIN:VEVENT' "$tmp/feed.ics")" = 2
# Po zruseni externiho terminu v nove uspesne aktualizaci zmizi ze souboru.
python3 - <<'PY'
import json
p=".hlinenka-private/reservations.json"
with open(p,encoding="utf-8") as f:d=json.load(f)
d["megaubytkoOccupied"]=[]
with open(p,"w",encoding="utf-8") as f:json.dump(d,f,ensure_ascii=False)
PY
curl -fsS "$url" > "$tmp/cancelled.ics"
if grep -Fq 'DTSTART;VALUE=DATE:20261230' "$tmp/cancelled.ics";then echo "cancelled Mega booking still exported" >&2; exit 1;fi
test "$(grep -c 'BEGIN:VEVENT' "$tmp/cancelled.ics")" = 1
echo "PASS: Mega rezervace bez faktury se exportuje, e-chalupy ne, storno zmizi, jmena anonymni."
