probe_url="$1"
state=unknown

open_portal() {
  local target
  target=$(curl --silent --max-time 5 --output /dev/null --write-out '%{redirect_url}' "$probe_url" || true)
  xdg-open "${target:-$probe_url}"
}

notify_portal() {
  local network action
  network=$(nmcli --get-values NAME,TYPE connection show --active | awk -F: '$2 ~ /wireless|ethernet/ { print $1; exit }' || true)
  action=$(notify-send \
    --app-name=NetworkManager \
    --urgency=critical \
    --icon=network-wireless-hotspot \
    --action=login="Open login page" \
    --wait \
    "Network login required" \
    "${network:-This network} needs you to sign in before you can use the internet.") || return 0
  if [[ $action == login ]]; then
    open_portal
  fi
}

handle() {
  if [[ $1 == portal && $state != portal ]]; then
    notify_portal &
  fi
  state=$1
}

handle "$(nmcli networking connectivity)"

while read -r line; do
  case $line in
    "Connectivity is now '"*"'")
      line=${line#"Connectivity is now '"}
      handle "${line%"'"}"
      ;;
  esac
done < <(LC_ALL=C nmcli --colors no monitor)
