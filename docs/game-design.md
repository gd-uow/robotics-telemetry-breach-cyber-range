# Game Design — The Robotics Telemetry Breach

Design document only. No sandbox, provisioning, or training files are created by this document. It follows the conventions identified in [`junior-hacker-analysis.md`](junior-hacker-analysis.md) and the constraints in `CLAUDE.md`.

---

## 1. Story

A university robotics lab keeps an old **telemetry backup server** around — it used to collect diagnostic data streamed off the lab's research robots, but nobody has touched it since the last PhD student who maintained it graduated. It's still plugged in, still reachable on the lab network, and still running a legacy **CGI diagnostics endpoint** that was never patched after the 2014 Shellshock disclosures.

The learner plays a security-minded student (or an auditor invited by the lab) asked to find out what's still exposed on the old box before it gets decommissioned. Scanning the network turns up a web server with an old-style CGI diagnostics page. That page turns out to be built on a shell that still parses crafted environment variables the way pre-patch Bash did in 2014 — a **controlled, training-safe simulation** of CVE-2014-6271 ("Shellshock"), not a real vulnerable Bash binary. Poking it the right way reveals that the diagnostics endpoint leaks operational secrets — specifically, the SSH credentials for the `researcher` account. From there, the learner logs in, finds a forgotten `research-archive.zip` in the researcher's home directory, extracts it, and recovers the final flag proving the breach.

