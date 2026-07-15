SHELL := /bin/bash

COMPOSE   := docker compose -f local-test/docker-compose.yml
INVENTORY := provisioning/inventory.local.ini
VARS      := provisioning/vars.local.yml
SSH_PORT  := 2223

.PHONY: test-local syntax-check up wait-for-ssh apply verify-packages verify-sandbox exploit-verify down clean

## Full required local test cycle (CLAUDE.md): syntax check, local apply,
## package validation, sandbox state validation, exploit-path verification.
test-local: syntax-check up wait-for-ssh apply verify-packages verify-sandbox exploit-verify
	@echo ""
	@echo "make test-local: all steps passed."

## Ansible syntax check.
syntax-check:
	@echo "== Ansible syntax check =="
	ansible-playbook provisioning/playbook.yml -i $(INVENTORY) --syntax-check

## Start the local container standing in for the "server" host.
up:
	@echo "== Building and starting local test container(s) =="
	$(COMPOSE) up -d --build

## Wait for the local container's SSH to come up before provisioning it.
wait-for-ssh:
	@echo "== Waiting for local server SSH on localhost:$(SSH_PORT) =="
	@for i in $$(seq 1 30); do \
		(exec 3<>/dev/tcp/127.0.0.1/$(SSH_PORT)) 2>/dev/null && exit 0; \
		sleep 2; \
	done; \
	echo "Timed out waiting for SSH on localhost:$(SSH_PORT)"; exit 1

## Ansible local apply: run the real provisioning playbook against the container.
apply:
	@echo "== Ansible local apply =="
	ansible-playbook provisioning/playbook.yml -i $(INVENTORY) -e @$(VARS)

## Package validation: packages/services expected by the playbook exist and run.
verify-packages:
	@echo "== Package validation =="
	ansible-playbook tests/verify_packages.yml -i $(INVENTORY) -e @$(VARS)

## Sandbox state validation: planted content, users, and files match the design.
verify-sandbox:
	@echo "== Sandbox state validation =="
	ansible-playbook tests/verify_sandbox.yml -i $(INVENTORY) -e @$(VARS)

## Exploit-path verification: walk the full learner chain end-to-end and
## confirm the Shellshock-style behaviour is a controlled simulation.
exploit-verify:
	@echo "== Exploit-path verification =="
	bash tests/exploit_shellshock_chain.sh

## Tear down the local test container(s).
down:
	$(COMPOSE) down -v

## Alias for down.
clean: down
	@echo "Local test environment removed."
