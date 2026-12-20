ns() {
  sudo ip netns exec "$NETNS" "$@"
}

address() {
  "$@" curl --silent --max-time 10 https://1.1.1.1/cdn-cgi/trace | awk -F = '$1 == "ip" || $1 == "loc" { printf "%s ", $2 }'
}

echo "Interfaces in the namespace $NETNS:"
ns ip -brief addr

echo
echo "Routes in the namespace $NETNS:"
ns ip route

echo
echo "WireGuard:"
ns wg show "$IFACE" | grep -E 'endpoint|latest handshake|transfer' || echo "  no tunnel"

home=$(address env)
vpn=$(address sudo ip netns exec "$NETNS" || true)

echo
echo "Address of the desktop:   $home"
echo "Address of the namespace: ${vpn:-none, the namespace has no network}"

echo
pid=$(systemctl show --property MainPID --value transmission)
inside() {
  sudo nsenter --target "$pid" --mount --root "$@"
}
dns=$(inside "$(command -v cat)" /etc/resolv.conf 2>/dev/null | awk '$1 == "nameserver" { print $2 }' || true)
nscd=no
if inside "$(command -v test)" -e /run/nscd/socket; then
  nscd=yes
fi

echo "DNS server of Transmission: ${dns:-none}"
echo "Transmission can reach nscd: $nscd"

echo
echo "Transmission:"
ns transmission-remote "127.0.0.1:$RPC_PORT" --session-info | grep -E 'Listen port' || echo "  no answer"
ns transmission-remote "127.0.0.1:$RPC_PORT" --port-test || true

echo
if [[ $nscd == yes || $dns == 127.* ]]; then
  echo "RESULT: LEAK. Transmission can look up names outside the VPN."
  exit 1
fi

if [[ -z $vpn ]]; then
  echo "RESULT: the namespace has no network, so torrents are stopped."
elif [[ ${vpn%% *} == "${home%% *}" ]]; then
  echo "RESULT: LEAK. The namespace uses the address of the desktop."
  exit 1
else
  echo "RESULT: torrents use the VPN address."
fi
