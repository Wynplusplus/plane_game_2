#!/bin/sh
# Firewall for the official server (ufw). Battle servers use even ports 24700, 24702, ...;
# each also has its status port (+1), which official servers do not open.
ufw allow OpenSSH
ufw allow 80/tcp     # HTTPS certificates (Caddy)
ufw allow 443/tcp    # matchmaker and server list
ufw allow 24700:24710/udp
ufw enable
