# docker-cleanup

A CLI that reclaims disk space from **Docker Desktop** and **Podman** on macOS.

Built for the "I spin up a project, work on it for a week, and never open it
again" workflow: it assumes the local source files are the thing worth keeping
and that nothing inside the images or volumes needs to survive.

```
docker-cleanup                 # what is using space, and what a purge would free
docker-cleanup clean           # preview the purge (dry run)
docker-cleanup clean --yes     # do it
docker-cleanup orphans         # host-side caches and data from deleted machines
docker-cleanup reclaim --yes   # shrink the VM disk image on the host
docker-cleanup doctor          # where the space actually lives
```

## Install

```bash
./install.sh
```

Symlinks the script into `~/.local/bin` (no sudo). Or just run `./docker-cleanup`
in place — it's a single Python 3 file with no dependencies beyond the stdlib.

## What `clean` removes

By default (the "nuke it" profile you asked for):

| | |
|---|---|
| Stopped containers | all of them |
| Images | **all** unused images, not just dangling ones |
| Volumes | all unused volumes, named as well as anonymous (`--all`) |
| Networks | all unused |
| Build cache | everything, including the buildx cache |

**Dry run is the default.** Nothing is removed until you pass `--yes`.

Running containers are left alone, along with the images and volumes they
hold. The report tells you which ones and how much they're pinning. Pass
`--stop-running` to stop them first and sweep those too.

### Flags

| Flag | Effect |
|---|---|
| `-y`, `--yes` | actually remove things (otherwise dry run) |
| `--stop-running` | stop running containers first, then include their images/volumes |
| `--keep-volumes` | leave volumes alone (use when a volume holds a database you want) |
| `--keep-images` | only remove dangling images, not all unused ones |
| `--older-than DAYS` | only remove items untouched for N days |
| `--purge-orphans` | also sweep orphaned host-side data (see below) |
| `--keep-logs` | with `--purge-orphans`, leave Docker Desktop logs alone |
| `-v`, `--verbose` | list every orphaned path instead of a preview |
| `--engine docker\|podman\|all` | which engine to act on (default: every one that's live) |
| `--json` | machine-readable report, for scripting |

## Orphans

`system df` only sees inside the engine's own storage. A surprising amount of
space sits *outside* it — re-downloadable caches, logs, and directories for VMs
that no longer exist. `docker-cleanup orphans` finds and removes those; `clean
--purge-orphans` folds it into a normal run.

| Rule | What | When it applies |
|---|---|---|
| `podman-machine-cache` | compressed VM base images podman downloads for `machine init` | always |
| `podman-dead-machine-data` | `machine/{applehv,libkrun}` data and config | only when `podman machine list` is empty |
| `docker-scout-sbom` | Docker Scout's vulnerability-scan SBOM cache | always |
| `docker-desktop-logs` | Docker Desktop host and VM logs | always (skip with `--keep-logs`) |

Everything here is regenerated on demand. The cost of deleting it is a one-time
re-download or an empty log file, never lost work.

Rules deliberately overlap — the podman VM image cache lives *inside* the podman
machine directory — so nested paths are collapsed to their ancestor before
anything is measured or removed. Without that the totals double-count badly
(2.32 GB reported against 1.40 GB actually present, in testing here).

### How the deletion is kept safe

This is the sharpest thing the tool does, so it's fenced in:

- **Allowlist, not a denylist.** A path is only removable if it sits under one
  of four hardcoded roots (`ORPHAN_ROOTS`). There is no code path that deletes
  a path supplied by the caller.
- **Depth floor.** Anything less than three levels below `$HOME` is refused, so
  `~/`, `~/code`, and `~/.docker` can never be targets.
- **No symlink traversal.** Symlinks are refused outright, so a link planted in
  a cache directory can't be used to reach outside it.
- **Re-checked at delete time.** `_remove()` runs the same guard again rather
  than trusting the candidate list it was handed.
- **Dry run by default**, like everything else.

Notably out of scope and explicitly guarded against: `~/.docker/bin` (your CLI
plugins), `~/.docker/buildx` (builder state), and the VM disk itself.

## Two things about macOS that this tool exists to handle

**1. The engine lies about reclaimable space.**

`docker system df` reports a `RECLAIMABLE` column that is frequently wrong.
On a test run here it reported **64 B** while actually holding **83.84 MB** of
removable images and build cache. So this tool ignores that column and adds up
the per-item detail from `system df -v` itself. When a running container pins
shared layers, the estimate is deliberately conservative and says so.

**2. Pruning inside the VM does not shrink the file on your Mac.**

Docker Desktop stores everything in a single sparse disk image:

```
~/Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw
```

`ls -lh` will show this as tens of GB — that's the *apparent* size, a ceiling,
not usage. What matters is the allocated size, which is what `report` and
`doctor` show. Freeing blocks inside the VM doesn't hand them back to macOS
until the VM issues a TRIM, which happens on a clean engine restart. That's
what `reclaim` does, and it reports the actual before/after delta.

## Engines

Both engines are first-class; the tool detects whichever is live and drives it.
`doctor` also flags orphaned engine data — for example, a `~/.local/share/containers/podman`
directory still holding hundreds of MB when `podman machine list` is empty.

## Safety

- Dry run by default, everywhere. `clean` and `reclaim` both need `--yes`.
- Running containers are never stopped unless you ask with `--stop-running`.
- Every command it will run is printed before it runs, so a dry run doubles as
  a "show me the equivalent commands" mode.
- No `sudo`, and it never touches your source files — only engine-managed storage.