**Disclaimer** (to be reused verbatim in the INFO_LEVEL, matching CLAUDE.md's safety framing): this game is for educational purposes only, targets a self-contained lab sandbox, and the CGI "vulnerability" is a deliberately controlled simulation — it does not execute arbitrary attacker-supplied commands.

---

## 2. Target audience

- Learners who have already done at least one introductory enumeration exercise (comparable to `st1-w3-enum-intro` or `Junior Hacker Training`) — i.e. they know `nmap`, basic HTTP inspection with `curl`, and how to `ssh`/`scp`.
- Suitable for an undergraduate-level "intro to web/CGI vulnerabilities" module: the CVE being simulated (Shellshock) is a well-known historical case study, so this game doubles as a concrete, hands-on illustration of *why* environment-variable-based CGI invocation was dangerous.
- No prior knowledge of Shellshock internals is assumed — the level content explains the vulnerability class before the learner needs to exploit it.
- Estimated total duration: ~35–45 minutes (similar order of magnitude to `Junior Hacker Training`'s 33 minutes, with more depth on fewer, denser steps).

---

## 3. Learning objectives

By the end of the game, the learner should be able to:

1. Scan a target and identify which of its open ports correspond to which services (HTTP, SSH).
2. Enumerate a web server manually (headers, root page, common paths) to locate a legacy CGI endpoint.
3. Explain, at a conceptual level, what made CVE-2014-6271 ("Shellshock") dangerous — that CGI scripts invoked through vulnerable Bash would execute attacker-supplied commands smuggled inside an HTTP header that Bash treated as an environment variable.
4. Construct an HTTP request carrying the classic Shellshock trigger pattern (`() { :; };` followed by a payload) in a header, and recognize a successful trigger from the server's response.
5. Recover credentials leaked through an exploited service, rather than guessing them outright.
6. Use recovered credentials to authenticate over SSH as a non-root, least-privilege account (`researcher`).
7. Navigate a remote filesystem to find and extract an archive, then locate a flag inside it.
8. Understand why "the vulnerability class still matters" even in a simulated/controlled form — legacy, unpatched CGI endpoints are a realistic finding in real audits.

---

## 4. Learner path

Directly from `CLAUDE.md`, used as the backbone for level design:

1. Scan the target.
2. Discover HTTP and SSH.
3. Enumerate the web server.
4. Find `/cgi-bin/telemetry.cgi`.
5. Test for Shellshock-style CGI behaviour.
6. Recover hidden SSH credentials.
7. SSH as `researcher`.
8. Find `research-archive.zip`.
9. Extract the archive.
10. Submit the final flag.

Steps 1–2 and 8–9 are naturally combined into single levels (see §5) without losing any individual skill check.

---

## 5. Level list

Following the gold-standard shape from `docs/skills-reference/starting-point-for-game-design.md` (INFO → ACCESS → TRAINING… → ASSESSMENT), which `Junior Hacker Training.json` itself omitted (see `junior-hacker-analysis.md` §10):

| order | title | level_type | learner-path step(s) | summary |
|---|---|---|---|---|
| 0 | Introduction | INFO_LEVEL | — | Story, disclaimer, ground rules |
| 1 | Get access | ACCESS_LEVEL | — | Passkey `start` to unlock the sandbox |
| 2 | Scan the lab network | TRAINING_LEVEL | 1–2 | Find the hidden target, identify open HTTP + SSH ports |
| 3 | Enumerate the web server | TRAINING_LEVEL | 3–4 | Inspect the site, discover `/cgi-bin/telemetry.cgi` |
| 4 | Trigger the diagnostics bug | TRAINING_LEVEL | 5 | Send the Shellshock-style trigger header, observe the controlled response |
| 5 | Recover the credentials | TRAINING_LEVEL | 6 | Read the leaked SSH password out of the CGI response |
| 6 | Log in as researcher | TRAINING_LEVEL | 7 | SSH in with recovered credentials |
| 7 | Find and open the archive | TRAINING_LEVEL | 8–9 | Locate `research-archive.zip`, extract it |
| 8 | Submit the final flag | TRAINING_LEVEL | 10 | Read and submit the flag from the extracted archive |
| 9 | Feedback | ASSESSMENT_LEVEL | — | QUESTIONNAIRE: difficulty, pacing, clarity, free text |

10 levels total, `order` 0–9, no gaps — matching the sequential-ordering rule in `training-linear.md`.

---

## 6. Expected commands (per level)

Mirrors the `expected_commands` / `reference_solution` mechanism documented in `training-levels.md` and used in `Junior Hacker Training.json`.

| Level | Expected commands |
|---|---|
| 2 — Scan the lab network | `nmap <subnet>/24`, `nmap -sV <target-ip>` |
| 3 — Enumerate the web server | `curl http://<target-ip>/`, `curl http://<target-ip>/cgi-bin/`, `curl -i http://<target-ip>/cgi-bin/telemetry.cgi`, optionally `gobuster dir -u http://<target-ip>/ -w <wordlist>` |
| 4 — Trigger the diagnostics bug | `curl -A "() { :; }; echo vulnerable" http://<target-ip>/cgi-bin/telemetry.cgi`, or the same payload via `-H "User-Agent: ..."` |
| 5 — Recover the credentials | Reading the response body from the level-4 request (no new command required — this level checks comprehension of the output, not a new tool) |
| 6 — Log in as researcher | `ssh researcher@<target-ip>` |
| 7 — Find and open the archive | `ls`, `find ~ -iname '*.zip'`, `unzip research-archive.zip` |
| 8 — Submit the final flag | `cat flag.txt` (or equivalent, inside the extracted archive directory) |

`commands_required: true` should be set only where a genuinely new tool/technique is being checked (levels 2, 3, 4, 6, 7); level 5 and 8 are read/comprehension steps.

---

## 7. Hints (per level)

Following the required hint object schema `{ "title", "content", "hint_penalty", "order" }` (plain strings are rejected by the platform — see `training-levels.md`).

**Level 2 — Scan the lab network**
1. *(order 0, low penalty)* "The target isn't listed anywhere in this level's text — you'll need to scan the lab's subnet to find it."
2. *(order 1)* "Use `nmap` against the whole subnet first, then scan the discovered host specifically to see which services are open."

**Level 3 — Enumerate the web server**
1. *(order 0)* "Start with the web server's root page — read the HTML source and any HTTP headers for clues."
2. *(order 1)* "Legacy diagnostic tools were often exposed under `/cgi-bin/` — try common filenames like `telemetry.cgi`, `diag.cgi`, or `status.cgi`."

**Level 4 — Trigger the diagnostics bug**
1. *(order 0)* "Shellshock-style payloads are recognized by a very specific prefix: a fake empty function definition, `() { :; };`, followed by whatever comes next."
2. *(order 1)* "This prefix is normally smuggled inside an HTTP header that ends up as an environment variable — the classic header used historically was `User-Agent`."
3. *(order 2)* "You don't need a complex payload — the diagnostics endpoint only checks whether the trigger *pattern* is present, not what specific command follows it."

**Level 5 — Recover the credentials**
1. *(order 0)* "Look carefully at the full response body from your last request, not just the HTTP status line."

**Level 6 — Log in as researcher**
1. *(order 0)* "You already have a username and a password — this is a normal `ssh user@host` login, nothing exotic."

**Level 7 — Find and open the archive**
1. *(order 0)* "Check the researcher's home directory first."
2. *(order 1)* "Once found, a standard `unzip` is all you need — no cracking required this time."

**Level 8 — Submit the final flag**
1. *(order 0)* "The flag is in a plain text file inside the extracted archive folder."

---

## 8. Placeholder answers

Per `CLAUDE.md` ("use placeholder passwords and flags"), all of the following are **placeholders** to be finalized (and possibly randomized via APG later) when the sandbox is implemented:

| Item | Placeholder value |
|---|---|
| ACCESS_LEVEL passkey | `start` |
| Target HTTP port | `80` |
| Target SSH port | `22` |
| CGI endpoint path | `/cgi-bin/telemetry.cgi` |
| Shellshock-style trigger pattern | `() { :; }; echo vulnerable` (sent via `User-Agent` header) |
| Recovered SSH username | `researcher` |
| Recovered SSH password | `Telemetry#2014` |
| Archive filename | `research-archive.zip` |
| Extracted flag file | `flag.txt` |
| Final flag | `RTB{shellshock_sim_2014_recovered}` |

These are static answers for the MVP (`variant_sandboxes: false`, matching `Junior Hacker Training.json`'s own MVP choice). A follow-up iteration could promote the final flag (and possibly the recovered password) to an APG `variables.yml` value with `answer_variable_name`, per `training-apg.md`, once the base game is validated.

---

## 9. Sandbox requirements

Per `docs/skills-reference/sandbox-topology.md` and the structural precedent in `reference/junior-hacker/topology.yml` (referenced only as a structural example — not edited or reused directly):

- **Hosts**:
  - `attacker` — Kali-based image, **not hidden**, user-accessible network. Pre-built image; no special provisioning beyond baseline tools already present on a Kali image (`curl`, `nmap`).
  - `server` — Ubuntu-based image, **hidden: true** (the learner must discover it by scanning, per learning objective 1 — unlike junior-hacker's current topology, which left all hosts visible; see `junior-hacker-analysis.md` §4). Runs the HTTP/CGI service and SSH.
- **Router**: one router (e.g. `debian-12-x86_64`), gateway for the single subnet, connected to WAN — no custom routing needed; handled automatically by the platform's `ansible-stage-one`.
- **Network**: single subnet (e.g. `192.168.40.0/24`), `accessible_by_user: true`, non-overlapping with WAN/management CIDRs.
- **No decoy host required** — unlike junior-hacker's `client` host, the learner path here is a single linear chain against one target, so a second "wrong" host would add discovery noise without matching CLAUDE.md's described path.
- **Volumes/flavors**: smallest flavors that comfortably run a lightweight web server + SSH (attacker slightly larger than server, consistent with junior-hacker's flavor split).

### Controlled Shellshock-style CGI mechanism (safety-critical design)

To satisfy CLAUDE.md's rule *"Do not create uncontrolled command execution"* while still teaching the real shape of CVE-2014-6271, `telemetry.cgi` must **not** be a genuinely vulnerable Bash CGI script. Instead:

- The CGI endpoint is implemented as a small script (Python or a guarded Bash wrapper) invoked by the web server (e.g. Apache `mod_cgi` or a minimal script-based CGI setup).
- It inspects the incoming `User-Agent` header (or a dedicated custom header) purely as a **string**, checking for the historically accurate Shellshock trigger prefix (regex along the lines of `^\(\)\s*\{`).
- **It never passes the header value to a shell for evaluation and never executes any attacker-supplied text.** If the trigger pattern is detected, the script performs exactly one fixed, whitelisted action: return a diagnostics-style response that includes the leaked `researcher` SSH credentials (simulating "the exploit leaked an internal secret"). If the pattern is not detected, it returns normal, boring diagnostic telemetry output (the "cover" behavior of an old but functioning tool).
- This means the learner experiences the authentic mechanics of *crafting and sending a Shellshock-style payload* and *recognizing a successful trigger from the response*, while the server side never interprets or runs anything the learner sends — fully satisfying the "controlled training simulation" requirement.

---

## 10. Ansible roles needed

Following the `provisioning/roles/<hostname>/` convention from `reference/junior-hacker/provisioning/` (role name == host name, common role first, then dynamic per-host include — see `junior-hacker-analysis.md` §5–6):

| Role | Applies to | Responsibilities |
|---|---|---|
| `hosts` (common) | all hosts | Baseline packages shared by every host (e.g. `curl`, `net-tools`) |
| `attacker` | `attacker` | Minimal — Kali image already carries required tools; add only story-specific touches if needed (e.g. `/etc/hosts` alias for the target, matching junior-hacker's pattern), nothing else |
| `server` | `server` | Install and configure a web server with CGI support; deploy `telemetry.cgi` (the controlled Shellshock-style script) under `/cgi-bin/`; create the `researcher` user with the placeholder password; enable SSH password auth for `researcher`; place `research-archive.zip` (containing `flag.txt` with the placeholder flag) in `researcher`'s home directory; ensure no unrelated services/ports are exposed |

No `client` role is needed (no decoy host). No Ansible Galaxy dependencies (`requirements.yml`) are anticipated — the game should remain fully self-contained per CLAUDE.md.

---

## 11. Local tests required

Per CLAUDE.md's **Required local test cycle**, run end-to-end via `make test-local`. As noted in `junior-hacker-analysis.md` §9.3, none of this exists in `docs/skills-reference/` (that documents the *platform*, not local testing) — this is test infrastructure to design for this repo specifically, replacing junior-hacker's Vagrant-based approach with **local containers**:

1. **Ansible syntax check** — `ansible-playbook provisioning/playbook.yml --syntax-check` against a local test inventory.
2. **Ansible local apply** — apply the playbook against local containers standing in for `attacker` and `server` (e.g. Docker Compose, two containers on a user-defined bridge network), since real OpenStack VMs and public IPs are out of scope per the safety rules.
3. **Package validation** — confirm the `server` container has the web server + CGI handler installed and running, SSH running, and the `researcher` user present.
4. **Sandbox state validation** — confirm `telemetry.cgi` is deployed at the correct path with correct permissions, `research-archive.zip` exists in `researcher`'s home directory with the expected contents, and no unintended services/files are present.
5. **Exploit-path verification** — an automated script that walks the full learner path against the local containers: scan → find the CGI endpoint → send the Shellshock-style trigger header → confirm the response contains the expected leaked credentials (and confirm a **non-triggering** request gets the normal/no-leak response) → SSH as `researcher` → find and extract `research-archive.zip` → confirm the flag file matches the expected placeholder. This step should also explicitly assert that a request carrying an arbitrary shell command *without* the CGI's own whitelisted leak action produces no side effects on the container — i.e. verifying the "controlled" property, not just the "solvable" property.
6. All of the above wired into a single `make test-local` target that runs steps 1–5 in order and fails fast on the first failure.

---

## 12. Open design questions for implementation phase

- Exact CIDR/IP allocation for `topology.yml` (must be chosen fresh, non-overlapping with any reused reference values).
- Choice of web server (Apache `mod_cgi` for authenticity vs. a minimal Python HTTP server with hand-rolled CGI dispatch for simplicity/testability in containers).
- Whether to add a second, non-triggering "normal" diagnostic parameter to `telemetry.cgi` so learners can see the tool's legitimate behavior before attempting the exploit (recommended, reinforces objective 8).
- Whether the final flag should be promoted to an APG variable in a later iteration.
