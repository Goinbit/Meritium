#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT_DIR"

pass_count=0
fail_count=0
warn_count=0

pass() {
  pass_count=$((pass_count + 1))
  printf '[PASS] %s\n' "$1"
}

fail() {
  fail_count=$((fail_count + 1))
  printf '[FAIL] %s\n' "$1"
}

warn() {
  warn_count=$((warn_count + 1))
  printf '[WARN] %s\n' "$1"
}

TARGET_HOSTS="${TARGET_HOSTS:-}"
SSH_USER="${SSH_USER:-root}"
RUN_REMOTE_SMOKE="${RUN_REMOTE_SMOKE:-1}"
SOURCE_REPO_ROOT="${SOURCE_REPO_ROOT:-/root/Meritium}"
MIN_CPU_CORES="${MIN_CPU_CORES:-8}"
MIN_MEM_GB="${MIN_MEM_GB:-16}"
MIN_DISK_GB="${MIN_DISK_GB:-100}"

if ! command -v ssh >/dev/null 2>&1; then
  fail "ssh command is required"
  printf '\nSummary: PASS=%d FAIL=%d WARN=%d\n' "$pass_count" "$fail_count" "$warn_count"
  exit 1
fi

if [[ -z "$(printf '%s' "$TARGET_HOSTS" | xargs)" ]]; then
  fail "TARGET_HOSTS must be set explicitly; no default build host is safe after 47.239.143.161 expired"
  printf '\nSummary: PASS=%d FAIL=%d WARN=%d\n' "$pass_count" "$fail_count" "$warn_count"
  exit 1
fi

if [[ -n "${SSH_PASSWORD:-}" ]] && ! command -v sshpass >/dev/null 2>&1; then
  fail "SSH_PASSWORD is set but sshpass is missing"
  printf '\nSummary: PASS=%d FAIL=%d WARN=%d\n' "$pass_count" "$fail_count" "$warn_count"
  exit 1
fi

ssh_cmd() {
  local host="$1"
  shift
  if [[ -n "${SSH_PASSWORD:-}" ]]; then
    SSHPASS="${SSH_PASSWORD}" sshpass -e ssh \
      -o PreferredAuthentications=password \
      -o PubkeyAuthentication=no \
      -o StrictHostKeyChecking=no \
      "${SSH_USER}@${host}" "$@"
  else
    ssh "${SSH_USER}@${host}" "$@"
  fi
}

