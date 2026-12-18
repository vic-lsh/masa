# Evaluation experiments

Each leaf directory under `eval/` is a semantically named experiment containing:

- `README.md`: purpose, authoritative configuration, and usage notes.
- `run.sh`: a thin wrapper around the shared experiment runner.

Directories may be nested to group related experiments. Experiment and runner
configuration names should match by default, remain concise, and describe the
experiment rather than its location in a paper.

The configuration under `exp/<app>/in/<experiment>/` is the source of truth.
Wrappers accept and forward normal runner flags such as `--k8s`, `--kind`,
`--plot`, `--dry-run`, and `--rm-data`.

## Baselines on other machines

The shipped Rajomon parameters fit the machines of the paper. Before running an experiment that compares Masa with
the Rajomon baselines elsewhere, tune them with `eval/tuning/tune_baselines.sh <app> <experiment>` (see
[tuning/README.md](tuning/README.md)).

## Before a long run

`eval/preflight.sh` (add `--k8s` or `--kind` for those modes) checks the tools that the wrappers need on this
machine: uv, docker with buildx, cargo and the pinned toolchain, pkg-config and the OpenSSL headers (synthbench
validates its configuration with `cargo run` on the host), helm, kubectl and kind where they apply, and free disk
space. It prints one line per check and exits with 1 if a required one is missing.

## Settings that depend on the machine

- `MASA_HELM_TIMEOUT` (default `300s`): how long `helm upgrade --install --wait` may take. Raise it, for example to
  `900s`, when the pods of a large application such as socialnet do not become ready in time on small machines.
- The runner warns when the result file of a load point holds fewer than 10 requests. Such a file still yields a
  plot, but it usually means that the policy rejected nearly every request. For a Rajomon baseline, tune it (above).
- Each policy build leaves an image and build cache behind. Free space between experiments with
  `docker image prune` and `docker buildx prune`; `eval/preflight.sh` reports the free space.

## A cluster of several machines

With `--k8s` the runner installs the charts into whatever cluster `kubectl` points at. The images are built with
docker on the machine that runs the wrapper, so every node must get them. When `KIND_CLUSTER_NAME` is set, the
runner calls `kind load docker-image IMAGE --name $KIND_CLUSTER_NAME` after each build. On a cluster that is not kind
(k3s, kubeadm), put a small `kind` script first on `PATH` that answers this call by copying the image to every node,
for example `docker save IMAGE | ssh NODE k3s ctr -n k8s.io images import -`, or push the images to a registry that
all nodes can reach.
