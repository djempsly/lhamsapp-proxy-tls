#!/usr/bin/env bash
# Proxy TLS de LhamsApp — instalación en UN comando para un VPS Linux.
#
#   sudo ./install.sh proxy.tudominio.org [tu@correo.org]   instalar / reinstalar
#   sudo ./install.sh --update                              actualizar (tras bajar la versión nueva)
#   sudo ./install.sh --stop                                apagar (guarda el certificado)
#   sudo ./install.sh --uninstall                           apagar y borrar todo lo del proxy
#   ./install.sh --link                                     volver a mostrar el enlace
#
# Qué hace: instala Docker si falta, saca el certificado de Let's Encrypt para
# tu dominio, levanta nginx (sin root, sin logs de IPs) con renovación
# automática y te da el enlace para compartir.
# Guía en español simple: README.md
set -euo pipefail

cd "$(dirname "$0")"
DIR="$(pwd)"
PROJECT=lhproxytls

say()  { printf '\033[1;32m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m!! \033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31mXX \033[0m %s\n' "$*" >&2; exit 1; }

compose() { docker compose --project-name "$PROJECT" --project-directory "$DIR" "$@"; }

env_get() {
  if [ -f .env ]; then sed -n "s/^$1=//p" .env | tail -1; fi
}

share_link() {
  local domain="$1" port="${2:-443}"
  printf 'https://lhamsapp.com/proxy?type=tls&server=%s&port=%s\n' "$domain" "$port"
}

need_root() { [ "$(id -u)" -eq 0 ] || die "Corre con sudo: sudo $0 $*"; }

ensure_docker() {
  if command -v docker >/dev/null 2>&1 && docker compose version >/dev/null 2>&1; then
    return
  fi
  say "Instalando Docker (script oficial get.docker.com)…"
  command -v curl >/dev/null 2>&1 || die "Falta curl. Instálalo (apt install curl) y vuelve a correr."
  curl -fsSL https://get.docker.com -o /tmp/get-docker.sh
  sh /tmp/get-docker.sh
  rm -f /tmp/get-docker.sh
  systemctl enable --now docker >/dev/null 2>&1 || true
  docker compose version >/dev/null 2>&1 || die "Docker quedó sin 'docker compose'. Revisa la instalación."
}

port_busy() {
  if command -v ss >/dev/null 2>&1; then
    ss -ltnH "( sport = :$1 )" 2>/dev/null | grep -q .
  else
    return 1
  fi
}

case "${1:-}" in
  --link)
    d="$(env_get LHPROXY_DOMAIN)"
    [ -n "$d" ] || die "Todavía no está instalado."
    share_link "$d" "$(env_get LHPROXY_HTTPS_BIND)"
    exit 0
    ;;
  --stop)
    need_root "$@"
    compose down
    say "Proxy apagado. Tu certificado sigue en ./data (para volver: sudo $0 --update)."
    exit 0
    ;;
  --uninstall)
    need_root "$@"
    compose --profile letsencrypt down --volumes --rmi all || true
    rm -rf ./data .env
    say "Proxy borrado (contenedores, imágenes y certificado). Puedes borrar esta carpeta."
    exit 0
    ;;
  --update)
    need_root "$@"
    [ -f .env ] || die "No está instalado. Usa: sudo $0 tu.dominio"
    ensure_docker
    compose pull
    compose up -d --remove-orphans
    say "Actualizado."
    share_link "$(env_get LHPROXY_DOMAIN)" "$(env_get LHPROXY_HTTPS_BIND)"
    exit 0
    ;;
  -h|--help|"")
    sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'
    exit 0
    ;;
esac

DOMAIN="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')"
EMAIL="${2:-}"
need_root "$@"

[[ "$DOMAIN" =~ ^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$ ]] \
  || die "\"$1\" no parece un dominio (ej. proxy.tudominio.org)."
if [ -n "$EMAIL" ] && ! [[ "$EMAIL" =~ ^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$ ]]; then
  die "\"$EMAIL\" no parece un correo."
fi
case "$DOMAIN" in
  *lhamsapp.com) die "Usa TU dominio, no uno de LhamsApp." ;;
esac

[ "$(uname -s)" = "Linux" ] || die "Este instalador es para un VPS Linux."
ensure_docker

