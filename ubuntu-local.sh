#!/usr/bin/env bash
# Instala e opera o stack local em Ubuntu (nativo ou WSL2).
set -Eeuo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT_DIR"
export PATH="$HOME/.local/share/pnpm/bin:$PATH"
ENV_FILE="${LOCAL_ENV_FILE:-.env.local}"
OVERRIDE=".runtime/docker-compose.ubuntu.yml"
COMPOSE=(docker compose -f docker-compose.local.yml -f "$OVERRIDE" --env-file "$ENV_FILE")

usage() {
  printf 'Uso: %s {install|start|stop|stop-docker|update|status|logs|voice-enable|voice-disable|uninstall [--purge --yes]}\n' "$0"
}

die() { printf 'Erro: %s\n' "$*" >&2; exit 1; }
say() { printf '▶ %s\n' "$*"; }

docker_client() {
  if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then return; fi
  if command -v docker.exe >/dev/null 2>&1 && docker.exe info >/dev/null 2>&1; then
    docker() { docker.exe "$@"; }
    export -f docker
    return
  fi
  die 'Docker indisponível. No WSL2, inicie o Docker Desktop e habilite a integração Ubuntu.'
}

prerequisites() {
  [[ "$EUID" != 0 ]] || die 'Execute como usuário normal, sem sudo.'
  if ! command -v curl >/dev/null 2>&1 || ! command -v openssl >/dev/null 2>&1 || ! command -v git >/dev/null 2>&1; then
    say 'Instalando ferramentas do Ubuntu...'
    sudo apt-get update || true
    sudo apt-get install -y curl git openssl ca-certificates
  fi
  if ! command -v node >/dev/null 2>&1; then
    say 'Instalando Node.js 22...'
    curl -fsSL https://deb.nodesource.com/setup_22.x | sudo -E bash -
    sudo apt-get install -y nodejs
  fi
  [[ "$(node -p 'process.versions.node.split(".")[0]')" == 22 ]] || die 'Este projeto requer Node.js 22 no Ubuntu.'
  if ! command -v docker >/dev/null 2>&1 && ! command -v docker.exe >/dev/null 2>&1; then
    if grep -qi microsoft /proc/version 2>/dev/null; then
      die 'Inicie o Docker Desktop no Windows e habilite a integração da distribuição Ubuntu em Settings > Resources > WSL Integration.'
    fi
    say 'Instalando Docker Engine...'
    curl -fsSL https://get.docker.com | sudo sh
    sudo systemctl enable --now docker
    sudo usermod -aG docker "$USER"
    die 'Docker instalado. Saia e entre novamente na sessão Ubuntu para ativar o grupo docker; depois repita o comando.'
  fi
  if ! command -v pnpm >/dev/null 2>&1; then
    say 'Instalando pnpm 9.15.9 para o usuário atual...'
    [[ "${EUID}" != 0 ]] || die 'Execute como usuário normal, sem sudo.'
    env -u SUDO_USER PNPM_VERSION=9.15.9 sh -c 'curl -fsSL https://get.pnpm.io/install.sh | sh -'
    export PATH="$HOME/.local/share/pnpm:$HOME/.local/share/pnpm/bin:$PATH"
  fi
  [[ "$(pnpm --version)" == 9.15.9 ]] || die 'pnpm 9.15.9 é obrigatório.'
  docker_client
}

supabase_status() {
  ./scripts/local-supabase.sh status 2>/dev/null
}

ensure_supabase() {
  if ! supabase_status >/dev/null; then
    say 'Iniciando Supabase local e aplicando o baseline...'
    ./scripts/local-supabase.sh start >/dev/null
  fi
}

ensure_env() {
  [[ ! -s "$ENV_FILE" ]] || grep -qx 'DESKCOMM_ENV_MODE=local' "$ENV_FILE" ||
    die "$ENV_FILE já existe e não pertence ao ambiente local; preserve-o antes de continuar."
  ./scripts/local-env.sh ensure
}

local_env_value() {
  awk -F= -v key="$1" '$1 == key {sub(/^[^=]*=/, ""); print; exit}' "$ENV_FILE"
}

set_local_env() {
  local key="$1" value="$2" tmp
  tmp="$(mktemp "${ENV_FILE}.XXXXXX")"
  chmod 600 "$tmp"
  awk -v key="$key" -v value="$value" '
    index($0, key "=") == 1 { if (!found++) print key "=" value; next }
    { print }
    END { if (!found) print key "=" value }
  ' "$ENV_FILE" > "$tmp"
  mv -f -- "$tmp" "$ENV_FILE"
}

require_local_install() {
  [[ -s "$ENV_FILE" && -f "$OVERRIDE" ]] || die 'Instale e inicie o stack local antes de configurar voz.'
  grep -qx 'DESKCOMM_ENV_MODE=local' "$ENV_FILE" || die 'Ambiente não local; configuração de voz cancelada.'
}

