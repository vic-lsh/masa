# Tuning the baselines on your own machines

The Rajomon parameters in `exp/<app>/in/<experiment>/policy_param.json` were tuned on the machines of the paper.
Rajomon's price thresholds and token rates depend on the service times and capacity of the deployment, so on other
machines the two baselines (`sched_fifo,ac_rajomon` and `sched_tailclipper,ac_rajomon`) can reject almost every
request. Tune them again before comparing Masa with them:

```bash
eval/tuning/tune_baselines.sh tracebench deep_sequential_graph --k8s
eval/fixed_capacity/deep_sequential_graph/run.sh --k8s --plot
```

What the script does, for every policy of the experiment that contains `ac_rajomon`:

1. runs `exp_runner optimize` (Optuna TPE; objective: goodput summed over the sweep minus 10 x the worst excess of
   p99 over the SLO) in its own study folder `exp/<app>/out/_opt_rajomon_<experiment>_<sched>/`;
2. starts from Rajomon's defaults and, when the experiment already ships parameters for that policy, from those;
3. writes the best parameters into `policy_param.json` under `rajomon.<sched>` and keeps the previous file as
   `policy_param.json.before_tuning`.

## How much tuning

| Option | Default | Meaning |
|---|---|---|
| `--iterations` | 20 | trials per policy. Each trial deploys the app once and runs five loads (0.8x, 1.0x, 1.2x, 1.5x, 2.0x of the saturation load) for 15 s warm-up + 30 s each: about 4 minutes of load plus the time to deploy |
| `--saturation-rps` | middle load of the experiment's sweep | highest load the deployment sustains without admission control. Give it when you know it; a value far too low or too high leaves the sweep outside the range where admission control matters |
| `--k8s`, `--kind` | docker on one machine | where the trials run; use the same as for the experiment itself |

Twenty trials per policy is a starting level, not a guarantee: the search has six parameters and the first two
trials are fixed starting points. Read
`optimization_log.csv` in the study folder; if the best trial is one of the last three, run the script again with more
iterations (a study continues where it stopped).

One trial measures each load once for 30 s, and the result of a Rajomon baseline varies between repeats: on a
cluster of four small machines the same parameter set scored 457 in one study and 338 in another. Treat trials
whose objectives are close as equal, and run the experiment itself a few times before reading a small difference
between the tuned baselines and Masa.

Fairness: Masa's own parameters (`pred`) are not changed by this script. `exp_runner optimize-pred` tunes them with
the same kind of search; report which of the two were tuned on your machines.
