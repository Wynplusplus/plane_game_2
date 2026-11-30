#!/bin/sh
# Installs or updates the official Plane Game 2 server on a Debian/Ubuntu machine (run as root):
#   sh install.sh --version v0.11.0 --public-address 77.42.18.89 [--battles 2] [--port 8090]
# It installs the matchmaker (from the repository at that tag) and the release server build,
# creates the shared secret once, sets up systemd services (one battle server per game port:
# 24700, 24702, ...) and the firewall. Running it again with a newer --version updates
# everything and keeps the database and the secret.
set -eu
VERSION=""; ADDRESS=""; BATTLES=2; PORT=8090
REPO="https://github.com/Wynplusplus/plane_game_2"
while [ $# -gt 0 ]; do
	case "$1" in
		--version) VERSION="$2"; shift 2 ;;
		--public-address) ADDRESS="$2"; shift 2 ;;
		--battles) BATTLES="$2"; shift 2 ;;
		--port) PORT="$2"; shift 2 ;;
		*) echo "unknown option $1"; exit 2 ;;
	esac
done
[ -n "$VERSION" ] && [ -n "$ADDRESS" ] || { echo "need --version and --public-address"; exit 2; }
V="${VERSION#v}"

echo "== packages"
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq python3 sqlite3 ufw git curl ca-certificates >/dev/null

echo "== user and folders"
id planegame >/dev/null 2>&1 || adduser --system --group --home /home/planegame planegame
mkdir -p /opt/plane-game-2 /etc/plane-game-2 /var/lib/plane-game-2
chown planegame:planegame /var/lib/plane-game-2 /home/planegame

echo "== code $VERSION"
if [ -d /opt/plane-game-2/repo/.git ]; then
	git -C /opt/plane-game-2/repo fetch -q --tags origin
else
	git clone -q "$REPO" /opt/plane-game-2/repo
fi
git -C /opt/plane-game-2/repo checkout -q "$VERSION"

echo "== server build $V"
tmp=$(mktemp -d)
curl -fsSL -o "$tmp/server.tgz" "$REPO/releases/download/$VERSION/plane_game_2-server-$V-linux-x86_64.tar.gz"
curl -fsSL -o "$tmp/SHA256SUMS" "$REPO/releases/download/$VERSION/SHA256SUMS"
(cd "$tmp" && grep "plane_game_2-server-$V-linux-x86_64.tar.gz" SHA256SUMS | sed 's/  .*/  server.tgz/' | sha256sum -c -)
rm -rf /opt/plane-game-2/server.new && mkdir /opt/plane-game-2/server.new
tar xzf "$tmp/server.tgz" -C /opt/plane-game-2/server.new
rm -rf "$tmp"

echo "== secret"
if [ ! -s /etc/plane-game-2/secret.txt ]; then
	head -c 32 /dev/urandom | base64 > /etc/plane-game-2/secret.txt
fi
chown root:planegame /etc/plane-game-2/secret.txt
chmod 640 /etc/plane-game-2/secret.txt

echo "== services"
systemctl stop 'plane-game-2-battle@*' plane-game-2-matchmaker 2>/dev/null || true
rm -rf /opt/plane-game-2/server && mv /opt/plane-game-2/server.new /opt/plane-game-2/server
cat > /etc/systemd/system/plane-game-2-matchmaker.service <<UNIT
[Unit]
Description=Plane Game 2 matchmaker (official battles)
After=network-online.target
Wants=network-online.target

[Service]
User=planegame
WorkingDirectory=/opt/plane-game-2/repo
ExecStart=/usr/bin/python3 /opt/plane-game-2/repo/matchmaker/matchmaker.py --content /opt/plane-game-2/repo/content/core/aircraft --secret-file /etc/plane-game-2/secret.txt --public-address $ADDRESS --bind 0.0.0.0 --port $PORT --db /var/lib/plane-game-2/matchmaker.db
Restart=always
RestartSec=3
NoNewPrivileges=true
ProtectSystem=strict
ReadWritePaths=/var/lib/plane-game-2
PrivateTmp=true

[Install]
WantedBy=multi-user.target
UNIT
cat > /etc/systemd/system/plane-game-2-battle@.service <<UNIT
[Unit]
Description=Plane Game 2 official battle server on port %i
After=network-online.target plane-game-2-matchmaker.service
Wants=network-online.target

[Service]
User=planegame
Environment=HOME=/home/planegame
WorkingDirectory=/opt/plane-game-2/server
ExecStart=/opt/plane-game-2/server/plane_game_2-server.x86_64 -- --dedicated=%i --matchmaker=http://127.0.0.1:$PORT --secret-file=/etc/plane-game-2/secret.txt --no-console
Restart=always
RestartSec=3
NoNewPrivileges=true
ProtectSystem=strict
ReadWritePaths=/home/planegame
PrivateTmp=true

[Install]
WantedBy=multi-user.target
UNIT
systemctl daemon-reload
# Stop battle servers beyond the requested number (from an earlier, larger setup).
for unit in $(systemctl list-units --plain --no-legend 'plane-game-2-battle@*' | awk '{print $1}'); do
	systemctl disable --now "$unit" >/dev/null 2>&1 || true
done
systemctl enable --now plane-game-2-matchmaker
i=0
while [ $i -lt "$BATTLES" ]; do
	systemctl enable --now "plane-game-2-battle@$((24700 + 2 * i))"
	i=$((i + 1))
done

echo "== firewall"
ufw allow OpenSSH >/dev/null
ufw allow "$PORT/tcp" >/dev/null
ufw allow 24700:24710/udp >/dev/null
ufw --force enable >/dev/null

sleep 5
echo "== status"
curl -fsS "http://127.0.0.1:$PORT/status" && echo
systemctl --no-pager --plain list-units 'plane-game-2-*' | head -10
