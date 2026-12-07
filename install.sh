#!/usr/bin/env bash
# Instala ovpnctl: dependencias (vpn deps), el comando `vpn` en ~/.local/bin y la biblioteca ~/VPNs.
# Uso: ./install.sh [-y]   (-y instala las dependencias sin preguntar)
set -o nounset -o pipefail

DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
BIN=${OVPNCTL_BIN_DIR:-$HOME/.local/bin}
LIB=${VPN_ROOT:-$HOME/VPNs}

"$DIR/vpn" deps "$@" || exit 1

mkdir -p "$BIN" "$LIB" && ln -sf "$DIR/vpn" "$BIN/vpn" \
  || { echo "install: no pude crear el enlace en $BIN" >&2; exit 1; }
echo "Instalado: $BIN/vpn → $DIR/vpn"

case ":$PATH:" in
  *":$BIN:"*) ;;
  *) echo "Ojo: $BIN no está en tu PATH. Agrega a tu ~/.zshrc o ~/.bashrc:  export PATH=\"$BIN:\$PATH\"" ;;
esac
echo "Siguiente paso: descarga tus .ovpn y ejecuta: vpn add"
