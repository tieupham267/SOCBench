# Auto-generated bởi Terraform — KHÔNG sửa thủ công, sửa main.tf rồi terraform apply.
# File này render với IP/SSH key của lab cụ thể.

all:
  children:
    wazuh:
      hosts:
        wazuh-aio:
          ansible_host: ${wazuh_ip}
          ansible_user: ubuntu
          ansible_ssh_private_key_file: ${ssh_private_key_path}
          ansible_python_interpreter: /usr/bin/python3
    windows_endpoints:
      hosts:
        win-ep-01:
          ansible_host: ${win_ep_ip}
          ansible_user: Administrator
          ansible_password: "{{ vault_winrm_password }}"
          ansible_connection: winrm
          ansible_winrm_transport: basic
          ansible_winrm_server_cert_validation: ignore
          ansible_port: 5985
    linux_endpoints:
      hosts:
        lin-ep-01:
          ansible_host: ${lin_ep_ip}
          ansible_user: ubuntu
          ansible_ssh_private_key_file: ${ssh_private_key_path}
          ansible_python_interpreter: /usr/bin/python3
    attackers:
      hosts:
        kali-attacker:
          ansible_host: ${kali_ip}
          ansible_user: kali
          ansible_ssh_private_key_file: ${ssh_private_key_path}
          ansible_python_interpreter: /usr/bin/python3
  vars:
    wazuh_manager_ip: ${wazuh_ip}
    caldera_server_ip: ${kali_ip}
