# The Robotics Telemetry Breach

A self-contained Cyber Range training game. A university robotics lab's forgotten telemetry backup server is still running a legacy CGI diagnostics endpoint that was never patched after the 2014 Shellshock disclosures (CVE-2014-6271). Learners enumerate the server, trigger a **controlled, safety-simulated** version of that vulnerability, recover SSH credentials, and extract a final research archive.

See [`docs/game-design.md`](docs/game-design.md) for the full design rationale and [`docs/sandbox-design.md`](docs/sandbox-design.md) for the as-built technical reference.

## Story

A university robotics lab keeps an old telemetry backup server around. It's still plugged in, still reachable on the lab network, and still running a legacy CGI diagnostics endpoint (`/cgi-bin/telemetry.cgi`) that predates the 2014 Shellshock disclosures. The learner scans the lab network, enumerates the web server, triggers the diagnostics bug, recovers leaked SSH credentials, logs in as `researcher`, and extracts `research-archive.zip` to reach the final flag.

**This game does not create or allow uncontrolled command execution.** The CGI script only recognizes the historical Shellshock trigger *shape* (`() { :; };`) in the `User-Agent` header as a string match; it never executes, evaluates, or echoes anything the learner sends. See §"Shellshock simulation" below.

## Game levels

| Order | Level | Type | Summary |
|---|---|---|---|
| 0 | Introduction | INFO_LEVEL | Story, disclaimer, safety notes |
| 1 | Get access | ACCESS_LEVEL | Submit passkey `start` |
| 2 | Scan the lab network | TRAINING_LEVEL | Discover the hidden server's IP |
| 3 | Enumerate the web server | TRAINING_LEVEL | Find `/cgi-bin/telemetry.cgi` |
| 4 | Trigger the diagnostics bug | TRAINING_LEVEL | Send the Shellshock-style trigger header |
| 5 | Recover the credentials | TRAINING_LEVEL | Send the one whitelisted command that leaks the SSH password |
| 6 | Log in as researcher | TRAINING_LEVEL | SSH in with the recovered credentials |
| 7 | Find and open the archive | TRAINING_LEVEL | Locate and extract `research-archive.zip` |
| 8 | Submit the final flag | TRAINING_LEVEL | Read the flag from the extracted archive |
| 9 | Feedback | ASSESSMENT_LEVEL | Questionnaire |

Full level content, hints, and placeholder answers: [`docs/game-design.md`](docs/game-design.md).

## Topology summary

| Host | Image | Flavor | Volume | IP | Hidden |
|---|---|---|---|---|---|
| `attacker` | `kypo-kali-v2` | `c2.r4gb.d25gb.swap` | 25 GB | `192.168.42.10` | No |
| `server` | `ubuntu-noble-x86_64` | `c1.r2gb.d15gb.swap` | 15 GB | `192.168.42.20` | **Yes** |
| `router` | `debian-12-x86_64` | `c1.r2gb.d10gb` | — | `192.168.42.1` | No |

Single subnet `main-network` (`192.168.42.0/24`); `server` is hidden so learners must scan to find it (see `topology.yml`).

## Services on the server

- **HTTP (80, Apache2)** — serves `index.html` (a maintenance-note hint pointing at `/cgi-bin/` without naming the script), `robots.txt` (a second, realistic hint disallowing `/cgi-bin/`), and the `/cgi-bin/telemetry.cgi` diagnostics simulation.
- **`telemetry.cgi`** — controlled Shellshock-style (CVE-2014-6271) simulation. See "Shellshock simulation" below.
- **`/opt/telemetry/.researcher-creds`** — the `researcher` account's leaked credentials, root/`www-data`-owned so it's only readable through the CGI simulation, not by browsing the filesystem after SSH login.
- **SSH (22)** — password auth enabled for the `researcher` account, whose credentials are only obtainable by triggering the CGI simulation with the right whitelisted command.
- **`/home/researcher/notes.txt`** — in-world flavor text left behind by the last maintainer; no secrets in it.
- **`research-archive.zip`** — built fresh from the `final_flag` variable and planted in `researcher`'s home directory, contains `flag.txt` with the final flag.