check_voice_connection() {
  local attempt
  for attempt in {1..10}; do
    if "${COMPOSE[@]}" exec -T app node -e '
      const url = process.env.WACALLS_API_BASE_URL;
      const token = process.env.WACALLS_API_TOKEN;
      if (!url || !token) process.exit(1);
      fetch(url + "/api/events", {
        headers: { Authorization: "Bearer " + token },
        signal: AbortSignal.timeout(5000),
      }).then((response) => process.exit(response.ok ? 0 : 1)).catch(() => process.exit(1));
    ' >/dev/null 2>&1; then
      return
    fi
    sleep 2
  done
  die 'WaCalls não respondeu com o token local. Confira: bash ubuntu-local.sh logs wacalls.'
}

write_override() {
  mkdir -p "$ROOT_DIR/.runtime"
  local status db_url db_internal image_override app_port
  status="$(supabase_status)"
  db_url="$(printf '%s' "$status" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>process.stdout.write(JSON.parse(s).DB_URL||""))')"
  [[ -n "$db_url" ]] || die 'Supabase não retornou DB_URL.'
  app_port="$(awk -F= '$1 == "APP_PORT" {print $2; exit}' "$ENV_FILE")"
  [[ "$app_port" =~ ^[0-9]+$ ]] || die 'APP_PORT inválida.'
  image_override=''
  if ! docker run --rm --entrypoint /bin/sh devlikeapro/waha:latest-2026.10.1 \
      -c 'test -s /usr/bin/tini && node --version >/dev/null' >/dev/null 2>&1; then
    say 'WAHA 2026.10.1 não inicia; usando a tag oficial 2026.11.1 neste ambiente.'
    docker pull --platform linux/amd64 devlikeapro/waha:latest-2026.11.1 >/dev/null
    docker run --rm --entrypoint /bin/sh devlikeapro/waha:latest-2026.11.1 \
      -c 'test -s /usr/bin/tini && node --version >/dev/null' >/dev/null 2>&1 || die 'WAHA não inicia.'
    image_override='    image: devlikeapro/waha:latest-2026.11.1'
  fi
  # No WSL/Docker Desktop o IP de hostname -I não é alcançável pelos
  # contêineres. O navegador fala com localhost; os servidores usam o gateway.
  db_internal="$(DB_URL="$db_url" node -e 'const u=new URL(process.env.DB_URL);u.hostname="host.docker.internal";process.stdout.write(u.toString())')"
  umask 077
  {
    printf 'services:\n'
    for service in app worker; do
      printf '  %s:\n    environment:\n' "$service"
      printf '      SUPABASE_SERVER_URL: http://host.docker.internal:54321\n'
      printf '      SUPABASE_DB_URL: %s\n      SUPABASE_DB_ADMIN_URL: %s\n' "$db_internal" "$db_internal"
      if [[ "$service" == app ]]; then
        printf '      NEXT_PUBLIC_SUPABASE_URL: http://localhost:54321\n'
        printf '      NEXT_PUBLIC_APP_URL: http://localhost:%s\n' "$app_port"
        printf '      NEXT_PUBLIC_ADMIN_URL: http://localhost:%s\n' "$app_port"
      fi
    done
    printf '  waha:\n'
    [[ -z "$image_override" ]] || printf '%s\n' "$image_override"
  } > "$OVERRIDE"
}

ensure_owner() {
  local credential_file="$HOME/.local/share/deskcomm-owner-password"
  mkdir -p "$(dirname "$credential_file")"
  if [[ ! -s "$credential_file" ]]; then
    umask 077
    openssl rand -out "$credential_file" -hex 18
  fi
  OWNER_EMAIL="${OWNER_EMAIL:-admin@admin.com}" \
    OWNER_PASSWORD="$(tr -d '\r\n' < "$credential_file")" \
    OWNER_ORG_NAME="${OWNER_ORG_NAME:-Deskcomm Local}" \
    NEXT_PUBLIC_SUPABASE_URL=http://localhost:54321 \
    pnpm exec tsx scripts/bootstrap-owner.ts >/dev/null
  printf 'Administrador: %s\nSenha local: %s (leia no seu terminal)\n' "${OWNER_EMAIL:-admin@admin.com}" "$credential_file"
}

start_stack() {
  prerequisites
  ensure_supabase
  ensure_env
  write_override
  say 'Construindo imagens locais (heap 8 GiB para o Next.js)...'
  "${COMPOSE[@]}" build --build-arg NODE_HEAP_MB=8192 app worker scheduler
  "${COMPOSE[@]}" up -d --no-build
  ensure_owner
  local app_port
  app_port="$(awk -F= '$1 == "APP_PORT" {print $2; exit}' "$ENV_FILE")"
  curl -fsS --max-time 30 "http://localhost:${app_port}/login" >/dev/null || die 'App iniciou, mas /login não respondeu.'
  printf 'Aplicação: http://localhost:%s/login\n' "$app_port"
}

