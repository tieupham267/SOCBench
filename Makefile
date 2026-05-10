# SOCBench — Master Makefile
# Một command duy nhất cho mỗi workflow

SHELL := /bin/bash
SESSION_ID ?= 001
ANSWERS ?=
SCALE ?= 1.0
WAZUH_IP := 192.168.56.10

# XCP-ng team deployment vars
LAB_ID ?= default
TFVARS ?= examples/per-analyst.tfvars

.PHONY: help deploy verify session score snapshot reset clean sync-rules logs \
        tf-init tf-deploy tf-destroy tf-output \
        packer-init packer-build-ubuntu packer-build-windows packer-build-kali packer-build-all

help:
	@echo "SOCBench — Available commands"
	@echo ""
	@echo "── Local (Vagrant) ─────────────────────────────────────"
	@echo "  make deploy             - Provision toàn bộ lab (VMs + Ansible)"
	@echo "  make verify             - Health check tất cả services"
	@echo "  make snapshot           - Snapshot tất cả VM (clean baseline)"
	@echo "  make session ID=042     - Chạy training session với schedule session-042.yml"
	@echo "  make session ID=001 SCALE=0.25  - Nén session 60min → 15min cho QA test"
	@echo "  make score ID=042 ANSWERS=path.csv - Chấm bài analyst"
	@echo "  make reset              - Revert tất cả VM về clean-baseline"
	@echo "  make sync-rules         - Push custom Wazuh rules + restart"
	@echo "  make logs               - Tail Wazuh alerts log"
	@echo "  make clean              - Destroy tất cả VM (cẩn thận)"
	@echo ""
	@echo "── Team (XCP-ng + Terraform + Packer) ──────────────────"
	@echo "  make packer-build-all          - Build cả 3 template (one-time)"
	@echo "  make tf-init                   - Khởi tạo Terraform module"
	@echo "  make tf-deploy LAB_ID=alice    - Provision lab cho 1 analyst"
	@echo "  make tf-destroy LAB_ID=alice   - Tear down lab"
	@echo "  make tf-output LAB_ID=alice    - Hiển thị IPs + URLs của lab"

deploy:
	@echo "==> Phase 1: Vagrant provisioning..."
	vagrant up
	@echo "==> Phase 2: Ansible configuration..."
	cd ansible && ansible-playbook -i inventory.yml site.yml
	@echo "==> Phase 3: Verification..."
	$(MAKE) verify
	@echo ""
	@echo "✓ Lab deployment complete."
	@echo "  Wazuh Dashboard: https://$(WAZUH_IP)"
	@echo "  Caldera UI:      http://192.168.56.30:8888 (red/admin)"

verify:
	@echo "==> Checking Wazuh manager..."
	@curl -sk -o /dev/null -w "Wazuh Dashboard: %{http_code}\n" https://$(WAZUH_IP) || true
	@echo "==> Checking Caldera..."
	@curl -s -o /dev/null -w "Caldera UI: %{http_code}\n" http://192.168.56.30:8888 || true
	@echo "==> Listing Wazuh agents..."
	@vagrant ssh wazuh-aio -c "sudo /var/ossec/bin/agent_control -l" 2>/dev/null || true

snapshot:
	@echo "==> Creating clean-baseline snapshot..."
	vagrant snapshot save wazuh-aio   clean-baseline --force
	vagrant snapshot save win-ep-01   clean-baseline --force
	vagrant snapshot save lin-ep-01   clean-baseline --force
	vagrant snapshot save kali-attacker clean-baseline --force

reset:
	@echo "==> Reverting all VMs to clean-baseline..."
	vagrant snapshot restore wazuh-aio   clean-baseline --no-provision
	vagrant snapshot restore win-ep-01   clean-baseline --no-provision
	vagrant snapshot restore lin-ep-01   clean-baseline --no-provision
	vagrant snapshot restore kali-attacker clean-baseline --no-provision

session:
	@echo "==> Running training session $(SESSION_ID) (scale=$(SCALE))..."
	python3 scripts/run-session.py \
		--schedule scripts/injects/session-$(SESSION_ID).yml \
		--session-id $(SESSION_ID) \
		--ground-truth-out ground-truth/session-$(SESSION_ID)-truth.json \
		--alerts-out reports/session-$(SESSION_ID)-alerts.json \
		--scale $(SCALE)
	@echo ""
	@echo "✓ Session $(SESSION_ID) complete."
	@echo "  Ground truth: ground-truth/session-$(SESSION_ID)-truth.json"
	@echo "  Alerts:       reports/session-$(SESSION_ID)-alerts.json"

score:
	@if [ -z "$(ANSWERS)" ]; then \
		echo "ERROR: ANSWERS=path-to-csv required"; exit 1; \
	fi
	python3 scripts/score-session.py \
		--ground-truth ground-truth/session-$(SESSION_ID)-truth.json \
		--answers $(ANSWERS) \
		--output reports/session-$(SESSION_ID)-$$(basename $(ANSWERS) .csv)-scorecard.html
	@echo "✓ Scorecard: reports/session-$(SESSION_ID)-$$(basename $(ANSWERS) .csv)-scorecard.html"

sync-rules:
	@echo "==> Syncing Wazuh custom rules..."
	cd ansible && ansible-playbook -i inventory.yml site.yml --tags wazuh-rules

logs:
	vagrant ssh wazuh-aio -c "sudo tail -f /var/ossec/logs/alerts/alerts.json"

clean:
	@echo "WARNING: Will destroy ALL VMs. Continue? [y/N]"
	@read ans && [ "$$ans" = "y" ] && vagrant destroy -f || echo "Aborted"

# ─── XCP-ng team deployment ─────────────────────────────────────

packer-init:
	cd packer && packer init .

packer-build-ubuntu:
	cd packer && packer build ubuntu-2204.pkr.hcl

packer-build-windows:
	cd packer && packer build windows-10.pkr.hcl

packer-build-kali:
	cd packer && packer build kali-rolling.pkr.hcl

packer-build-all: packer-init
	cd packer && packer build .

tf-init:
	cd terraform && terraform init

tf-deploy:
	@echo "==> Deploying lab '$(LAB_ID)' với $(TFVARS)..."
	cd terraform && (terraform workspace select lab-$(LAB_ID) 2>/dev/null || terraform workspace new lab-$(LAB_ID))
	cd terraform && terraform apply -var-file=$(TFVARS) -var lab_id=$(LAB_ID)
	@echo ""
	@echo "✓ Lab '$(LAB_ID)' provisioned. Inventory: terraform/inventory-$(LAB_ID).yml"
	@echo "  Next: scp inventory + ssh vào Kali → bash bootstrap-kali-control.sh → ansible-playbook"

tf-destroy:
	@echo "WARNING: Sẽ destroy lab '$(LAB_ID)'. Continue? [y/N]"
	@read ans && [ "$$ans" = "y" ] || (echo "Aborted"; exit 1)
	cd terraform && terraform workspace select lab-$(LAB_ID)
	cd terraform && terraform destroy -var-file=$(TFVARS) -var lab_id=$(LAB_ID)
	cd terraform && terraform workspace select default && terraform workspace delete lab-$(LAB_ID)

tf-output:
	cd terraform && terraform workspace select lab-$(LAB_ID) && terraform output