check_host() {
  local host="$1"
  local output

  if ! output="$(ssh_cmd "$host" "RUN_REMOTE_SMOKE=${RUN_REMOTE_SMOKE} SOURCE_REPO_ROOT=${SOURCE_REPO_ROOT} bash -s" <<'REMOTE'
set -euo pipefail

arch="$(uname -m)"
cpus="$(nproc)"
mem_gb="$(free -g | awk 'NR==2 {print $2}')"
disk_gb="$(df -BG / | awk 'NR==2 {gsub(/G/, "", $4); print $4}')"
docker_ver="$(docker --version 2>/dev/null || true)"
buildx_ver="$(docker buildx version 2>/dev/null || true)"

printf 'arch=%s\n' "$arch"
printf 'cpus=%s\n' "$cpus"
printf 'mem_gb=%s\n' "$mem_gb"
printf 'disk_gb=%s\n' "$disk_gb"
printf 'docker=%s\n' "${docker_ver:-missing}"
printf 'buildx=%s\n' "${buildx_ver:-missing}"

if [[ "${RUN_REMOTE_SMOKE:-1}" == "1" ]]; then
  tmpd="$(mktemp -d /tmp/meritium-buildx-smoke.XXXXXX)"
  trap 'rm -rf "$tmpd"' EXIT
  cat >"$tmpd/Dockerfile" <<'EOF'
FROM busybox:1.36.1
RUN echo "meritium-buildx-smoke" > /smoke.txt
CMD ["cat", "/smoke.txt"]
EOF
  tag="meritium-buildx-smoke:$(date +%s)"
  docker buildx build --platform linux/amd64 --load -t "$tag" "$tmpd" >/dev/null
  docker image rm "$tag" >/dev/null 2>&1 || true
  echo 'smoke=ok'
else
  echo 'smoke=skipped'
fi

if [[ -d "${SOURCE_REPO_ROOT:-/root/Meritium}" ]]; then
  echo "repo_root=${SOURCE_REPO_ROOT}"
  if [[ -f "${SOURCE_REPO_ROOT}/monad-fork/monad/third_party/blst/build/assembly.S" ]]; then
    echo "blst_assembly=ok"
  else
    echo "blst_assembly=missing"
  fi
else
  echo "repo_root=missing"
  echo "blst_assembly=unknown"
fi
REMOTE
)"; then
    fail "Host ${host} unreachable or preflight command failed"
    return
  fi

  local arch cpus mem_gb disk_gb docker buildx smoke blst_assembly repo_root
  arch="$(printf '%s\n' "$output" | awk -F= '/^arch=/{print $2}')"
  cpus="$(printf '%s\n' "$output" | awk -F= '/^cpus=/{print $2}')"
  mem_gb="$(printf '%s\n' "$output" | awk -F= '/^mem_gb=/{print $2}')"
  disk_gb="$(printf '%s\n' "$output" | awk -F= '/^disk_gb=/{print $2}')"
  docker="$(printf '%s\n' "$output" | awk -F= '/^docker=/{print $2}')"
  buildx="$(printf '%s\n' "$output" | awk -F= '/^buildx=/{print $2}')"
  smoke="$(printf '%s\n' "$output" | awk -F= '/^smoke=/{print $2}')"
  blst_assembly="$(printf '%s\n' "$output" | awk -F= '/^blst_assembly=/{print $2}')"
  repo_root="$(printf '%s\n' "$output" | awk -F= '/^repo_root=/{print $2}')"

  if [[ "$arch" == "x86_64" || "$arch" == "amd64" ]]; then
    pass "Host ${host} arch is native amd64 (${arch})"
  else
    fail "Host ${host} arch is ${arch} (not native amd64)"
  fi

  if [[ -n "$docker" && "$docker" != "missing" ]]; then
    pass "Host ${host} docker available"
  else
    fail "Host ${host} docker missing"
  fi

  if [[ -n "$buildx" && "$buildx" != "missing" ]]; then
    pass "Host ${host} buildx available"
  else
    fail "Host ${host} buildx missing"
  fi

  if [[ "${cpus:-0}" -ge "$MIN_CPU_CORES" ]]; then
    pass "Host ${host} CPU cores ${cpus} >= ${MIN_CPU_CORES}"
  else
    warn "Host ${host} CPU cores ${cpus} < ${MIN_CPU_CORES}"
  fi

  if [[ "${mem_gb:-0}" -ge "$MIN_MEM_GB" ]]; then
    pass "Host ${host} memory ${mem_gb}GiB >= ${MIN_MEM_GB}GiB"
  else
    warn "Host ${host} memory ${mem_gb}GiB < ${MIN_MEM_GB}GiB"
  fi

  if [[ "${disk_gb:-0}" -ge "$MIN_DISK_GB" ]]; then
    pass "Host ${host} free disk ${disk_gb}GiB >= ${MIN_DISK_GB}GiB"
  else
    warn "Host ${host} free disk ${disk_gb}GiB < ${MIN_DISK_GB}GiB"
  fi

  if [[ "$smoke" == "ok" ]]; then
    pass "Host ${host} buildx linux/amd64 smoke build passed"
  elif [[ "$smoke" == "skipped" ]]; then
    warn "Host ${host} smoke build skipped (RUN_REMOTE_SMOKE=0)"
  else
    fail "Host ${host} smoke build failed"
  fi

  if [[ "$repo_root" == "missing" ]]; then
    warn "Host ${host} SOURCE_REPO_ROOT not found (${SOURCE_REPO_ROOT})"
  elif [[ "$blst_assembly" == "ok" ]]; then
    pass "Host ${host} has blst assembly source (third_party/blst/build/assembly.S)"
  elif [[ "$blst_assembly" == "missing" ]]; then
    fail "Host ${host} missing blst assembly source under ${repo_root}"
  else
    warn "Host ${host} blst assembly check unknown"
  fi
}

IFS=',' read -r -a hosts <<<"$TARGET_HOSTS"
for host in "${hosts[@]}"; do
  host="$(echo "$host" | xargs)"
  [[ -z "$host" ]] && continue
  check_host "$host"
done

printf '\nSummary: PASS=%d FAIL=%d WARN=%d\n' "$pass_count" "$fail_count" "$warn_count"
if [[ "$fail_count" -ne 0 ]]; then
  exit 1
fi
