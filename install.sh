#!/usr/bin/env bash
# Bash script, run from a Linux/WSL/macOS terminal (not PowerShell)
# Created by fruitcakej

set -euo pipefail # stop on error, on unset variables, and on failures inside pipes

ENV_FILE=".env"
FILE="main.tar.gz"
DOWNLOAD="https://github.com/FiligranHQ/xtm-docker/archive/refs/heads/${FILE}"

print_banner() {
  cat >&2 <<'EOF'

  +------------------------------------------------+
  |   __  __ _____ __  __                          |
  |   \ \/ /|_   _|  \/  |    .--------.           |
  |    \  /   | | | |\/| |    |[] [] []|  ~~ >>>   |
  |    /  \   | | | |  | |    |[] [] []|  ~~ >>>   |
  |   /_/\_\  |_| |_|  |_|    '--------'           |
  |                                                |
  |   >> i n s t a l l e r  //  docker compose <<  |
  |   OpenCTI * OpenAEV * OpenCRQ * XTM One        |
  +------------------------------------------------+

EOF
}

detect_os() {
  case "$(uname -s)" in
  Linux)
    # WSL kernels contain "microsoft" in their version string
    if grep -qi microsoft /proc/version 2>/dev/null; then 
      echo "wsl"
    else
      echo "linux"
    fi
  ;;
  Darwin)
    echo "macos" ;;
  *)
    echo "unsupported" ;;
  esac
}

# Check that docker is installed and working ok
check_prereqs() {
  echo -e "Checking pre requisites for install\n" >&2
  if ! command -v docker 1>/dev/null; then
    echo -e "Docker engine is not installed, please follow notes in Github repo\n" >&2
    exit 1
  elif ! command -v curl >/dev/null 2>&1; then
    echo -e "Curl is not installed, install with the package manager of your system\n" >&2
    exit 1
  elif ! docker info >/dev/null 2>&1; then
    echo -e "Docker is stopped or Docker permissions have not been set as per the notes\n" >&2
    exit 1
  elif ! docker compose version >/dev/null 2>&1; then
    echo -e "Docker Compose V2 not installed, install the docker-compose-plugin package\n" >&2
    exit 1
  fi
}


# To check possibility that .env file is deleted but docker volumes exist. Re-generating the .env with valid volumes in existance, would cause a password mismatch.
check_orphan_volumes() {
  if  [ ! -f "$ENV_FILE" ]  && docker volume ls --format '{{.Name}}' | grep -q '^xtm_'; then
    cat >&2 <<'EOF'
      The .env file is missing but docker volumes currently exist
      You have 2 options

      Option 1: Restore your .env from a backup, OR
      Option 2: Start over. Warning: this deletes ALL data

      removes containers command
      docker rm -f $(docker ps -aq --filter label=com.docker.compose.project=xtm)

      removes networks command
      docker network rm $(docker network ls -q --filter label=com.docker.compose.project=xtm)

      to list volume use : docker volume ls -q | grep '^xtm_'
      docker volume rm $(docker volume ls -q | grep '^xtm_')

      to remove use : docker volume rm $(docker volume ls -q | grep '^xtm_')
      
EOF
    printf '\033[31m      The remove command above will delete ALL data\033[0m\n' >&2
    exit 1
  fi
}

# Auto pull relevant file & extract from Github repo
download_files() {
  if ! curl -fsSL "$DOWNLOAD" | tar -xz --strip-components=1; then
    printf '\033[31m  Failed to download file %s \033[0m\n' "$FILE" >&2
    exit 1
  else
    printf '\033[32m  Downloaded and extracted file %s OK! \033[0m\n' "$FILE" >&2
  fi
}

# Portable: uuidgen exists on macOS and most Linux distros.
# add a fallback for Linux without uuidgen (/proc/sys/kernel/random/uuid)
gen_uuid() {
  if ! command -v uuidgen >/dev/null; then
    cat /proc/sys/kernel/random/uuid; else
  uuidgen | tr '[:upper:]' '[:lower:]'
  fi
}

gen_b64_key() {
  openssl rand -base64 32
}

gen_hex() {
  openssl rand -hex 32
}

# Used to generate passwords for user logins
# urandom gen pass filtered via tr command for no symbols, length 24
gen_password() {
  LC_ALL=C tr -dc 'A-Za-z0-9' < /dev/urandom | head -c 24
}

