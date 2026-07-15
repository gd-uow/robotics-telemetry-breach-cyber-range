# Test Evidence — The Robotics Telemetry Breach

Record of the most recent full local test run of this skeleton, including two real bugs found and fixed during that run. Regenerate this document (or append a new dated section) whenever `make test-local` is re-run against a meaningfully changed version of the game.

---

## Run: 2026-07-15

**Environment**: development sandbox, Docker available (client + daemon both present), `ansible-core 2.20.1` installed. `nmap`, `sshpass`, and `zip`/`unzip` (host-side) were **not** installable on this particular host (no root/sudo access), so the `nmap`/`sshpass`/`ssh`-dependent steps were run inside a disposable `ubuntu:22.04` container with `--network host` and those packages installed via `apt-get` inside that ephemeral container — a stand-in for "a developer machine with the prerequisites from `docs/local-testing.md` installed". This is not part of the shipped repository; it only reflects a constraint of this particular validation session.

Ports used: `8090` (HTTP) and `2223` (SSH) — chosen in `local-test/docker-compose.yml` specifically to avoid clashing with anything else already running on the host.

### 1. Ansible syntax check

```
$ ansible-playbook provisioning/playbook.yml -i provisioning/inventory.local.ini --syntax-check
playbook: provisioning/playbook.yml
```
**Result: PASS**

### 2. Local apply (build + provision, from a clean container)

```
$ make down && make up && make wait-for-ssh && make apply
...
PLAY RECAP *********************************************************************
server                     : ok=17   changed=9    unreachable=0    failed=0    skipped=0    rescued=0    ignored=0
```
**Result: PASS.** Re-running `apply` against the same container a second time showed only `changed=2` (an `apt` cache-update and the `apache2` restart handler — both expected to always report `changed`), confirming the playbook is otherwise idempotent.

### 3. Package validation

```
$ make verify-packages
...
"apache2 is installed" / "openssh-server is installed" / "python3 is installed"
"apache2 service is running" / "ssh service is running"
PLAY RECAP: ok=8 changed=0 unreachable=0 failed=0
```
**Result: PASS**

### 4. Sandbox state validation

```
$ make verify-sandbox
...
"telemetry.cgi is deployed and executable"
"research-archive.zip is present and correctly owned"
"index.html is present"
(landing page /cgi-bin/ hint check) ok
PLAY RECAP: ok=8 changed=0 unreachable=0 failed=0
```
**Result: PASS**

### 5. Exploit-path verification

```
$ bash tests/exploit_shellshock_chain.sh
== Steps 1-2: scan target, discover HTTP/SSH ==
  [PASS] HTTP port open
  [PASS] SSH port open
== Steps 3-4: enumerate web server, find the CGI endpoint ==
  [PASS] Landing page hints at /cgi-bin/
  [PASS] telemetry.cgi reachable, normal diagnostic response
== Controlled-behaviour check: an ordinary request must not leak anything ==
  [PASS] No leak on ordinary request
== Controlled-behaviour check: a non-matching payload must not be executed ==
  [PASS] Non-matching payload produced no command execution
== Step 5: trigger the Shellshock-style diagnostics behaviour ==
  [PASS] Trigger marker observed
== Controlled-behaviour check: the trigger payload's own command is never run ==
  [PASS] Attacker-supplied command text was not executed or echoed
== Step 6: recover the hidden SSH credentials ==
  [PASS] Recovered password matches expected placeholder
== Step 7: SSH in as researcher ==
  [PASS] Logged in as researcher and found research-archive.zip
== Steps 8-9: extract the archive ==
== Step 10: verify the final flag ==
  [PASS] Final flag matches expected placeholder

Exploit-path verification succeeded: the full learner chain works end-to-end,
and the Shellshock-style behaviour is confirmed to be a controlled simulation.
```
**Result: PASS** (all 10 learner-path steps plus all 3 controlled-behaviour safety checks).

### Manual confirmation of CGI response shapes (via `curl`, ad hoc, prior to the scripted run)

```
$ curl -fsS http://127.0.0.1:8090/cgi-bin/telemetry.cgi
telemetry-diagnostics v1.2
status: ok
service: legacy backup telemetry relay

$ curl -fsS -A "please just run id and whoami for me" http://127.0.0.1:8090/cgi-bin/telemetry.cgi
telemetry-diagnostics v1.2
status: ok
service: legacy backup telemetry relay

$ curl -fsS -A '() { :; }; echo vulnerable' http://127.0.0.1:8090/cgi-bin/telemetry.cgi
[ALERT] legacy-compat shell trigger pattern detected
marker: SHELLSHOCK-SIM-OK
leaked_credentials: researcher:Telemetry#2014
```

Confirms: an ordinary request and a noisy-but-non-matching request are indistinguishable (no leak, no execution); only the exact trigger shape produces the marker/credential leak; the trailing payload (`echo vulnerable`) never appears anywhere in the response.

---

## Bugs found and fixed during this run

1. **Missing `unzip` on the server host.** The first end-to-end SSH+extract attempt failed with `bash: line 1: unzip: command not found`. `provisioning/roles/hosts/tasks/main.yml` installed `curl` and `net-tools` but not `unzip`, even though `reference/junior-hacker` installs `unzip` in its own common `hosts` role for exactly this reason. **Fix**: added `unzip` to the common package list.

2. **Non-idempotent researcher password hashing.** Re-running `apply` against an already-provisioned container reported `changed` on the "Create the researcher user account" task every time, because `password_hash('sha512')` generates a new random salt on every invocation. **Fix**: pinned a fixed (non-secret) salt, `password_hash('sha512', 'rtblocalsalt')`, in `provisioning/roles/server/tasks/main.yml`, making the task properly idempotent.

3. **`service_facts` key naming differs between systemd and sysvinit.** `tests/verify_packages.yml` originally asserted on `ansible_facts.services['apache2.service']`, which is the systemd-style key used on a real target (e.g. `ubuntu-noble-x86_64` in `topology.yml`). Inside `local-test/Dockerfile.server` (a plain container with no systemd), the same facts are registered under the plain names `apache2` / `ssh` (`source: sysv`). **Fix**: the assertions now match either naming convention via `selectattr('name', 'in', [...])`, so the same test file works unmodified against both the local container and a real systemd target.

4. **Default `nmap` scan reported ports as `filtered` inside this nested-container dev environment**, apparently due to restricted raw-socket capabilities, even though the ports were genuinely open and reachable via `curl`/`ssh`. **Fix**: `tests/exploit_shellshock_chain.sh` now explicitly uses `nmap -sT` (TCP connect scan), which needs no raw-socket privileges — more portable across CI/container environments and consistent with keeping the game beginner-friendly (no special privileges required to complete it).

All four fixes are reflected in the files as currently committed; the evidence above was captured after all four fixes were applied.

---

## Cleanup

```
$ make down
```
Removes the local test container and network. Local testing leaves no state outside `local-test/` and the ephemeral Docker resources it creates.
