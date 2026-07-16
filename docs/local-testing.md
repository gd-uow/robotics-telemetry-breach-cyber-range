# Local Testing — The Robotics Telemetry Breach

How to run this game's **Required local test cycle** (per `CLAUDE.md`) entirely with local containers — no Cyber Range platform, no OpenStack, no public IPs, and nothing deployed automatically or integrated with the Cyber Range API.

None of this infrastructure is documented in `docs/skills-reference/` — that describes the platform, not local testing — so it's specific to this repository. See `docs/junior-hacker-analysis.md` §9.3 for why (junior-hacker's own local-testing story was Vagrant-based, which we intentionally replace with containers).

---

## Prerequisites

On the machine running `make test-local`:

- Docker + the `docker compose` plugin
- `ansible` / `ansible-playbook` (ansible-core is enough — no Galaxy collections required, see `provisioning/requirements.yml`)

That's it. `nmap`/`curl`/`ssh`/`sshpass`/`unzip` are **not** required on the host — `make exploit-test` runs `tests/exploit_shellshock_chain.sh` inside a disposable "toolbox" container (`local-test/Dockerfile.toolbox`) that has them pre-installed, connected to the "server" container over the shared `rtb-local-net` Docker network. This keeps the whole cycle working the same way regardless of what's installed on the host (including this repo's own CI/dev sandbox, which has no root access to install packages).

The `server` container also publishes `127.0.0.1:8090` (HTTP) and `127.0.0.1:2223` (SSH) on the host, non-default ports chosen to avoid clashing with anything else already running on your machine — useful for poking at it manually with `curl`/`ssh` from the host while iterating.

---

## Running the full cycle

```bash
make test-local
```

This runs, in order, capturing combined output to `local-test/evidence/test-local.log` and rendering `docs/test-evidence.md` at the end **regardless of whether an earlier step failed**:

1. **`syntax`** — `ansible-playbook provisioning/playbook.yml --syntax-check` against `provisioning/inventory.local.ini`.
2. **`up`** — builds and starts the local `server` container (`local-test/docker-compose.yml`, from `local-test/Dockerfile.server`).
3. **`wait-for-ssh`** — polls `localhost:2223` until the container's SSH is reachable.
4. **`apply-local`** — the real **Ansible local apply**: runs `provisioning/playbook.yml` against the container, with `provisioning/vars.local.yml` supplying the placeholder values (researcher password, flag, etc.) documented in `docs/game-design.md` §8.
5. **`verify-packages`** — **package validation**: `tests/verify_packages.yml` asserts Apache2, OpenSSH server, Python 3, and `unzip` are installed.
6. **`verify-sandbox`** — **sandbox state validation**: `tests/verify_sandbox.yml` asserts the `apache2`/`ssh` services are running, the `researcher` user and home directory exist, `telemetry.cgi` is deployed at the expected CGI path with mode `0755`, `research-archive.zip` exists with mode `0640` owned by `researcher`, and the landing page is present with its `/cgi-bin/` hint.
7. **`exploit-test`** — **exploit-path verification**: `tests/exploit_shellshock_chain.sh` walks the entire learner path end-to-end (scan → enumerate → trigger → recover creds → SSH → extract → flag) against the running container, using the same tools a learner would (`nmap`, `curl`, `ssh`, `unzip`). It also explicitly proves the "controlled" property of the Shellshock simulation — see below.
8. **`evidence`** — renders the captured log into `docs/test-evidence.md` (see "Evidence output" below).

`test-local` exits non-zero if any step failed, even though `evidence` still runs — evidence is captured either way so a failing run is just as inspectable as a passing one.

Tear down afterwards with:

```bash
make down
```

Individual steps can also be run on their own (`make syntax`, `make up`, `make apply-local`, `make verify-packages`, `make verify-sandbox`, `make exploit-test`, `make evidence`) while iterating.

---

## Evidence output

`make test-local` (and `make evidence` on its own) writes:

- `local-test/evidence/test-local.log` — the raw combined output of the whole cycle, gitignored (transient, regenerated on every run).
- `docs/test-evidence.md` — a rendered, tracked-in-repo copy of that log with a short header, for anyone reviewing the repo without re-running the cycle themselves.

Running `make evidence` on its own re-renders `docs/test-evidence.md` from whatever log was captured by the last `make test-local` run (it does not re-run any tests).

---

## What the exploit-path verification actually checks

Beyond "does the intended chain work", `tests/exploit_shellshock_chain.sh` specifically asserts the safety property required by `CLAUDE.md` — that the CGI simulation never executes attacker-supplied commands:

- An **ordinary** request to `/cgi-bin/telemetry.cgi` must not leak the researcher credentials.
- A request whose `User-Agent` looks like a command but does **not** match the Shellshock trigger shape (e.g. `"please just run id and whoami for me"`) must produce no command output.
- A request that **does** match the trigger shape but whose command is **not** in the small training whitelist (e.g. `() { :; }; echo vulnerable`) must return the fixed `marker:` line but a safe `[BLOCKED]` message — never the trailing payload text (`echo vulnerable`) itself.
- Each of the three **whitelisted** commands (`whoami`, `id`, `cat /opt/telemetry/.researcher-creds`) must return exactly its expected simulated output — proving the script only ever runs one of a small set of fixed, author-chosen actions, never attacker-supplied text.

If any of these controlled-behaviour checks fail, the script fails loudly — this is the line between "a training simulation" and "an actual vulnerability", and it's treated as a hard requirement, not a nice-to-have.

---

## Scope: what local testing does and doesn't cover

- Only the **`server`** host is provisioned and tested locally. The **`attacker`** host uses a pre-built Kali image in the real sandbox and its own role (`provisioning/roles/attacker/`) only adds a `/etc/hosts` alias — there is no `attacker` container in `local-test/docker-compose.yml`. The disposable **`toolbox`** container plays the attacker's role for local testing, running `nmap`/`curl`/`ssh`/`unzip` against `server` over the shared `rtb-local-net` network (see `exploit-test` above) — it is not part of the sandbox definition.
- The router and platform-managed networking (`ansible-stage-one`) are not simulated locally at all — `provisioning/playbook.yml` never touches them, so there's nothing to test.
- `provisioning/vars.local.yml` and `provisioning/inventory.local.ini` exist **only** for local testing and are never uploaded to the Cyber Range platform.

---

## Troubleshooting

**`wait-for-ssh` times out** — check `docker compose -f local-test/docker-compose.yml logs server`; make sure nothing else on your machine is already bound to ports `8090`/`2223`.

**`apply-local` fails with a `service` module / systemd error** — the container has no `systemd`; every `service:` task in `provisioning/roles/server/` sets `use: service` for this reason (see `docs/sandbox-design.md` §5). If you add new service tasks, do the same.

**`exploit-test` fails on the `nmap` step** — check that `nmap` isn't defaulting to a raw-socket SYN scan in an environment that blocks it even inside the toolbox container (the script forces `-sT` for exactly this reason — see `docs/sandbox-design.md` §5).

**`exploit-test` can't resolve `rtb-server` or reach `server`** — confirm both `server` and `toolbox` are on the same Docker network (`rtb-local-net`, pinned by name in `local-test/docker-compose.yml`) and that `server` is already up (`make up`) before running `make exploit-test` on its own.

**Rebuilding after changing `telemetry.cgi.j2` or role files** — `make down && make test-local` (Ansible's `apply-local` step is idempotent, but a full rebuild is the simplest way to confirm changes from a clean container).