# OPENCTI_ADMIN_PASSWORD is the reference copy of the shared admin password.
# If it exists, reuse it so reruns and upgrades keep all admin passwords identical.
ask_admin_password() {
  if ! grep -q "^OPENCTI_ADMIN_PASSWORD=" "${ENV_FILE}"; then
    local pw=''
    while [ "${#pw}" -lt 8 ]; do
      read -rsp "Type Admin password for OpenCTI/AEV/XTM-One OR (Enter to generate one, min 8 chars): " pw
      echo >&2
      
      if [ -z "$pw" ]; then
        pw="$(gen_password)"
        echo "A password was generated. You'll find it in .env" >&2
        break
      elif [ "${#pw}" -lt 8 ]; then
        echo "Your password is too short! " >&2
      fi  
    done
    printf '%s' "$pw"
  else
    grep "^OPENCTI_ADMIN_PASSWORD=" "${ENV_FILE}" | cut -d= -f2-
  fi
}

# Add KEY=VALUE to .env ONLY if KEY is not already there (this is what makes it idempotent)
# We don't want to overwrite a VAR on updates
ensure_env() {
  local file="$1" key="$2" value="$3"
  if ! grep -q "^${key}=" "$file" 2>/dev/null; then
    printf '%s=%s\n' "$key" "$value" >>"$file"
    printf '  setting VAR %s\n' "$key" >&2
  fi
}

copy_sample_defaults() {
  while IFS= read -r line; do  # IFS=  : don't trim spaces/tabs; -r : keep backslashes
    if [ -z "$line" ] || [[ "$line" == '#'* ]]; then  # Skip empty lines and comments
      continue
    fi
    local value="${line#*=}"  # cut from the start leaving the value, A comment was still attached on a VAR like  ' #Optionnal but recommended'
    value="${value%% #*}"  # cut from the first space to the end (drops inline comments)
    ensure_env "$ENV_FILE" "${line%%=*}" "$value" # call ensure_env with the 3 args
  done < .env.sample
}

# Need to check for placeholders not already covererd by a VAR
report_placeholders() {
  while IFS= read -r line; do
    if [ -z "$line" ] || [[ "$line" == '#'* ]]; then
      continue
    fi
    local key="${line%%=*}"
    case "$key" in
    SMTP_*|IMAP_*|XTM_ONE_OPENSANDBOX_NETWORK_ALLOW)  # skip over these values
      continue
    ;;
    esac
    local value="${line#*=}"
    value="${value%% #*}"
    if printf '%s' "$value" | grep -qiE 'changeme|00000000-0000-0000-0000-000000000000'; then
      printf '\n\033[33m Warning: %s has a placeholder value \033[0m' "$key" >&2
    fi
  done < "$ENV_FILE"
}

wait_for_app() {
  local service="$1"
  local tries=0
  local health
  while [ "$tries" -lt 120 ]; do
    health="$(docker compose ps --format '{{.Health}}' "$service")"
    case "$health" in
      healthy)
        printf '\033[32m  Service %s now started & healthy \033[0m\n' "$service" >&2
        return 0
      ;;
      "")
        printf '\033[31m  Service %s not running \033[0m\n' "$service" >&2
        return 1
      ;;
      *)
        printf '\033[33m  Still starting, lets have a little patience! \033[0m\n' >&2
      ;;
    esac
    tries=$(( tries +1 ))
    sleep 5
  done
  printf '\033[31m  Timeout reached on service %s \033[0m\n' "$service" >&2
  return 1
}

start_stack() {
  printf 'Starting the stack, first run pulls images, this can take a while\n' >&2
  if ! docker compose up -d; then
    printf '\033[31m  Failed to bring up the stack  \033[0m\n' >&2
    exit 1
  fi
  local service
  for service in opencti openaev opencrq xtm-one; do
    if ! wait_for_app "$service"; then #Verify stacks responding
      printf '\033[33m  App %s did not become healthy in time. Script will continue on \033[0m\n' "$service" >&2
    fi
  done
}

read_ports() {
  local file="$1"
  local wanted="$2"
  local key value
  while IFS='=' read -r key value; do
    case "$key" in
      "$wanted")
        printf '%s\n' "$value"
        return 0
      ;;
  esac
  done < "$file"
}

