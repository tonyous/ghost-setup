#!/bin/bash
# CoD Route - server side. Turns a free Ubuntu cloud server (e.g. Oracle Always Free, San Jose)
# into a private WireGuard relay. Run as root. Safe to run again: it keeps the same keys.
# At the end it prints one line starting with CODROUTE: - the CoD Route window reads it.
set -e
export DEBIAN_FRONTEND=noninteractive
apt-get update -y -qq >/dev/null
apt-get install -y -qq wireguard iptables curl >/dev/null

D=/etc/wireguard; mkdir -p $D; chmod 700 $D; cd $D
umask 077
[ -f server.key ] || wg genkey > server.key
[ -f client.key ] || wg genkey > client.key
wg pubkey < server.key > server.pub
wg pubkey < client.key > client.pub

WAN=$(ip route show default | awk '{print $5; exit}')
PUBIP=$(curl -fs4 --max-time 10 https://api.ipify.org || true)
[ -n "$PUBIP" ] || PUBIP=$(curl -fs4 --max-time 10 https://ifconfig.me || true)
[ -n "$PUBIP" ] || { echo "Could not find this server's public IP"; exit 1; }

cat > wg0.conf <<EOF
[Interface]
Address = 10.66.0.1/24
ListenPort = 51820
PrivateKey = $(cat server.key)
PostUp = iptables -I INPUT -p udp --dport 51820 -j ACCEPT; iptables -I FORWARD -i wg0 -j ACCEPT; iptables -I FORWARD -o wg0 -j ACCEPT; iptables -t nat -A POSTROUTING -o $WAN -j MASQUERADE
PostDown = iptables -D INPUT -p udp --dport 51820 -j ACCEPT; iptables -D FORWARD -i wg0 -j ACCEPT; iptables -D FORWARD -o wg0 -j ACCEPT; iptables -t nat -D POSTROUTING -o $WAN -j MASQUERADE

[Peer]
PublicKey = $(cat client.pub)
AllowedIPs = 10.66.0.2/32
EOF

echo 'net.ipv4.ip_forward=1' > /etc/sysctl.d/99-codroute.conf
sysctl -q -p /etc/sysctl.d/99-codroute.conf
systemctl enable -q wg-quick@wg0
systemctl restart wg-quick@wg0

CLIENT="[Interface]
PrivateKey = $(cat client.key)
Address = 10.66.0.2/32
DNS = 1.1.1.1
MTU = 1380

[Peer]
PublicKey = $(cat server.pub)
Endpoint = $PUBIP:51820
AllowedIPs = 0.0.0.0/0
PersistentKeepalive = 25"
echo "CODROUTE:$(printf '%s' "$CLIENT" | base64 -w0)"