## Shellshock simulation

`telemetry.cgi` (deployed by `provisioning/roles/server`, from `templates/telemetry.cgi.j2`) is a small Python 3 script, **not** a real vulnerable Bash binary. It:

1. Reads the raw `User-Agent` header as a plain string (the same way any CGI script legitimately receives it as `HTTP_USER_AGENT`).
2. Checks whether it starts with the historically accurate Shellshock trigger shape: a fake, empty function definition, `() { :; };`. If not, it returns normal diagnostic output.
3. If it matches, it extracts the text that follows and compares it, as a plain string, against a small fixed whitelist of training commands: `whoami`, `id`, and `cat` on one specific, hardcoded credentials file path (`/opt/telemetry/.researcher-creds`). A match returns that one fixed, whitelisted action's output. Anything else — including the classic textbook payload `() { :; }; echo vulnerable` — gets a safe `[BLOCKED]` message.

It never passes the header to a shell, never executes or evaluates anything from it, and never echoes attacker-supplied payload text back — only the fixed marker and whitelisted output/blocked lines. `tests/exploit_shellshock_chain.sh` explicitly asserts this controlled property, including that non-whitelisted commands are blocked and each whitelisted command returns exactly its expected output (see `docs/sandbox-design.md`).

## Placeholder answers

See [`docs/game-design.md` §8](docs/game-design.md#8-placeholder-answers) for the authoritative table. All credentials and flags in this repo are placeholders per CLAUDE.md's safety rules.

## Local testing

This game is tested entirely with local containers — no Cyber Range API integration, no OpenStack, no public IPs, and nothing is deployed automatically. Run the full required local test cycle with:

```bash
make test-local
```

See [`docs/local-testing.md`](docs/local-testing.md) for prerequisites, what each step does, and troubleshooting. See [`docs/test-evidence.md`](docs/test-evidence.md) for the most recent recorded test run.

## Training definition

The training definition lives at [`training.json`](training.json) in this repository (kept alongside the sandbox definition for this game, rather than in a separate training-definitions directory — see `docs/junior-hacker-analysis.md` for the platform's usual separation). Load it manually into the Cyber Range platform, along with `topology.yml` and `provisioning/`, to create the sandbox and training definitions. **Nothing in this repository deploys automatically or talks to the Cyber Range API.**

## Repository layout

```
robotics-telemetry-breach/
├── README.md
├── CLAUDE.md
├── training.json
├── topology.yml
├── Makefile
├── provisioning/
│   ├── playbook.yml
│   ├── requirements.yml
│   ├── vars.local.yml            # local-test-only variable pins
│   ├── inventory.local.ini       # local-test-only inventory
│   └── roles/
│       ├── hosts/                # common baseline (all hosts)
│       ├── attacker/              # minimal — pre-built Kali image
│       └── server/                # web server, CGI simulation, researcher user, archive
├── local-test/
│   ├── Dockerfile.server
│   ├── Dockerfile.toolbox        # disposable attacker-equivalent test runner
│   ├── docker-compose.yml
│   └── evidence/                 # generated, gitignored — raw make test-local logs
├── tests/
│   ├── verify_packages.yml
│   ├── verify_sandbox.yml
│   └── exploit_shellshock_chain.sh
├── docs/
│   ├── junior-hacker-analysis.md
│   ├── game-design.md
│   ├── sandbox-design.md
│   ├── local-testing.md
│   ├── test-evidence.md
│   └── skills-reference/
└── reference/junior-hacker/       # structural reference only, not used at runtime
```

## License

Educational use only. Fictitious story and target environment; unauthorized use of the techniques demonstrated here against systems you do not own or are not explicitly authorized to test is illegal.