# ¿El dominio apunta a este servidor? (solo aviso: puede haber NAT o CDN)
if command -v curl >/dev/null 2>&1 && command -v getent >/dev/null 2>&1; then
  my_ip="$(curl -fsS --max-time 5 https://1.1.1.1/cdn-cgi/trace 2>/dev/null | sed -n 's/^ip=//p')"
  dns_ips="$(getent ahostsv4 "$DOMAIN" 2>/dev/null | awk '{print $1}' | sort -u | tr '\n' ' ')"
  if [ -z "$dns_ips" ]; then
    die "$DOMAIN no resuelve todavía. Crea el registro A con la IP de este VPS${my_ip:+ ($my_ip)} y espera unos minutos."
  fi
  if [ -n "$my_ip" ] && ! printf '%s' "$dns_ips" | grep -qw "$my_ip"; then
    warn "$DOMAIN apunta a $dns_ips pero este VPS sale por $my_ip. Si el certificado falla, revisa el registro A (sin proxy de Cloudflare: nube gris)."
  fi
fi

for p in 80 443; do
  if port_busy "$p" && ! compose ps --status running 2>/dev/null | grep -q nginx; then
    die "El puerto $p ya lo usa otro programa. Este proxy necesita el 80 y el 443 libres."
  fi
done

say "Preparando carpetas…"
mkdir -p data/letsencrypt data/acme
chown -R 101:101 data
chmod 700 data/letsencrypt

cat > .env <<ENV
LHPROXY_DOMAIN=$DOMAIN
LHPROXY_EMAIL=$EMAIL
LHPROXY_HTTPS_BIND=443
LHPROXY_HTTP_BIND=80
LHPROXY_ALLOWLIST=./nginx/allowlist.conf
LHPROXY_DATA=./data
COMPOSE_PROFILES=letsencrypt
ENV
chmod 600 .env

# Web de fachada: con tu dominio de título (cámbiala por la tuya si quieres:
# mientras más se parezca a una web de verdad, mejor).
if grep -q '<title>Bienvenido</title>' site/index.html 2>/dev/null; then
  sed -i "s|<title>Bienvenido</title>|<title>$DOMAIN</title>|; s|<h1>Bienvenido</h1>|<h1>$DOMAIN</h1>|" site/index.html
fi

say "Bajando las imágenes (versiones fijas)…"
compose pull

if [ ! -f data/letsencrypt/live/lhproxy/fullchain.pem ]; then
  say "Pidiendo el certificado de Let's Encrypt para $DOMAIN…"
  compose down >/dev/null 2>&1 || true
  if [ -n "$EMAIL" ]; then mail_args=(-m "$EMAIL"); else mail_args=(--register-unsafely-without-email); fi
  compose run --rm --no-deps -p "80:8080" --entrypoint certbot certbot \
    certonly --standalone --http-01-port 8080 --non-interactive --agree-tos \
    "${mail_args[@]}" -d "$DOMAIN" --cert-name lhproxy \
    --config-dir /etc/letsencrypt --work-dir /tmp/work --logs-dir /tmp/logs \
    || die "No se pudo sacar el certificado. ¿El puerto 80 está abierto en el firewall del proveedor y $DOMAIN apunta aquí?"
fi

if command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -q "Status: active"; then
  say "Abriendo 80 y 443 en ufw…"
  ufw allow 80/tcp >/dev/null
  ufw allow 443/tcp >/dev/null
fi

say "Levantando el proxy…"
compose up -d --remove-orphans

sleep 3
if command -v curl >/dev/null 2>&1 \
  && curl -fsS --max-time 10 --resolve "$DOMAIN:443:127.0.0.1" "https://$DOMAIN/" -o /dev/null; then
  say "Funciona: https://$DOMAIN muestra la web normal."
else
  warn "No pude comprobar https://$DOMAIN desde aquí. Mira: docker compose -p $PROJECT ps"
fi

cat <<MSG

Listo. Comparte este enlace con quien lo necesite (por un canal seguro):

  $(share_link "$DOMAIN" 443)

- Tú no puedes leer nada de lo que pasa: va cifrado de punta a punta.
- No se guardan IPs de quien se conecta.
- El certificado se renueva solo.
- Volver a ver el enlace: $0 --link
MSG
