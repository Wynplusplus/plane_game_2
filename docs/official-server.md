# Running the official server

The official server provides **Official battles**: players queue with one aircraft and are
matched by battle rating (BR). The VPS runs:

- the **matchmaker** (`matchmaker/matchmaker.py`, Python standard library + sqlite). It
  holds the queue, forms matches, receives results and adjusts the BRs;
- 2–4 **battle servers**: the release server build in matchmade mode, one per game port;
- **Caddy** for HTTPS in front of the matchmaker (and the master server list, if you host
  that too).

```
players --HTTPS--> Caddy --> matchmaker <--HTTP poll (signed)-- battle servers <--ENet/UDP-- players
```

## How matchmaking works

- **BR window.** A battle's BR is the highest BR among its players. It takes the waiting
  players whose BR is up to 1.0 below that: a 4.3 battle takes 3.3–4.3.
- **When a battle starts.** As soon as two teams are full (8 v 8), or once the longest-waiting
  player in the window has waited 60 s. Bots fly the empty places, choosing aircraft from
  the same BR window.
- **Team balance.** Players are placed highest BR first, each into the team with the lower
  BR total.
- **Invitations.** Battle servers only admit invited players. Each player gets a single-use
  join token, which fixes their team and aircraft.
- **Results.** After a battle, the server reports every pilot's aircraft, team, kills and
  whether they survived. The report is signed with the shared secret, so only your battle
  servers can submit statistics.
- **BR adjustment.** Only aircraft flown by people are rated, with Elo against the
  opposing aircraft. Once a day, each aircraft that has 50 or more rated battles moves at
  most one BR step toward the BR its results suggest. It never moves more than 1.0 from
  its seed (`battle_rating` in the aircraft file). The history is in the database.

Players are anonymous: there are no accounts and no per-player data. Only the aircraft
statistics are stored.

## Setting up (Debian/Ubuntu VPS, 2–4 cores)

One 16-aircraft battle uses about one core. A 4-core VPS runs 3 battle servers plus the
matchmaker.

```sh
adduser --system --group --home /home/planegame planegame
mkdir -p /opt/plane-game-2 /etc/plane-game-2 /var/lib/plane-game-2
chown planegame: /var/lib/plane-game-2
# The game repository (for the matchmaker and the aircraft seeds) at the released tag:
git clone --branch v0.10.0 https://github.com/Wynplusplus/plane_game_2 /opt/plane-game-2
# The release server build next to it:
mkdir /opt/plane-game-2/server
tar xzf plane_game_2-server-0.10.0-linux-x86_64.tar.gz -C /opt/plane-game-2/server
# Shared secret between the matchmaker and the battle servers:
head -c 32 /dev/urandom | base64 > /etc/plane-game-2/secret.txt
chown root:planegame /etc/plane-game-2/secret.txt && chmod 640 /etc/plane-game-2/secret.txt
cp /opt/plane-game-2/deploy/*.service /etc/systemd/system/
# Edit --public-address in plane-game-2-matchmaker.service: the host players connect to.
systemctl daemon-reload
systemctl enable --now plane-game-2-matchmaker
systemctl enable --now plane-game-2-battle@24700 plane-game-2-battle@24702 plane-game-2-battle@24704
apt install caddy && cp /opt/plane-game-2/deploy/Caddyfile /etc/caddy/Caddyfile   # edit the host names
systemctl reload caddy
sh /opt/plane-game-2/deploy/firewall.sh
```

Then put `https://mm.example.org` into `OFFICIAL_MATCHMAKER` in `ui/menu.gd`, so the
game uses it by default. Players can also enter it on the Official battles page.

## Running it

- **Status:** `curl https://mm.example.org/status` shows how many players are queued, the
  servers, and how many of them are idle. `curl https://mm.example.org/br` shows the
  current battle ratings.
- **Logs:** `journalctl -u plane-game-2-matchmaker -f` and
  `journalctl -u 'plane-game-2-battle@*' -f`.
- **Backups:** copy `/var/lib/plane-game-2/matchmaker.db`, using
  `sqlite3 matchmaker.db ".backup backup.db"` while it runs.
- **Updates:** new game versions change the network protocol or the content hash. Battle
  servers report their version, and the matchmaker refuses queueing players with another
  version and tells them to update. To update:
  1. Stop the battle servers.
  2. Install the new server build, and `git checkout` the new tag for the matchmaker.
  3. Start everything again.

  The BR statistics carry over. If you change an aircraft's seed, its BR restarts from
  the new seed.
- **Test locally first:** `tools/mm_integration.sh` runs the matchmaker, two battle
  servers and two queued clients on one machine and plays a one-minute battle.
