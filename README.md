<p align="center"><img src="docs/icon.svg" width="88" height="88" alt="bsup icon"></p>

<p align="center"><img src="docs/banner.svg" alt="bsup" width="100%"></p>

<p align="center"><img src="docs/badge-blood.svg" alt="Blood 0.0.28"> <img src="docs/badge-version.svg" alt="version 0.1.0"> <img src="docs/badge-license.svg" alt="MIT"> <img src="docs/badge-deps.svg" alt="pkg/toml"> <img src="docs/badge-tests.svg" alt="tests green"></p>

# bsup

**A systemd-shaped supervisor for agent units, written in Blood: TOML unit files, start/stop/restart, status, logs and a one-shot `monitor` pass that restarts dead units per policy.**

`bsup` keeps agent helper processes alive without systemd (this machine runs dinit): units live in `units/<name>.toml`, runtime state in `state/<name>.json`, output in `logs/<name>.log`. Spawning and signalling go through `/bin/sh` (nohup + `kill -0`/`kill -TERM`), the logic and state are Blood.

## Demo

<p align="center"><img src="docs/demo.svg" alt="bsup terminal demo" width="100%"></p>

<p align="center"><img src="docs/flow.svg" alt="bsup pipeline" width="100%"></p>

## Build and run

```sh
blood check .
blood test
blood build bsup.main -o target/bsup

bsup install NAME --cmd "..." [--restart always|on-failure|no] [--cwd DIR]
bsup start NAME | stop NAME | restart NAME
bsup status
bsup logs NAME [--lines N]
bsup list
bsup monitor
bsup help | --version
```

State dir: `--dir DIR` or `$BSUP_DIR` or `~/.local/share/bsup`.

```toml
# units/tick.toml (written by `bsup install`)
name = "tick"
cmd = "while true; do date >> tick.txt; sleep 1; done"
restart = "always"      # always | on-failure | no
cwd = "/tmp/work"
```

`restart` policy in `monitor`: `always` → start when down; `on-failure` → start only if the last state was `running` (it crashed); `no` → never auto-start. `stop` sets `status = stopped`, so even `always` units stay down until started again? No — `always` starts a stopped unit too (that is what `always` means); use `on-failure` or `no` to keep stopped units down.

### Real output

```sh
$ bsup install tick --restart always --cwd /tmp/work --cmd "while true; do echo tick >> tick.txt; sleep 1; done"
installed unit tick (restart always)

$ bsup start tick
started tick pid 24311

$ bsup status
UNIT	STATE	PID	RESTARTS	POLICY
tick	running	24311	0	always

$ bsup logs tick --lines 3
tick
tick
tick

$ kill -9 24311; bsup monitor
start tick (pid 24378, restarts 1, policy always)
monitor: 1 units, 1 started

$ bsup status
tick	running	24378	1	always

$ bsup stop tick
stopped tick
```

## How it works

```
bsup (one binary, pkg/toml)
  ├─ units/<name>.toml   name, cmd, restart, cwd          (toml.parse)
  ├─ state/<name>.json   UnitState { name, pid, status, restarts }  (@derive(std.Json))
  ├─ sh(script)          /bin/sh -c via std.sys.Process.run, captures stdout
  ├─ start_unit          nohup sh -c "<cmd>" >> logs/<name>.log 2>&1 & echo $!  -> pid
  ├─ is_alive(pid)       kill -0 PID
  ├─ stop_unit           kill -TERM PID, state stopped
  ├─ cmd_status          UNIT/STATE/PID/RESTARTS/POLICY table (running|dead|stopped)
  ├─ cmd_monitor         one pass over all units, restarts per policy, bumps restarts counter
  └─ logs / list / restart
```

## Limits and boundaries

- Not systemd: no cgroups, no resource limits, no socket activation, no dependencies between units, no readiness checks (a unit is "running" if its pid answers `kill -0`), no journald (plain append-only log files).
- `monitor` is one-shot: run it from cron/loop (`* * * * * bsup monitor`). There is no built-in daemon loop.
- Pids can be recycled by the OS; a restarted process with a stale pid file is not distinguished from the original.
- Unit commands run through `/bin/sh -c` with double-quote/backslash/backtick/`$` escaping; complex quoting inside `cmd` (nested quotes) needs care. Environment variables from the parent are inherited; there is no `Environment=` directive.
- `stop` sends SIGTERM and does not wait for the process to exit.
- 5 unit tests (`blood test`) + `scripts/smoke.sh` (install, start, status, logs, double-start error, kill → monitor restart with counter, stop, restart, policy `no`, errors).

## Provenance

Built for the Blood toolbox of this workspace: agents on this dinit machine need a small, inspectable supervisor for helper units (a ticker, a watcher, a bridge) — a systemd-shaped tool in Blood with plain files for state and logs.

## License

MIT — see [LICENSE](LICENSE).
