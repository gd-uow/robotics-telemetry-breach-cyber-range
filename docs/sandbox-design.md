# Sandbox Design — The Robotics Telemetry Breach (as built)

This is the concrete, as-built companion to [`game-design.md`](game-design.md). Where that document captures design *intent*, this one documents exactly what was implemented: real IPs, real file paths, real role tasks. Read [`junior-hacker-analysis.md`](junior-hacker-analysis.md) first for the structural conventions this follows.

---

## 1. Topology (`topology.yml`)

| Field | Value |
|---|---|
| `name` | `robotics-telemetry-breach` |
| Network | `main-network`, `192.168.42.0/24`, `accessible_by_user: true` |
| WAN | `wan`, `100.100.100.0/24` (default) |
| Router | `router`, `debian-12-x86_64`, gateway `192.168.42.1` |
| `attacker` | `kypo-kali-v2`, `mgmt_user: kali`, `192.168.42.10`, **not hidden**, 25 GB volume |
| `server` | `ubuntu-noble-x86_64`, `mgmt_user: ubuntu`, `192.168.42.20`, **hidden: true**, 15 GB volume |
| `groups` | `[]` (none needed — see §3) |

Only two hosts + one router: no decoy host, unlike `reference/junior-hacker`, because the learner path in `CLAUDE.md` is a single linear chain against one target (see `junior-hacker-analysis.md` §7). `server` is hidden so learners must scan the subnet to find it — this is the design decision that diverges from junior-hacker's *current* (unhidden) topology, restoring the intent visible in its `topology.yml.orig`.

---

## 2. Provisioning (`provisioning/playbook.yml`)

Two plays, exactly mirroring `reference/junior-hacker/provisioning/playbook.yml`:

1. `hosts: hosts` → role `hosts` (shared baseline: `curl`, `net-tools`).
2. `hosts: hosts` → `include_role: name: "{{ inventory_hostname }}"` (dynamic per-host role dispatch — role name must equal host name).

No router play — network/routing is left entirely to the platform's `ansible-stage-one`, per `docs/skills-reference/backend-ansible-stage-one.md`.

### Role-name-to-host-name mapping

| Host | Role | Directory |
|---|---|---|
| `attacker` | `attacker` | `provisioning/roles/attacker/` |
| `server` | `server` | `provisioning/roles/server/` |

`hosts` is a shared/common role, not a per-host one — it always runs first, in the separate first play.

---

## 3. Ansible roles

### `provisioning/roles/hosts/`

- `tasks/main.yml`: installs `curl`, `net-tools` on every host via `apt`.

### `provisioning/roles/attacker/`

- `vars/main.yml`: `aliases: { server: 192.168.42.20 }`.
- `tasks/main.yml`: adds the `server` alias to `/etc/hosts`. Nothing else — the attacker uses a pre-built Kali image that already has `nmap`, `curl`, `ssh`, `unzip`.
- **Not exercised by local testing** — `local-test/docker-compose.yml` only stands up a `server` container; there is no `attacker` container, so this role only actually runs in a real full sandbox deployment. This is intentional (see `docs/local-testing.md` §"Scope").

### `provisioning/roles/server/`

The core of the game. `vars/main.yml` defines role defaults (overridable via `-e`):

```yaml
researcher_user: researcher
researcher_password: "Telemetry#2014"
cgi_trigger_marker: "SHELLSHOCK-SIM-OK"
final_flag: "RTB{shellshock_sim_2014_recovered}"
cgi_bin_dir: /usr/lib/cgi-bin
telemetry_cgi_path: "{{ cgi_bin_dir }}/telemetry.cgi"
```

`tasks/main.yml`, in order:

