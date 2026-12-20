ns() {
  ip netns exec "$NETNS" "$@"
}

api() {
  curl --silent --show-error --fail --max-time 10 "$@"
}

remove_interface() {
  ip -n "$NETNS" link del "$IFACE" 2>/dev/null || true
  ip link del "$IFACE" 2>/dev/null || true
}

remove_interface

login=$(
  curl --silent --show-error --max-time 10 --location --request POST \
    --form-string "username=$PIA_USER" \
    --form-string "password=$PIA_PASS" \
    --write-out "\n%{http_code}" \
    "https://www.privateinternetaccess.com/api/client/v2/token"
)
login_status=${login##*$'\n'}

if [[ $login_status == 401 || $login_status == 403 ]]; then
  echo "PIA refused the user name and password in the credentials file." >&2
  exit 78
fi

if [[ $login_status != 200 ]]; then
  echo "The PIA login answered with HTTP status $login_status." >&2
  exit 1
fi

token=$(jq -er .token <<<"${login%$'\n'*}")

server_list=$(api "https://serverlist.piaservers.net/vpninfo/servers/v6")
region=$(jq -ce --arg id "$PIA_REGION" '.regions[] | select(.id == $id)' <<<"${server_list%%$'\n'*}")

if [[ $(jq -r .port_forward <<<"$region") != true ]]; then
  echo "The PIA region $PIA_REGION does not forward ports." >&2
  exit 1
fi

server_ip=$(jq -er '.servers.wg[0].ip' <<<"$region")
server_name=$(jq -er '.servers.wg[0].cn' <<<"$region")

server() {
  local port=$1
  local path=$2
  shift 2
  curl --silent --show-error --fail --max-time 10 --get \
    --connect-to "$server_name::$server_ip:" \
    --cacert "$PIA_CA" \
    "$@" "https://$server_name:$port/$path"
}

private_key=$(wg genkey)
public_key=$(wg pubkey <<<"$private_key")

added=$(
  server 1337 addKey \
    --data-urlencode "pt@"<(printf '%s' "$token") \
    --data-urlencode "pubkey=$public_key"
)

if [[ $(jq -r .status <<<"$added") != OK ]]; then
  echo "PIA did not accept the WireGuard key." >&2
  exit 1
fi

peer_ip=$(jq -er .peer_ip <<<"$added")
server_key=$(jq -er .server_key <<<"$added")
server_port=$(jq -er .server_port <<<"$added")
dns=$(jq -er '.dns_servers[0]' <<<"$added")

ip link add "$IFACE" type wireguard
wg set "$IFACE" \
  private-key <(printf '%s' "$private_key") \
  peer "$server_key" \
  endpoint "$server_ip:$server_port" \
  allowed-ips 0.0.0.0/0 \
  persistent-keepalive 25
ip link set "$IFACE" netns "$NETNS"
ip -n "$NETNS" addr add "$peer_ip/32" dev "$IFACE"
ip -n "$NETNS" link set "$IFACE" up
ip -n "$NETNS" route add default dev "$IFACE"
printf 'nameserver %s\n' "$dns" >"/etc/netns/$NETNS/resolv.conf"

echo "Connected to $server_name in the PIA region $PIA_REGION."

signed=$(
  ns curl --silent --show-error --fail --max-time 10 --get \
    --connect-to "$server_name::$server_ip:" \
    --cacert "$PIA_CA" \
    --data-urlencode "token@"<(printf '%s' "$token") \
    "https://$server_name:19999/getSignature"
)

if [[ $(jq -r .status <<<"$signed") != OK ]]; then
  echo "PIA did not give a forwarded port." >&2
  exit 1
fi

payload=$(jq -er .payload <<<"$signed")
signature=$(jq -er .signature <<<"$signed")
port=$(base64 -d <<<"$payload" | jq -er .port)

echo "PIA forwards port $port."

last_bind=-900

while true; do
  if ((SECONDS - last_bind >= 900)); then
    bound=$(
      ns curl --silent --show-error --fail --max-time 10 --get \
        --connect-to "$server_name::$server_ip:" \
        --cacert "$PIA_CA" \
        --data-urlencode "payload=$payload" \
        --data-urlencode "signature=$signature" \
        "https://$server_name:19999/bindPort"
    )
    if [[ $(jq -r .status <<<"$bound") != OK ]]; then
      echo "PIA did not renew port $port." >&2
      exit 1
    fi
    last_bind=$SECONDS
  fi

  handshake=$(ns wg show "$IFACE" latest-handshakes | cut -f 2)
  if (($(date +%s) - handshake > 180)); then
    echo "The last WireGuard handshake is more than 180 seconds old." >&2
    exit 1
  fi

  current=$(ns transmission-remote "127.0.0.1:$RPC_PORT" --session-info 2>/dev/null | awk '/Listen port:/ { print $3 }' || true)
  if [[ $current != "$port" ]]; then
    ns transmission-remote "127.0.0.1:$RPC_PORT" --port "$port" >/dev/null 2>&1 || true
  fi

  sleep 60
done
