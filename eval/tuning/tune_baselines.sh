#!/usr/bin/env bash
# Tune Rajomon's admission parameters for the baselines of one experiment on the
# machines at hand, then write them into the experiment's policy_param.json.
#
#   eval/tuning/tune_baselines.sh <app> <experiment> [--saturation-rps N]
#       [--iterations N] [--k8s | --kind]
#
# Every policy of exp/<app>/in/<experiment>/policies that contains ac_rajomon
# gets its own study (Optuna TPE, see exp_runner/runner/optimizer.py). The Masa
# policy is not touched. The previous policy_param.json is kept next to the new
# one as policy_param.json.before_tuning.
set -euo pipefail

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(git -C "$script_dir" rev-parse --show-toplevel)"
cd "$repo_root"

app="${1:?app}"; experiment="${2:?experiment}"; shift 2
iterations=20; saturation=""; runner_flags=()
while [ $# -gt 0 ]; do
  case "$1" in
    --iterations) iterations="$2"; shift 2 ;;
    --saturation-rps) saturation="$2"; shift 2 ;;
    --k8s|--kind) runner_flags+=("$1"); shift ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
done

in_dir="exp/$app/in/$experiment"
[ -f "$in_dir/policies" ] || { echo "no $in_dir/policies" >&2; exit 2; }

# Default saturation: the middle load of the experiment's own sweep. The
# optimizer then tries 0.8x to 2.0x of it, so the sweep covers the range where
# admission control matters. Pass --saturation-rps when you know the highest
# load the deployment sustains without admission control.
if [ -z "$saturation" ]; then
  saturation="$(python3 -c 'import json,sys; r=sorted(json.load(open(sys.argv[1]))["Rps"]); print(r[len(r)//2])' "$in_dir/gen_config.json")"
  echo "saturation not given: using the middle load of the sweep, $saturation requests/s"
fi

tuned=()
while IFS= read -r policy; do
  policy="$(echo "$policy" | tr -d '[:space:]')"
  case ",$policy," in *,ac_rajomon,*) ;; *) continue ;; esac
  sched="$(echo "$policy" | tr ',' '\n' | grep '^sched_' | head -1)"
  [ -n "$sched" ] || { echo "policy without a sched_ feature: $policy" >&2; exit 2; }
  study="${experiment}_${sched}"
  warm=()
  # Start from the parameters the experiment ships for this policy, if any.
  if python3 - "$in_dir/policy_param.json" "$sched" "exp/$app/out/_opt_rajomon_${study}.warm.json" <<'P'
import json, sys, pathlib
src, sched, out = sys.argv[1:4]
try: r = json.load(open(src)).get("rajomon", {})
except FileNotFoundError: sys.exit(1)
r = r.get(sched, r if "latency_threshold_us" in r else None)
if not r: sys.exit(1)
pathlib.Path(out).parent.mkdir(parents=True, exist_ok=True); json.dump({"rajomon": r}, open(out, "w"))
P
  then warm=(--warm-start "exp/$app/out/_opt_rajomon_${study}.warm.json"); fi
  echo "== tuning $policy on $app/$experiment: $iterations trials around $saturation requests/s"
  uv run -m exp_runner optimize "$app" "$experiment" --policy "$policy" \
    --saturation-rps "$saturation" --iterations "$iterations" --study "$study" \
    "${warm[@]}" "${runner_flags[@]}"
  tuned+=("$sched")
done < "$in_dir/policies"

[ ${#tuned[@]} -gt 0 ] || { echo "no policy with ac_rajomon in $in_dir/policies"; exit 0; }

python3 - "$app" "$experiment" "${tuned[@]}" <<'P'
import json, shutil, sys, pathlib
app, exp, scheds = sys.argv[1], sys.argv[2], sys.argv[3:]
path = pathlib.Path(f"exp/{app}/in/{exp}/policy_param.json")
params = json.load(open(path)) if path.exists() else {}
if path.exists() and not pathlib.Path(str(path) + ".before_tuning").exists():
    shutil.copy2(path, str(path) + ".before_tuning")
old = params.get("rajomon", {})
# A flat section (one parameter set for every policy) becomes a section per scheduling policy.
new = {k: v for k, v in old.items() if k.startswith("sched_")}
for s in scheds:
    best = json.load(open(f"exp/{app}/out/_opt_rajomon_{exp}_{s}/best_params.json"))
    new[s] = best.get("rajomon", best)
params["rajomon"] = new
json.dump(params, open(path, "w"), indent=2); open(path, "a").write("\n")
print(f"wrote tuned Rajomon parameters for {', '.join(scheds)} to {path}")
P