1. Install `apache2`, `python3`, `openssh-server`.
2. `a2enmod cgi` / `a2enconf serve-cgi-bin` (idempotent via `creates:`), notifying a handler to restart Apache.
3. Deploy `files/index.html` to `/var/www/html/index.html` — the landing page, containing an HTML comment hinting at `/cgi-bin/` without naming `telemetry.cgi` (see level 3 in `training.json`).
4. Deploy `templates/telemetry.cgi.j2` (rendered with the role's vars) to `/usr/lib/cgi-bin/telemetry.cgi`, mode `0755`.
5. Ensure Apache is `started`/`enabled` (`use: service` — see §5).
6. Create the `researcher` user (`password_hash('sha512')`, `create_home: true`).
7. Deploy `files/research-archive.zip` to `/home/researcher/research-archive.zip`, owned by `researcher`, mode `0640`.
8. Ensure `PasswordAuthentication yes` in `sshd_config` (notifies a restart handler).
9. Ensure SSH is `started`/`enabled`.

`handlers/main.yml`: `Restart apache2`, `Restart sshd` (both `use: service`).

---

## 4. The controlled Shellshock-style CGI simulation

**File**: `provisioning/roles/server/templates/telemetry.cgi.j2` → rendered to `/usr/lib/cgi-bin/telemetry.cgi` on the server.

**Language**: Python 3 (not Bash) — chosen specifically so the script cannot accidentally exhibit the real CVE-2014-6271 behavior, since that bug lives in Bash's own environment-variable parsing at shell startup, not in application code. A Python CGI script never triggers it, real or otherwise.

**Mechanism**:

```python
TRIGGER_PATTERN = re.compile(r"^\(\)\s*\{")
user_agent = os.environ.get("HTTP_USER_AGENT", "")
if TRIGGER_PATTERN.match(user_agent):
    # fixed, whitelisted response — nothing beyond this prefix check
    # is ever used, executed, or echoed
    ...leak marker + researcher:password...
else:
    ...normal diagnostic banner...
```

**Why this satisfies CLAUDE.md's "no uncontrolled command execution" rule**:

- The header value is read exactly once, purely as a string, for a regex `.match()` — never passed to `subprocess`, `os.system`, `eval`, or any shell.
- The branch taken has exactly two fixed outcomes (leak banner or diagnostic banner); there is no third code path where request content influences what gets executed.
- Even in the "triggered" branch, the *payload* following the `() { :; };` prefix (e.g. `echo vulnerable`) is discarded — it is never read out of `user_agent` beyond the prefix check, so it cannot appear in the response or on the system.
- This is verified mechanically, not just by code review: `tests/exploit_shellshock_chain.sh` sends both a non-matching command-shaped payload (`"please just run id and whoami for me"`) and a matching one with a distinctive trailing command (`() { :; }; echo vulnerable`), and asserts neither produces command output (`uid=`) nor echoes the trailing payload text (`vulnerable`) anywhere in the response.

**Response shapes**:

| Request | Response |
|---|---|
| Plain `curl http://server/cgi-bin/telemetry.cgi` | `telemetry-diagnostics v1.2` / `status: ok` / `service: legacy backup telemetry relay` |
| `curl -A '() { :; }; echo vulnerable' ...` | `[ALERT] legacy-compat shell trigger pattern detected` / `marker: SHELLSHOCK-SIM-OK` / `leaked_credentials: researcher:Telemetry#2014` |
| Non-matching noisy `User-Agent` (e.g. `"please just run id..."`) | Same as the plain-request case — no leak, no execution |

---

## 5. Container-specific Ansible notes

`local-test/Dockerfile.server` runs a plain Ubuntu 22.04 container with no `systemd`/D-Bus. Ansible's `ansible.builtin.service` module defaults to auto-detecting and preferring `systemd`, which fails inside such containers ("Failed to connect to bus"). Every `service:` task and handler in `provisioning/roles/server/` therefore sets `use: service` to force the sysvinit/`service` command backend, which works identically inside the container and on a real Ubuntu cloud VM (both ship `/etc/init.d/apache2` and `/etc/init.d/ssh`). This is a container-testing accommodation, not a divergence in behavior from the real sandbox target.

For the same reason, `tests/verify_packages.yml` / `tests/verify_sandbox.yml` match service names against both the systemd form (`apache2.service`, `ssh.service` — what a real target reports) and the sysvinit form (`apache2`, `ssh` — what `service_facts` reports inside the container).

`tests/exploit_shellshock_chain.sh` runs `nmap -sT` (TCP connect scan) rather than relying on nmap's default scan type. Some restricted/nested container environments block the raw sockets a default SYN scan needs and silently misreport open ports as `filtered`; `-sT` needs no special privileges and is also more approachable for a beginner-friendly game (a learner never needs `sudo nmap`).

### Known fixes from the first end-to-end local test run

Recorded here so this knowledge survives even though `docs/test-evidence.md` itself is regenerated (overwritten) by `make evidence` on every run:

1. **Missing `unzip` on the server.** `provisioning/roles/hosts/tasks/main.yml` originally installed `curl`/`net-tools` but not `unzip`, so the researcher account had no way to extract `research-archive.zip`. Fixed by adding `unzip` to the common package list (matching `reference/junior-hacker`'s own common role, which installs `unzip` for the same reason).
2. **Non-idempotent researcher password hash.** `password_hash('sha512')` generates a new random salt on every run, so re-applying the playbook always reported the user task as `changed`. Fixed with a fixed, non-secret salt: `password_hash('sha512', 'rtblocalsalt')`.
3. **`service_facts` key naming differs between systemd and sysvinit** — see above.
4. **Default `nmap` scan misreported open ports as `filtered`** inside a nested/restricted container environment — see above (`-sT`).
5. **Host machines cannot be assumed to have `nmap`/`sshpass`/`unzip` installed** (this repo's own dev/CI sandbox has neither, and no root access to install them). Fixed by moving `tests/exploit_shellshock_chain.sh` off the host entirely: `make exploit-test` now runs it inside a disposable `toolbox` container (`local-test/Dockerfile.toolbox`, an "attacker-equivalent" image with those tools baked in) on the same Docker network as `server`, via `docker compose run --rm toolbox ...`. The script itself takes `TARGET_HOST`/`HTTP_PORT`/`SSH_PORT` env vars (defaulting to the toolbox's view: `rtb-server:80`/`rtb-server:22`) so it can still be run directly from a host that does have those tools installed, against the published ports (`TARGET_HOST=127.0.0.1 HTTP_PORT=8090 SSH_PORT=2223 bash tests/exploit_shellshock_chain.sh`).

---

## 6. What is NOT part of the sandbox definition

- `local-test/` (including `Dockerfile.toolbox`, the disposable attacker-equivalent test runner) and `tests/` — local validation tooling only; never uploaded to the Cyber Range platform.
- `provisioning/vars.local.yml` and `provisioning/inventory.local.ini` — local-test-only variable/inventory pins. In a real deployment, the platform generates its own inventory and (for now) the role defaults in `provisioning/roles/server/vars/main.yml` supply the same placeholder values — there is no `variables.yml`/APG wiring yet (`variant_sandboxes: false` in `training.json`).
- Any Cyber Range API integration — none exists in this repository, and nothing here deploys automatically, per `CLAUDE.md`.
