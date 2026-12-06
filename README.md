# ovpnctl

Conéctate a tus perfiles `.ovpn` desde la carpeta donde estés, con un menú `fzf`,
openvpn en segundo plano y un solo túnel a la vez. Pensado para labs como
HackTheBox, TryHackMe o Hack Smarter, pero sirve con cualquier `.ovpn`.

```
$ cd ~/VPNs/HTB
$ vpn us-4
Conectando a machines_us-4.ovpn…
Conectado: machines_us-4.ovpn → 10.10.14.7

$ vpn status
● Conectado   machines_us-4.ovpn (HTB)
  IP          10.10.14.7
  PID         48213
  Tiempo      00:12:41

$ vpn off
Desconectado (machines_us-4.ovpn)
```

## Por qué

`sudo openvpn archivo.ovpn` te deja una terminal ocupada y no te dice si el
túnel sigue arriba. `vpn` lo lanza en segundo plano, espera a que la interfaz
tenga IP, te avisa si algo falla (credenciales, timeout, config rota) y corta
cualquier VPN anterior para que nunca queden dos túneles abiertos.

## Uso

| Comando | Qué hace |
|---|---|
| `vpn` | Menú `fzf` con los `.ovpn` de la carpeta actual (o de `~/VPNs/` si no hay ninguno) y conecta. |
| `vpn <texto>` | Menú prefiltrado. Si hay una sola coincidencia (por nombre o carpeta, p. ej. `vpn thm`), conecta directo. |
| `vpn <archivo>` | Conecta a ese `.ovpn`. |
| `vpn r` | Reconecta el último perfil usado. |
| `vpn off` | Corta la VPN. |
| `vpn status` | Perfil, IP, PID y tiempo conectado. Sale con código 0 si hay un túnel arriba. |
| `vpn log [-f]` | Log de openvpn (`-f` para seguirlo). |

Detalles:

- **Un solo túnel:** al conectar, corta el openvpn anterior, incluso uno que hayas lanzado a mano con `sudo openvpn`. No toca openvpn dentro de contenedores (Docker, Podman, LXC, k8s) ni servicios de systemd.
- **Errores claros:** `AUTH_FAILED`, openvpn que muere al arrancar o que no conecta en 20 s cortan el intento y muestran las últimas líneas del log.
- **Ctrl+C** mientras espera la conexión cancela y no deja openvpn corriendo.
- `sudo` te pide la contraseña solo después de elegir el perfil.

## Instalación

Requisitos: `bash` 5, `openvpn`, `fzf`, `sudo`, `iproute2` (`ip`), `procps` (`pgrep`), `util-linux` (`flock`).

```bash
# Arch
sudo pacman -S --needed openvpn fzf

git clone https://github.com/<tu-usuario>/ovpnctl.git
cd ovpnctl
ln -s "$PWD/vpn" ~/.local/bin/vpn   # o: install -Dm755 vpn ~/.local/bin/vpn
```

Organiza tus perfiles en `~/VPNs/<PLATAFORMA>/` (por ejemplo `~/VPNs/HTB/`, `~/VPNs/THM/`).

## Integración con polybar (opcional)

Si el perfil está en una carpeta `HTB/` o `THM/`, `vpn` escribe `htb` o `thm` en
`~/.cache/vpn_platform` y manda `USR1` al proceso cuyo PID está en
`$XDG_RUNTIME_DIR/ipinfo-vpn.pid`, solo si ese proceso es un script llamado
`IpInfo`. Así un módulo de polybar puede cambiar el logo y el color al instante.
Si no usas nada de esto, no pasa nada.

## Configuración

Todo se puede cambiar con variables de entorno:

| Variable | Por defecto | Uso |
|---|---|---|
| `VPN_ROOT` | `~/VPNs` | Dónde buscar perfiles si la carpeta actual no tiene ninguno. |
| `VPN_TIMEOUT` | `20` | Segundos de espera al conectar. |
| `VPN_SUDO` | `sudo` (vacío si eres root) | Prefijo para los comandos con privilegios. |
| `VPN_OPENVPN` | `openvpn` | Binario de openvpn. |
| `VPN_STATE_DIR` | `$XDG_RUNTIME_DIR/vpn` | PID, log y estado de la conexión actual. |
| `VPN_CACHE_DIR` | `~/.cache/vpn` | Último perfil usado (para `vpn r`). |
| `VPN_PLATFORM_FILE` | `~/.cache/vpn_platform` | Archivo de plataforma para la polybar. |
| `VPN_IPINFO_PIDFILE` | `$XDG_RUNTIME_DIR/ipinfo-vpn.pid` | PID al que avisar con `USR1`. |
| `VPN_CGROUP_SKIP` | `docker\|containerd\|libpod\|lxc\|kubepods\|machine\.slice\|system\.slice` | openvpn en estos cgroups no se cortan. |

## Tests

```bash
bash tests/test_vpn.sh              # todos
bash tests/test_vpn.sh test_off     # uno
```

Usan dobles de `openvpn`, `ip`, `fzf` y `sudo` (en `tests/fakebin/`): no
necesitan root ni red, y nunca tocan un openvpn real.

## Seguridad

- No subas tus `.ovpn` a ningún repo: llevan tu llave privada. El `.gitignore` de este repo los bloquea.
- No recomiendo una regla `NOPASSWD` de sudo para `openvpn`: un `.ovpn` puede ejecutar scripts como root.

## Licencia

[MIT](LICENSE)
