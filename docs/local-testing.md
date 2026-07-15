# Local Testing — The Robotics Telemetry Breach

How to run this game's **Required local test cycle** (per `CLAUDE.md`) entirely with local containers — no Cyber Range platform, no OpenStack, no public IPs, and nothing deployed automatically or integrated with the Cyber Range API.

None of this infrastructure is documented in `docs/skills-reference/` — that describes the platform, not local testing — so it's specific to this repository. See `docs/junior-hacker-analysis.md` §9.3 for why (junior-hacker's own local-testing story was Vagrant-based, which we intentionally replace with containers).

---

## Prerequisites

On the machine running `make test-local`:

- Docker + the `docker compose` plugin
- `ansible` / `ansible-playbook` (ansible-core is enough — no Galaxy collections required, see `provisioning/requirements.yml`)
- `curl`
- `nmap`
- `ssh` client
- `sshpass`
- `unzip`

Everything runs against `127.0.0.1` on non-default ports (`8090` for HTTP, `2223` for SSH), chosen to avoid clashing with anything else already running on your machine.

---

## Running the full cycle

```bash
make test-local
```

This runs, in order, and fails fast on the first failure:

1. **`syntax-check`** — `ansible-playbook provisioning/playbook.yml --syntax-check` against `provisioning/inventory.local.ini`.
2. **`up`** — builds and starts the local `server` container (`local-test/docker-compose.yml`, from `local-test/Dockerfile.server`).
3. **`wait-for-ssh`** — polls `localhost:2223` until the container's SSH is reachable.
4. **`apply`** — the real **Ansible local apply**: runs `provisioning/playbook.yml` against the container, with `provisioning/vars.local.yml` supplying the placeholder values (researcher password, flag, etc.) documented in `docs/game-design.md` §8.
5. **`verify-packages`** — **package validation**: `tests/verify_packages.yml` asserts Apache2, OpenSSH server, and Python 3 are installed and their services running.
6. **`verify-sandbox`** — **sandbox state validation**: `tests/verify_sandbox.yml` asserts `telemetry.cgi` is deployed and executable, the `researcher` user and `research-archive.zip` exist correctly, and the landing page is present with its `/cgi-bin/` hint.
7. **`exploit-verify`** — **exploit-path verification**: `tests/exploit_shellshock_chain.sh` walks the entire learner path end-to-end (scan → enumerate → trigger → recover creds → SSH → extract → flag) against the running container, using the same tools a learner would (`nmap`, `curl`, `ssh`, `unzip`). It also explicitly proves the "controlled" property of the Shellshock simulation — see below.

Tear down afterwards with:

```bash
make down
```

Individual steps can also be run on their own (`make syntax-check`, `make up`, `make apply`, etc.) while iterating.

---

## What the exploit-path verification actually checks

Beyond "does the intended chain work", `tests/exploit_shellshock_chain.sh` specifically asserts the safety property required by `CLAUDE.md` — that the CGI simulation never executes attacker-supplied commands:

- An **ordinary** request to `/cgi-bin/telemetry.cgi` must not leak the researcher credentials.
- A request whose `User-Agent` looks like a command but does **not** match the Shellshock trigger shape (e.g. `"please just run id and whoami for me"`) must produce no command output.
- A request that **does** match the trigger shape (`() { :; }; echo vulnerable`) must return the fixed leak marker/credentials, but must **not** echo back or otherwise execute the trailing payload (`echo vulnerable`) — proving the script only recognized the shape, and never ran anything.

If any of these controlled-behaviour checks fail, the script fails loudly — this is the line between "a training simulation" and "an actual vulnerability", and it's treated as a hard requirement, not a nice-to-have.

---

## Scope: what local testing does and doesn't cover

- Only the **`server`** host is provisioned and tested locally. The **`attacker`** host uses a pre-built Kali image in the real sandbox and its own role (`provisioning/roles/attacker/`) only adds a `/etc/hosts` alias — there is no `attacker` container in `local-test/docker-compose.yml`, and `exploit_shellshock_chain.sh` plays the attacker's role itself, running `nmap`/`curl`/`ssh`/`unzip` directly against the `server` container's published ports.
- The router and platform-managed networking (`ansible-stage-one`) are not simulated locally at all — `provisioning/playbook.yml` never touches them, so there's nothing to test.
- `provisioning/vars.local.yml` and `provisioning/inventory.local.ini` exist **only** for local testing and are never uploaded to the Cyber Range platform.

---

## Troubleshooting

**`wait-for-ssh` times out** — check `docker compose -f local-test/docker-compose.yml logs server`; make sure nothing else on your machine is already bound to ports `8090`/`2223`.

**`apply` fails with a `service` module / systemd error** — the container has no `systemd`; every `service:` task in `provisioning/roles/server/` sets `use: service` for this reason (see `docs/sandbox-design.md` §5). If you add new service tasks, do the same.

**`exploit-verify` fails on the `nmap` step** — confirm `nmap`/`sshpass`/`unzip` are actually installed on the machine running the script, not just inside the container (they're host-side prerequisites, listed above).

**Rebuilding after changing `telemetry.cgi.j2` or role files** — `make down && make test-local` (Ansible's `apply` step is idempotent, but a full rebuild is the simplest way to confirm changes from a clean container).
