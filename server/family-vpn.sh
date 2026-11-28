#!/usr/bin/env bash
# family-vpn.sh — личный VPN на ~10 человек: VLESS + XHTTP + REALITY (Xray)
# Запуск на чистом Ubuntu/Debian сервере ЗА ГРАНИЦЕЙ, от root:
#   bash family-vpn.sh install     — установить и выдать ссылки
#   bash family-vpn.sh links       — показать ссылки и QR ещё раз
#   bash family-vpn.sh add Имя     — добавить человека
#   bash family-vpn.sh del Имя     — удалить человека
#   bash family-vpn.sh check       — проверить, что всё работает
set -euo pipefail

STATE=/etc/family-vpn
CFG=/usr/local/etc/xray/config.json
PORT=443
SNI="${SNI:-www.microsoft.com}"   # сайт, под который маскируемся (можно поменять: SNI=www.apple.com bash family-vpn.sh install)
USERS="${USERS:-10}"

need_root() { [ "$(id -u)" = 0 ] || { echo "Запусти от root (sudo -i)"; exit 1; }; }

write_config() {
  source "$STATE/keys"
  local clients="" first=1
  while IFS=: read -r name uuid; do
    [ -z "$name" ] && continue
    [ $first = 1 ] || clients+=","
    clients+="{\"id\":\"$uuid\",\"email\":\"$name\"}"
    first=0
  done < "$STATE/users"
  cat > "$CFG" <<EOF
{
  "log": {"loglevel": "warning"},
  "inbounds": [{
    "port": $PORT,
    "protocol": "vless",
    "settings": {"clients": [$clients], "decryption": "none"},
    "streamSettings": {
      "network": "xhttp",
      "xhttpSettings": {"path": "$XPATH", "mode": "auto"},
      "security": "reality",
      "realitySettings": {
        "target": "$SNI:443",
        "serverNames": ["$SNI"],
        "privateKey": "$PRIV",
        "shortIds": ["$SID"]
      }
    },
    "sniffing": {"enabled": true, "destOverride": ["http", "tls", "quic"]}
  }],
  "outbounds": [
    {"protocol": "freedom", "tag": "direct"},
    {"protocol": "blackhole", "tag": "block"}
  ],
  "routing": {"rules": [
    {"type": "field", "ip": ["geoip:private"], "outboundTag": "block"},
    {"type": "field", "protocol": ["bittorrent"], "outboundTag": "block"}
  ]}
}
EOF
  systemctl restart xray
}

link_for() {
  source "$STATE/keys"
  local name="$1" uuid="$2" p
  p=$(printf '%s' "$XPATH" | sed 's#/#%2F#g')
  echo "vless://$uuid@$IP:$PORT?encryption=none&security=reality&sni=$SNI&fp=chrome&pbk=$PUB&sid=$SID&type=xhttp&path=$p&mode=auto#$name"
}

show_links() {
  while IFS=: read -r name uuid; do
    [ -z "$name" ] && continue
    echo; echo "===== $name ====="
    l=$(link_for "$name" "$uuid"); echo "$l"
    command -v qrencode >/dev/null && qrencode -t ansiutf8 "$l"
  done < "$STATE/users"
}

install() {
  need_root
  apt-get update -qq && apt-get install -y -qq curl openssl qrencode >/dev/null
  bash -c "$(curl -fsSL https://github.com/XTLS/Xray-install/raw/main/install-release.sh)" @ install
  mkdir -p "$STATE"
  # Ускорение: BBR
  grep -q bbr /etc/sysctl.conf || { echo "net.core.default_qdisc=fq" >> /etc/sysctl.conf; echo "net.ipv4.tcp_congestion_control=bbr" >> /etc/sysctl.conf; sysctl -p >/dev/null; }
  if [ ! -f "$STATE/keys" ]; then
    k=$(xray x25519)
    PRIV=$(echo "$k" | sed -n 1p | awk -F': *' '{print $2}')
    PUB=$(echo "$k" | sed -n 2p | awk -F': *' '{print $2}')   # Public key / Password
    SID=$(openssl rand -hex 8)
    XPATH="/$(openssl rand -hex 6)"
    IP=$(curl -4 -fsS https://api.ipify.org || curl -4 -fsS ifconfig.me)
    printf 'PRIV=%s\nPUB=%s\nSID=%s\nXPATH=%s\nIP=%s\n' "$PRIV" "$PUB" "$SID" "$XPATH" "$IP" > "$STATE/keys"
    : > "$STATE/users"
    for i in $(seq 1 "$USERS"); do echo "user$i:$(xray uuid)" >> "$STATE/users"; done
    chmod 600 "$STATE"/*
  fi
  write_config
  command -v ufw >/dev/null && ufw allow $PORT/tcp >/dev/null || true
  echo; echo "Готово! Ссылки для $USERS человек (каждому — своя):"
  show_links
}

add_user() { need_root; [ -n "${1:-}" ] || { echo "Укажи имя"; exit 1; }
  grep -q "^$1:" "$STATE/users" && { echo "Уже есть"; exit 1; }
  echo "$1:$(xray uuid)" >> "$STATE/users"; write_config
  link_for "$1" "$(grep "^$1:" "$STATE/users" | cut -d: -f2)"; }

del_user() { need_root; sed -i "/^$1:/d" "$STATE/users"; write_config; echo "Удалён: $1"; }

check() {
  echo -n "Xray: "; systemctl is-active xray || true
  echo -n "Порт $PORT: "; ss -ltn | grep -q ":$PORT " && echo "слушает" || echo "НЕ слушает"
  for h in telegram.org api.telegram.org youtube.com supercell.com instagram.com discord.com chatgpt.com; do
    t=$(curl -o /dev/null -s -m 8 -w '%{time_total}' "https://$h" || echo fail)
    printf '  %-18s %s\n' "$h" "$t"
  done
  echo "Пользователей: $(grep -c : "$STATE/users")"
}

case "${1:-}" in
  install) install ;;
  links) show_links ;;
  add) add_user "${2:-}" ;;
  del) del_user "${2:-}" ;;
  check) check ;;
  *) sed -n 2,9p "$0" ;;
esac