case "${1:-}" in
  install)
    prerequisites
    say 'Instalando dependências do projeto para Linux...'
    CI=true pnpm install --frozen-lockfile --force
    start_stack
    ;;
  start) start_stack ;;
  update)
    prerequisites
    if [[ -d .git ]]; then
      [[ -z "$(git status --porcelain)" ]] || die 'Há alterações locais; atualize o código manualmente antes de executar update.'
      git pull --ff-only
    else
      say 'Sem metadados Git: atualizando as imagens a partir dos arquivos desta pasta.'
    fi
    pnpm install --frozen-lockfile
    ensure_supabase
    ./scripts/local-supabase.sh apply-baseline >/dev/null
    start_stack
    ;;
  stop)
    docker_client
    if [[ -s "$ENV_FILE" && -f "$OVERRIDE" ]]; then "${COMPOSE[@]}" down; fi
    ./scripts/local-supabase.sh stop
    ;;
  stop-docker)
    docker_client
    if [[ -s "$ENV_FILE" && -f "$OVERRIDE" ]]; then "${COMPOSE[@]}" down; fi
    ./scripts/local-supabase.sh stop || true
    if command -v docker.exe >/dev/null 2>&1; then
      docker.exe desktop stop
    else
      sudo systemctl stop docker
    fi
    ;;
  status)
    docker_client
    ./scripts/local-supabase.sh status | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const v=JSON.parse(s);console.log("Supabase: "+v.API_URL+" | Studio: "+v.STUDIO_URL)})'
    if [[ -s "$ENV_FILE" && -f "$OVERRIDE" ]]; then "${COMPOSE[@]}" ps; fi
    ;;
  logs)
    docker_client
    [[ -s "$ENV_FILE" && -f "$OVERRIDE" ]] || die 'Ambiente local não instalado.'
    "${COMPOSE[@]}" logs -f --tail=100 "${2:-app}"
    ;;
  voice-enable)
    prerequisites
    require_local_install
    [[ -n "$(local_env_value WACALLS_ADMIN_USER)" ]] || set_local_env WACALLS_ADMIN_USER deskcomm
    [[ -n "$(local_env_value WACALLS_ADMIN_PASSWORD)" ]] || set_local_env WACALLS_ADMIN_PASSWORD "$(openssl rand -hex 24)"
    [[ -n "$(local_env_value WACALLS_API_TOKEN)" ]] || set_local_env WACALLS_API_TOKEN "$(openssl rand -hex 24)"
    [[ -n "$(local_env_value WACALLS_PUBLIC_IP)" ]] || set_local_env WACALLS_PUBLIC_IP 127.0.0.1
    [[ -n "$(local_env_value WACALLS_WEBRTC_UDP_PORT)" ]] || set_local_env WACALLS_WEBRTC_UDP_PORT 7881
    profiles="$(local_env_value COMPOSE_PROFILES)"
    case ",$profiles," in *,voz,*) ;; *) set_local_env COMPOSE_PROFILES "${profiles:+$profiles,}voz" ;; esac
    set_local_env WACALLS_API_BASE_URL http://wacalls:8080
    start_stack
    check_voice_connection
    say 'WaCalls iniciado. Para permitir chamadas, ative Voz em Configurações > Segurança na organização.'
    ;;
  voice-disable)
    docker_client
    require_local_install
    set_local_env WACALLS_API_BASE_URL ''
    profiles="$(local_env_value COMPOSE_PROFILES)"
    profiles="$(printf '%s' "$profiles" | awk -F, '{for (i=1;i<=NF;i++) if ($i != "voz" && $i != "") printf "%s%s", (n++ ? "," : ""), $i}')"
    set_local_env COMPOSE_PROFILES "$profiles"
    "${COMPOSE[@]}" --profile voz stop wacalls
    start_stack
    say 'Voz desativada nesta instalação; dados de pareamento preservados.'
    ;;
  uninstall)
    if [[ $# -eq 3 && "${2:-}" == --purge && "${3:-}" == --yes ]]; then
      [[ -f "$OVERRIDE" && -s "$ENV_FILE" ]] || die 'Instalação local incompleta; remoção de dados cancelada.'
      grep -qx 'DESKCOMM_ENV_MODE=local' "$ENV_FILE" || die 'Ambiente não local; remoção de dados cancelada.'
    elif [[ $# -gt 1 ]]; then
      die 'Para remover dados use exatamente: uninstall --purge --yes.'
    fi
    docker_client
    if [[ $# -eq 3 && "${2:-}" == --purge && "${3:-}" == --yes ]]; then
      "${COMPOSE[@]}" down -v
      # Supabase CLI só apaga seu banco local com esta opção explícita.
      npx --yes supabase@2.117.0 stop --project-id deskcomm-crm --no-backup
      rm -f -- "$OVERRIDE"
      rm -f -- "$ENV_FILE" "$HOME/.local/share/deskcomm-owner-password"
      say 'Dados locais, volumes e credenciais removidos. Imagens Docker e ferramentas compartilhadas preservadas.'
    else
      if [[ -s "$ENV_FILE" && -f "$OVERRIDE" ]]; then "${COMPOSE[@]}" down; fi
      ./scripts/local-supabase.sh stop || true
      say 'Serviços removidos; banco, volumes e credenciais preservados. Para apagar dados: uninstall --purge --yes.'
    fi
    ;;
  *) usage; exit 2 ;;
esac
