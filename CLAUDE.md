# CLAUDE.md

This repository contains a new Cyber Range game.

## Game title

The Robotics Telemetry Breach

## Goal

Create a self-contained Cyber Range training repo with:

- training.json
- topology.yml
- provisioning/playbook.yml
- Ansible roles
- local container testing
- package validation
- sandbox state validation
- exploit-path verification

## Story

A university robotics lab has an old telemetry backup server.

The server exposes a legacy CGI diagnostics endpoint.

The endpoint simulates a Shellshock-style vulnerability inspired by CVE-2014-6271.

The learner must enumerate the server, find the CGI endpoint, trigger the controlled vulnerability, recover SSH credentials, log in as researcher, and extract a final research archive.

## Learner path

1. Scan the target.
2. Discover HTTP and SSH.
3. Enumerate the web server.
4. Find /cgi-bin/telemetry.cgi.
5. Test for Shellshock-style CGI behaviour.
6. Recover hidden SSH credentials.
7. SSH as researcher.
8. Find research-archive.zip.
9. Extract the archive.
10. Submit the final flag.

## Safety rules

- Work only inside this repository.
- Do not target public IP addresses.
- Do not integrate with the Cyber Range API.
- Do not deploy automatically.
- Everything must be loaded manually into Cyber Range.
- Use placeholder passwords and flags.
- Keep the Shellshock feature as a controlled training simulation.
- Do not create uncontrolled command execution.

## Claude workflow

Before editing, read:

1. CLAUDE.md
2. docs/skills-reference/
3. reference/junior-hacker/training.json
4. reference/junior-hacker/topology.yml
5. reference/junior-hacker/provisioning/playbook.yml
6. reference/junior-hacker/provisioning/roles/

Then create a plan before changing files.

## Required local test cycle

Every sandbox feature must support:

- Ansible syntax check
- Ansible local apply
- package validation
- sandbox state validation
- exploit-path verification

The main test command should be:

```bash
make test-local
