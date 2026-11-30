#!/usr/bin/env bash
# End-to-end check of official matchmaking on localhost: the matchmaker, two matchmade battle
# servers and two queued headless clients. A one-minute match is formed, played (bots fill),
# reported, and stored. Usage: tools/mm_integration.sh   (GODOT=<binary> as for test.sh)
set -u
cd "$(dirname "$0")/.." || exit 1
GODOT="${GODOT:-flatpak run org.godotengine.Godot}"
W="$PWD/movie/mm"
rm -rf "$W" && mkdir -p "$W"
head -c 24 /dev/urandom | base64 > "$W/secret.txt"
MM=18090
pids=()
cleanup() { for p in "${pids[@]}"; do kill "$p" 2>/dev/null; done; pkill -f "matchmaker=http://127.0.0.1:$MM" 2>/dev/null; pkill -f "official-url=http://127.0.0.1:$MM" 2>/dev/null; }
trap cleanup EXIT
python3 matchmaker/matchmaker.py --content content/core/aircraft --secret-file "$W/secret.txt" \
	--public-address 127.0.0.1 --bind 127.0.0.1 --port $MM --db "$W/mm.db" \
	--team-size 2 --max-wait 5 --duration-min 1 > "$W/matchmaker.log" 2>&1 &
pids+=($!)
$GODOT --headless --path . --import >/dev/null 2>&1
for port in 24811 24813; do
	$GODOT --headless --path . -- --dedicated=$port --matchmaker=http://127.0.0.1:$MM \
		--secret-file="$W/secret.txt" --no-console > "$W/server_$port.log" 2>&1 &
	pids+=($!)
done
sleep 8   # servers register (their poll tells the matchmaker the game version)
for who in Alpha:p51d Bravo:fw190_a4; do
	$GODOT --headless --path . --quit-after 14000 -- --official-queue=${who#*:} \
		--official-url=http://127.0.0.1:$MM --name=${who%%:*} > "$W/client_${who%%:*}.log" 2>&1 &
	pids+=($!)
done
ok=0
for i in $(seq 1 60); do
	sleep 5
	n=$(python3 -c "import sqlite3; print(sqlite3.connect('$W/mm.db').execute('SELECT COUNT(DISTINCT match_id) FROM results WHERE human=1').fetchone()[0])" 2>/dev/null || echo 0)
	if [ "$n" -ge 1 ]; then ok=1; break; fi
done
echo "--- matchmaker status: $(curl -s http://127.0.0.1:$MM/status)"
grep -h -e "matchmade:" -e "matchmaker:" "$W"/server_*.log | head -10
grep -h -e "net: in the battle" -e "battle is over" "$W"/client_*.log | head -6
python3 - "$W/mm.db" <<'PY'
import sqlite3, sys
db = sqlite3.connect(sys.argv[1])
for row in db.execute("SELECT match_id, aircraft, team, human, kills, alive, won, round(score,2) FROM results ORDER BY human DESC"):
    print("result:", row)
for row in db.execute("SELECT id, elo, round(strength,1), matches FROM aircraft WHERE matches > 0"):
    print("aircraft:", row)
PY
if [ $ok = 1 ]; then echo "PASS: a matchmade battle with queued players was played and recorded"; exit 0; fi
echo "FAIL: no result recorded"; exit 1
