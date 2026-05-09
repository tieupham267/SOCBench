#!/bin/bash
# ─────────────────────────────────────────────────────────────────
# Bootstrap Kali làm Ansible control node cho SOCBench
#
# Usage:  bash bootstrap-kali-control.sh
#
# Idempotent — chạy lại nhiều lần an toàn.
# Auto-detect VirtualBox vs VMware provider và setup inventory đúng.
# ─────────────────────────────────────────────────────────────────

set -e

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

log()  { echo -e "${BLUE}[INFO]${NC}  $1"; }
ok()   { echo -e "${GREEN}[ OK ]${NC}  $1"; }
warn() { echo -e "${YELLOW}[WARN]${NC}  $1"; }
err()  { echo -e "${RED}[ERR ]${NC}  $1" >&2; }

# ─── Step 1: Verify đang chạy trên Kali/Debian ───────────────
log "Verify host environment..."
if [ ! -f /etc/os-release ]; then
    err "Cannot detect OS. Script chỉ chạy trên Kali/Debian/Ubuntu."
    exit 1
fi

OS_ID=$(grep '^ID=' /etc/os-release | cut -d= -f2 | tr -d '"')
case "$OS_ID" in
    kali|debian|ubuntu) ok "Running on $OS_ID" ;;
    *) warn "Detected OS '$OS_ID' — script chưa test, tiếp tục với rủi ro." ;;
esac

# ─── Step 2: Locate project directory ────────────────────────
# Vagrant tự động sync project root tới /vagrant trên Linux VM
# Hoặc user copy thủ công vào ~/wazuh-soc-lab
log "Locating project directory..."
PROJECT_DIR=""
for candidate in /vagrant /home/vagrant/socbench /home/kali/socbench "$HOME/socbench"; do
    if [ -f "$candidate/ansible/site.yml" ]; then
        PROJECT_DIR="$candidate"
        break
    fi
done

if [ -z "$PROJECT_DIR" ]; then
    err "Project directory không tìm thấy. Các option:"
    err "  1. Vagrant synced folder: chạy 'vagrant up' từ project root → /vagrant tự động"
    err "  2. Manual copy: scp -r wazuh-soc-lab/ vagrant@192.168.56.30:/home/vagrant/"
    exit 1
fi
ok "Project found at: $PROJECT_DIR"

# Symlink ra ~ cho dễ truy cập
if [ ! -e "$HOME/socbench" ] && [ "$PROJECT_DIR" != "$HOME/socbench" ]; then
    ln -s "$PROJECT_DIR" "$HOME/socbench"
    ok "Symlinked to ~/wazuh-soc-lab"
fi

# ─── Step 3: Detect provider (VirtualBox vs VMware) ──────────
log "Detecting Vagrant provider..."
PROVIDER=""
if [ -d "$PROJECT_DIR/.vagrant/machines/wazuh-aio/vmware_desktop" ]; then
    PROVIDER="vmware_desktop"
elif [ -d "$PROJECT_DIR/.vagrant/machines/wazuh-aio/virtualbox" ]; then
    PROVIDER="virtualbox"
else
    warn "Không phát hiện provider (chưa có .vagrant/machines/?). Default: virtualbox"
    PROVIDER="virtualbox"
fi
ok "Provider: $PROVIDER"

# ─── Step 4: Install system packages ─────────────────────────
log "Installing system dependencies..."
sudo apt update -qq
sudo apt install -y -qq \
    python3 python3-pip python3-venv \
    ansible \
    sshpass \
    jq \
    git \
    make \
    curl \
    openssh-client > /dev/null 2>&1
ok "System packages installed"

# ─── Step 5: Install Python dependencies ─────────────────────
log "Installing Python packages (pywinrm, pyyaml, requests)..."
pip3 install --user --quiet --break-system-packages \
    pywinrm \
    pyyaml \
    requests \
    urllib3 2>/dev/null || \
pip3 install --user --quiet \
    pywinrm \
    pyyaml \
    requests \
    urllib3
ok "Python packages installed"

# Add ~/.local/bin to PATH nếu chưa có
if ! echo "$PATH" | grep -q "$HOME/.local/bin"; then
    echo 'export PATH="$HOME/.local/bin:$PATH"' >> "$HOME/.bashrc"
    export PATH="$HOME/.local/bin:$PATH"
fi

# ─── Step 6: Verify versions ─────────────────────────────────
log "Verifying installations..."
ANSIBLE_VER=$(ansible --version 2>/dev/null | head -1 | awk '{print $2}' | tr -d '[]')
PYTHON_VER=$(python3 --version 2>&1 | awk '{print $2}')

