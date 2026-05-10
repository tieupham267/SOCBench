# SOCBench — Vagrant provisioning (VMware Workstation)
# Drop-in replacement cho Vagrantfile (VirtualBox version)
#
# Cách dùng:
#   1. Cài plugin: vagrant plugin install vagrant-vmware-desktop
#   2. Cài vagrant-vmware-utility từ hashicorp.com (binary riêng cho host)
#   3. Backup Vagrantfile gốc:  mv Vagrantfile Vagrantfile.virtualbox
#   4. Active VMware:           mv Vagrantfile.vmware Vagrantfile
#   5. vagrant up

Vagrant.configure("2") do |config|

  # Default provider cho toàn bộ project
  config.vm.provider "vmware_desktop"

  # ─── Wazuh All-in-One Manager ───────────────────────────────
  config.vm.define "wazuh-aio" do |m|
    m.vm.box = "bento/ubuntu-22.04"   # cross-provider, có cả VMware
    m.vm.hostname = "wazuh-aio"
    m.vm.network "private_network", ip: "192.168.56.10"

    m.vm.provider "vmware_desktop" do |v|
      v.vmx["displayname"] = "wazuh-aio"
      v.vmx["memsize"]     = "8192"
      v.vmx["numvcpus"]    = "4"
      v.gui                = false
    end

    m.vm.network "forwarded_port", guest: 443, host: 8443

    m.vm.provision "shell", inline: <<-SHELL
      apt-get update
      apt-get install -y curl python3 python3-pip
    SHELL
  end

  # ─── Linux Endpoint ─────────────────────────────────────────
  config.vm.define "lin-ep-01" do |l|
    l.vm.box = "bento/ubuntu-22.04"   # cross-provider
    l.vm.hostname = "lin-ep-01"
    l.vm.network "private_network", ip: "192.168.56.21"

    l.vm.provider "vmware_desktop" do |v|
      v.vmx["displayname"] = "lin-ep-01"
      v.vmx["memsize"]     = "2048"
      v.vmx["numvcpus"]    = "2"
      v.gui                = false
    end
  end

  # ─── Kali Attacker (Caldera + Ansible control node) ─────────
  config.vm.define "kali-attacker" do |k|
    k.vm.box = "kalilinux/rolling"   # support VMware từ 2021.x
    k.vm.hostname = "kali-attacker"
    k.vm.network "private_network", ip: "192.168.56.30"

    k.vm.provider "vmware_desktop" do |v|
      v.vmx["displayname"] = "kali-attacker"
      v.vmx["memsize"]     = "4096"
      v.vmx["numvcpus"]    = "2"
      v.gui                = false
    end

    # Forward Caldera UI ra host
    k.vm.network "forwarded_port", guest: 8888, host: 8888

    # Synced folder để Ansible truy cập project + vagrant private keys
    # /vagrant tự động map về thư mục chứa Vagrantfile trên host

    # Vagrant không tự gán IP cho eth1 trên kalilinux/rolling
    # (NetworkManager quản lý interface, conflict với cách Vagrant config).
    # Tạo persistent NM connection để IP tồn tại qua reboot.
    k.vm.provision "shell", inline: <<-SHELL
      set -e
      if command -v nmcli >/dev/null 2>&1 && systemctl is-active --quiet NetworkManager; then
        if ! nmcli -t -f NAME connection show 2>/dev/null | grep -qx 'vagrant-private'; then
          nmcli connection add type ethernet ifname eth1 con-name vagrant-private \
            ipv4.method manual ipv4.addresses 192.168.56.30/24 \
            ipv6.method ignore autoconnect yes
        fi
        nmcli connection up vagrant-private 2>/dev/null || true
      fi
      if ! ip -4 addr show eth1 | grep -q '192.168.56.30'; then
        ip addr add 192.168.56.30/24 dev eth1
      fi
      ip -4 addr show eth1
    SHELL

    # vagrant-vmware-desktop không tự mount HGFS share /vagrant trên kali box.
    # Mount thủ công qua vmhgfs-fuse và persist qua /etc/fstab.
    k.vm.provision "shell", inline: <<-SHELL
      set -e
      FSTAB_LINE='.host:/-vagrant /vagrant fuse.vmhgfs-fuse defaults,allow_other,auto_unmount,uid=1000,gid=1000,dmask=0022,nofail,_netdev 0 0'
      mkdir -p /vagrant
      # Always rewrite entry to pick up option changes (idempotent)
      sed -i '\\|/vagrant.*vmhgfs-fuse|d; \\|^\\.host:/-vagrant|d' /etc/fstab
      echo "$FSTAB_LINE" >> /etc/fstab
      # Remount to apply current options
      mountpoint -q /vagrant && umount /vagrant || true
      mount /vagrant
      ls -ld /vagrant /vagrant/ansible
    SHELL

    # Copy vagrant private keys ra /home/vagrant/.ssh/socbench/ với perms 0600.
    # HGFS report 0777 cho mọi file → SSH client refuse. Copy ra ext4 local
    # cho phép chmod thật, đồng thời tách keys khỏi synced folder.
    k.vm.provision "shell", privileged: false, inline: <<-SHELL
      set -e
      mkdir -p ~/.ssh/socbench
      chmod 700 ~/.ssh ~/.ssh/socbench
      for vm in wazuh-aio lin-ep-01 kali-attacker; do
        src="/vagrant/.vagrant/machines/${vm}/vmware_desktop/private_key"
        dst="$HOME/.ssh/socbench/${vm}.key"
        if [ -f "$src" ]; then
          install -m 600 "$src" "$dst"
        fi
      done
      ls -la ~/.ssh/socbench/
    SHELL
  end

  # ─── Windows Endpoint (boot CUỐI để tránh idle-suspend) ─────
  # gusztavvargadr/windows-10 box auto-suspend khi idle quá lâu. Power scheme
  # chỉ được tweak khi Ansible chạy lần đầu (disable hibernate/standby), nên
  # để win-ep-01 boot SAU CÙNG → minimize gap giữa boot xong và lúc Ansible
  # đụng tới VM, tránh win-ep-01 unreachable trong PLAY RECAP.
  config.vm.define "win-ep-01" do |w|
    w.vm.box = "gusztavvargadr/windows-10"   # đã support VMware
    w.vm.hostname = "win-ep-01"
    w.vm.network "private_network", ip: "192.168.56.20"
    w.vm.communicator = "winrm"
    w.winrm.username = "vagrant"
    w.winrm.password = "vagrant"

    w.vm.provider "vmware_desktop" do |v|
      v.vmx["displayname"] = "win-ep-01"
      v.vmx["memsize"]     = "4096"
      v.vmx["numvcpus"]    = "2"
      v.gui                = false
    end

    # ─── Provisioner 1: static IP only (chạy MỖI BOOT) ──────────────────
    # Vagrant rebuild secondary adapter mỗi lần `up`/`reload` trên VMware
    # Windows guest, nên IP tĩnh không persist được. Phải re-apply mỗi boot
    # bằng run: "always". CHỈ set IP, không đụng tới network profile.
    w.vm.provision "shell", run: "always", inline: <<-PS, privileged: true
      # vagrant-vmware-desktop does NOT push static IP into Windows guests
      # (Linux only). Secondary adapter falls back to APIPA 169.254.x.x and
      # Ansible cannot reach 192.168.56.20. Set the IP manually here.
      #
      # Adapter selection heuristic: the NAT adapter (Ethernet0) has a default
      # gateway; the private_network adapter does not. Pick the one with no
      # default gateway. The gusztavvargadr/windows-10 box has exactly 2 NICs
      # so there is no ambiguity.
      $TARGET_IP = '192.168.56.20'
      $PREFIX    = 24

      $privIf = Get-NetAdapter -Physical -ErrorAction SilentlyContinue |
        Where-Object { $_.Status -eq 'Up' } |
        ForEach-Object {
          $hasGw = $null -ne (Get-NetRoute -InterfaceIndex $_.ifIndex -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue)
          if (-not $hasGw) { $_ }
        } | Select-Object -First 1

      if ($privIf) {
        $alreadyOk = Get-NetIPAddress -InterfaceIndex $privIf.ifIndex -IPAddress $TARGET_IP -ErrorAction SilentlyContinue
        if ($alreadyOk) {
          Write-Host "Static IP $TARGET_IP already set on $($privIf.Name) - skip"
        } else {
          Write-Host "Setting static IP $TARGET_IP/$PREFIX on $($privIf.Name)"
          Get-NetIPAddress -InterfaceIndex $privIf.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue |
            Remove-NetIPAddress -Confirm:$false -ErrorAction SilentlyContinue
          Remove-NetRoute -InterfaceIndex $privIf.ifIndex -Confirm:$false -ErrorAction SilentlyContinue
          New-NetIPAddress -InterfaceIndex $privIf.ifIndex -IPAddress $TARGET_IP -PrefixLength $PREFIX -ErrorAction Stop | Out-Null
        }
      } else {
        Write-Host "Warning: no private_network adapter found for $TARGET_IP"
      }
    PS

    # ─── Provisioner 2: WinRM enable + network profile flip (chạy 1 lần) ─
    w.vm.provision "shell", inline: <<-PS, privileged: true
      # Flip Public profiles to Private via REGISTRY (not Set-NetConnectionProfile).
      # Set-NetConnectionProfile triggers NLA re-evaluation that has been observed
      # to hang the WinRM-driven provisioner indefinitely. Direct registry write
      # to Category does not restart NlaSvc and does not drop the WinRM session.
      # Category values: 0 = Public, 1 = Private, 2 = DomainAuthenticated.
      $profilesKey = 'HKLM:\\SOFTWARE\\Microsoft\\Windows NT\\CurrentVersion\\NetworkList\\Profiles'
      Get-ChildItem $profilesKey -ErrorAction SilentlyContinue | ForEach-Object {
        $cur = (Get-ItemProperty -Path $_.PSPath -Name Category -ErrorAction SilentlyContinue).Category
        if ($cur -ne 1) {
          Write-Host "Profile $($_.PSChildName): Category $cur -> 1 (Private)"
          Set-ItemProperty -Path $_.PSPath -Name Category -Value 1
        }
      }

      # Box gusztavvargadr/windows-10 usually has WinRM enabled out of the box.
      # Only run Enable-PSRemoting when WinRM is not actually working - that
      # cmdlet restarts the WinRM service, which would drop the connection
      # Vagrant is currently using to drive this provisioner.
      $needEnable = $false
      try {
        $svc = Get-Service -Name WinRM -ErrorAction Stop
        if ($svc.Status -ne 'Running') { $needEnable = $true }
      } catch {
        $needEnable = $true
      }

      if (-not $needEnable) {
        try {
          Test-WSMan -ErrorAction Stop | Out-Null
        } catch {
          $needEnable = $true
        }
      }

      if ($needEnable) {
        Write-Host "WinRM not ready -> running Enable-PSRemoting"
        Enable-PSRemoting -Force -SkipNetworkProfileCheck
      } else {
        Write-Host "WinRM already running, skipping Enable-PSRemoting"
      }

      # The settings below are idempotent and do not restart the service.
      Set-Item WSMan:\\localhost\\Client\\TrustedHosts -Value "*" -Force
      Set-Item WSMan:\\localhost\\Service\\Auth\\Basic -Value $true
    PS
  end

end
