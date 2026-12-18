#!/usr/bin/env bash
# Checks that this machine has what the experiment wrappers need, before a long run fails on it.
#   eval/preflight.sh            checks for a run with docker on one machine
#   eval/preflight.sh --k8s      also checks helm and kubectl
#   eval/preflight.sh --kind     also checks kind
# Prints one line per check and exits with 1 if a required one failed.
set -uo pipefail

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(git -C "$script_dir" rev-parse --show-toplevel)"
cd "$repo_root"

mode=docker
for arg in "$@"; do
    case "$arg" in
        --k8s) mode=k8s ;;
        --kind) mode=kind ;;
        -h | --help) sed -n '2,6p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "unknown option: $arg" >&2; exit 2 ;;
    esac
done

failed=0
ok() { echo "ok       $1"; }
bad() { echo "MISSING  $1"; echo "         $2"; failed=1; }
warn() { echo "warning  $1"; echo "         $2"; }
need() { if command -v "$1" > /dev/null 2>&1; then ok "$1"; else bad "$1" "$2"; fi; }

need uv "install from https://docs.astral.sh/uv/"
need docker "the runner builds one image per policy with docker buildx"
if command -v docker > /dev/null 2>&1; then
    if docker buildx version > /dev/null 2>&1; then ok "docker buildx"; else bad "docker buildx" "install the buildx plugin"; fi
    if docker info > /dev/null 2>&1; then ok "docker daemon reachable"; else bad "docker daemon" "start docker, or add this user to the docker group"; fi
fi

# synthbench validates its configuration with `cargo run` on the host, outside docker.
need cargo "synthbench experiments run cargo on the host; install rustup and put ~/.cargo/bin on PATH (also for nohup and cron)"
toolchain="$(sed -n 's/^channel *= *"\(.*\)"/\1/p' rust-toolchain.toml rust-toolchain 2> /dev/null | head -1)"
if [ -n "$toolchain" ] && command -v rustup > /dev/null 2>&1; then
    if rustup toolchain list | grep -q "^$toolchain"; then
        ok "rust toolchain $toolchain"
    else
        warn "rust toolchain $toolchain is not installed" "rustup fetches it on first use; this needs network access"
    fi
fi
need pkg-config "the host build of synthbench needs it (Debian/Ubuntu: apt install pkg-config)"
if command -v pkg-config > /dev/null 2>&1; then
    if pkg-config --exists openssl; then ok "OpenSSL headers"; else bad "OpenSSL headers" "the host build of synthbench links OpenSSL (Debian/Ubuntu: apt install libssl-dev)"; fi
fi

if [ "$mode" != docker ]; then
    need helm "runs with --k8s or --kind install one helm chart per policy"
    need kubectl "runs with --k8s or --kind read pod state and logs with kubectl"
    if command -v kubectl > /dev/null 2>&1; then
        if kubectl get nodes > /dev/null 2>&1; then ok "cluster reachable"; else bad "cluster" "kubectl cannot reach a cluster; check KUBECONFIG"; fi
    fi
fi
if [ "$mode" = kind ] || [ -n "${KIND_CLUSTER_NAME:-}" ]; then
    need kind "images are copied into the cluster with 'kind load docker-image' when KIND_CLUSTER_NAME is set"
fi

# Each policy build adds an image and build cache; a full pass over the experiments needs tens of GB.
min_gb="${MASA_MIN_FREE_GB:-60}"
docker_root="$(docker info --format '{{.DockerRootDir}}' 2> /dev/null || true)"
for dir in "$repo_root" "${docker_root:-}"; do
    [ -n "$dir" ] && [ -d "$dir" ] || continue
    free_gb=$(($(df -Pk "$dir" | awk 'NR == 2 { print $4 }') / 1024 / 1024))
    if [ "$free_gb" -ge "$min_gb" ]; then
        ok "$free_gb GB free at $dir"
    else
        warn "$free_gb GB free at $dir (below $min_gb GB)" "remove old images and build cache between experiments: docker image prune, docker buildx prune"
    fi
done

if [ "$failed" = 0 ]; then echo "preflight passed"; else echo "preflight failed"; fi
exit "$failed"