ok "  Ansible:  $ANSIBLE_VER"
ok "  Python:   $PYTHON_VER"
python3 -c "import winrm; print('  pywinrm:  OK')"
python3 -c "import yaml;  print('  pyyaml:   OK')"
python3 -c "import requests; print('  requests: OK')"

# ─── Step 7: Patch inventory cho provider đã detect ─────────
log "Patching Ansible inventory for provider: $PROVIDER..."
INVENTORY="$PROJECT_DIR/ansible/inventory.yml"

if [ "$PROVIDER" = "vmware_desktop" ]; then
    # Đổi virtualbox → vmware_desktop trong các path private_key
    sed -i.bak 's|/virtualbox/private_key|/vmware_desktop/private_key|g' "$INVENTORY"
    ok "Inventory đã update cho VMware (backup tại inventory.yml.bak)"
else
    ok "Inventory giữ nguyên cho VirtualBox"
fi

# ─── Step 7.5: Copy ansible.cfg ra ~/.ansible.cfg ────────────
# /vagrant là HGFS share (mode 0777). Ansible từ chối load .cfg trong
# world-writable dir → host_key_checking, ssh_args bị ignore và playbook
# fail với "Host key verification failed". Copy cfg ra home (ext4, 0644)
# và pin via $ANSIBLE_CONFIG để tránh hoàn toàn fallback.
log "Pinning ansible.cfg → ~/.ansible.cfg (bypass world-writable check)..."
cp -f "$PROJECT_DIR/ansible/ansible.cfg" "$HOME/.ansible.cfg"
chmod 0644 "$HOME/.ansible.cfg"

if ! grep -q '^export ANSIBLE_CONFIG=' "$HOME/.bashrc" 2>/dev/null; then
    echo 'export ANSIBLE_CONFIG="$HOME/.ansible.cfg"' >> "$HOME/.bashrc"
fi
export ANSIBLE_CONFIG="$HOME/.ansible.cfg"
ok "Ansible config pinned at ~/.ansible.cfg (ANSIBLE_CONFIG exported)"

# ─── Step 8: Test connectivity tới các VM ──────────────────
log "Testing connectivity to all 4 VMs..."
declare -A VMS=(
    ["wazuh-aio"]="192.168.56.10"
    ["lin-ep-01"]="192.168.56.21"
    ["kali-attacker"]="192.168.56.30"
    ["win-ep-01"]="192.168.56.20"
)

ALL_REACHABLE=true
for vm in "${!VMS[@]}"; do
    ip="${VMS[$vm]}"
    if ping -c 1 -W 2 "$ip" > /dev/null 2>&1; then
        ok "  $vm ($ip) reachable"
    else
        warn "  $vm ($ip) UNREACHABLE — vagrant up đã hoàn tất chưa?"
        ALL_REACHABLE=false
    fi
done

# ─── Step 9: Test Ansible ping (chỉ Linux endpoints) ──────
if $ALL_REACHABLE; then
    log "Testing Ansible connectivity (Linux endpoints)..."
    cd "$PROJECT_DIR/ansible"
    if ansible -i inventory.yml linux_endpoints -m ping 2>/dev/null | grep -q SUCCESS; then
        ok "Ansible ping OK cho Linux endpoints"
    else
        warn "Ansible ping fail — kiểm tra SSH keys + provider mapping"
    fi

    # WinRM test
    log "Testing WinRM connectivity (Windows endpoint)..."
    if ansible -i inventory.yml windows_endpoints -m win_ping 2>/dev/null | grep -q SUCCESS; then
        ok "WinRM ping OK cho Windows endpoint"
    else
        warn "WinRM ping fail — verify pywinrm và Windows VM đã boot xong"
    fi
fi

# ─── Step 10: Summary + next steps ──────────────────────────
echo ""
echo "═══════════════════════════════════════════════════════════════"
echo -e "${GREEN}✓ Bootstrap hoàn tất.${NC} Kali sẵn sàng làm Ansible control node."
echo "═══════════════════════════════════════════════════════════════"
echo ""
echo "Project location:  $PROJECT_DIR"
echo "Provider detected: $PROVIDER"
echo ""
echo "Next steps:"
echo ""
echo "  cd $PROJECT_DIR"
echo ""
echo "  # Configure tất cả VMs (Wazuh + endpoints + Caldera)"
echo "  ansible-playbook -i ansible/inventory.yml ansible/site.yml"
echo ""
echo "  # Hoặc nếu Make có sẵn:"
echo "  make verify                        # health check"
echo "  make session SESSION_ID=001        # chạy training session đầu tiên"
echo ""
echo "Helpful URLs (forward từ host):"
echo "  Wazuh Dashboard:  https://192.168.56.10  (hoặc https://localhost:8443)"
echo "  Caldera UI:       http://192.168.56.30:8888 (hoặc http://localhost:8888)"
echo ""