open_url() {
  local url="$1"
  printf '  %s\n' "$url" >&2        # rule 1: always print it
  case "$OS" in
    macos)
      open "$url" >/dev/null 2>&1 || true
    ;;
    linux)
      xdg-open "$url" >/dev/null 2>&1 || true
    ;;
    wsl)
      explorer.exe "$url" >/dev/null 2>&1 || true
    ;;
  esac
}

print_next_steps() {
  printf '\n\033[33m To add connectors, put them in a file called: docker-compose.override.yml \033[0m\n' >&2
  printf '\033[33m It is read automatically and never overwritten by this installer \033[0m\n' >&2
  printf '\033[33m Put their keys/tokens in .env \033[0m\n\n' >&2

}

OS="$(detect_os)"
echo >&2
echo "Detected OS: $OS" >&2

print_banner
check_prereqs
check_orphan_volumes
download_files

touch "$ENV_FILE" && chmod 600 "$ENV_FILE"

# We need to request the admin password for OpenCTI, AEV and XTM1 UI
ADMIN_PW="$(ask_admin_password)"

# Generate and check default VARS
ensure_env "$ENV_FILE" OPENCTI_ADMIN_TOKEN "$(gen_uuid)"
ensure_env "$ENV_FILE" OPENAEV_ADMIN_TOKEN "$(gen_uuid)"
ensure_env "$ENV_FILE" OPENCRQ_ADMIN_TOKEN "$(gen_uuid)"

ensure_env "$ENV_FILE" OPENCTI_ENCRYPTION_KEY "$(gen_b64_key)"

ensure_env "$ENV_FILE" OPENCTI_ADMIN_PASSWORD "$ADMIN_PW"
ensure_env "$ENV_FILE" OPENAEV_ADMIN_PASSWORD "$ADMIN_PW"
ensure_env "$ENV_FILE" XTM_ONE_ADMIN_PASSWORD "$ADMIN_PW"

ensure_env "$ENV_FILE" POSTGRES_PASSWORD "$(gen_password)"
ensure_env "$ENV_FILE" RABBITMQ_DEFAULT_PASS "$(gen_password)"
ensure_env "$ENV_FILE" XTM_ONE_POSTGRES_PASSWORD "$(gen_password)"
ensure_env "$ENV_FILE" OPENCRQ_POSTGRES_PASSWORD "$(gen_password)"
ensure_env "$ENV_FILE" OPENAEV_POSTGRES_PASSWORD "$(gen_password)"

ensure_env "$ENV_FILE" S3_ACCESS_KEY "$(gen_hex)"
ensure_env "$ENV_FILE" S3_SECRET_KEY "$(gen_hex)"
ensure_env "$ENV_FILE" OPENSANDBOX_API_KEY "$(gen_hex)"
ensure_env "$ENV_FILE" PLATFORM_REGISTRATION_TOKEN "$(gen_hex)"
ensure_env "$ENV_FILE" XTM_ONE_SECRET_KEY "$(gen_hex)"
ensure_env "$ENV_FILE" OPENAEV_ADMIN_ENCRYPTION_KEY "$(gen_hex)"
ensure_env "$ENV_FILE" OPENAEV_ADMIN_ENCRYPTION_SALT "$(gen_hex)"
ensure_env "$ENV_FILE" OPENAEV_HEALTHCHECK_KEY "$(gen_hex)"
ensure_env "$ENV_FILE" OPENCTI_HEALTHCHECK_ACCESS_KEY "$(gen_hex)"

ensure_env "$ENV_FILE" RABBITMQ_DEFAULT_USER "rabbituser"
ensure_env "$ENV_FILE" POSTGRES_USER "postgresuser"

copy_sample_defaults
report_placeholders

cat >&2 <<'EOF'


Email SMTP/IMAP values need to be filled in manually, only if you wish to use those. (Not mandatory)
Same for:
'COLLECTOR_NVD_NIST_CVE_API_KEY'
'XTM_ONE_ENTERPRISE_LICENSE'

EOF

start_stack

# get ports from .env and trigger default browser to open all 4 UI logon pages
for app in OPENCTI OPENAEV OPENCRQ XTM_ONE; do
  port="$(read_ports "$ENV_FILE" "${app}_PORT")"
  case "$port" in
    "")  # if a blank result found, ie no port
      printf '\n\033[33m Warning: %s_PORT not found in .env \033[0m\n' "$app" >&2
    ;;
    *) # Any other case, therefore something is there
      open_url "http://localhost:$port"
    ;;
  esac
done

print_next_steps

