#!/bin/bash
set -euxo pipefail

# aws-marketplace-utilities commit (feature/debian-13); a SHA because raw.githubusercontent.com
# caches branch URLs. Task 7 repins this to the 1.11.0 release tag.
SCRIPT_VERSION=b4a52a6188a0e2cfdc87ff29c292e976a543d468
SCRIPT_PREINSTALL=debian_13_preinstall.sh
SCRIPT_POSTINSTALL=debian_13_postinstall.sh
CONSUL_DEMOCRACY_VERSION=2.6.1

# apt-get calls below run without a terminal; never stop for a debconf prompt
export DEBIAN_FRONTEND=noninteractive

# preinstall steps
curl -fO "https://raw.githubusercontent.com/ordinaryexperts/aws-marketplace-utilities/$SCRIPT_VERSION/packer_provisioning_scripts/$SCRIPT_PREINSTALL"
chmod +x "$SCRIPT_PREINSTALL"
./$SCRIPT_PREINSTALL --install-efs-utils
rm "$SCRIPT_PREINSTALL"

# aws cloudwatch
cat <<EOF > /opt/aws/amazon-cloudwatch-agent/etc/amazon-cloudwatch-agent.json
{
  "agent": {
    "metrics_collection_interval": 60,
    "run_as_user": "root",
    "logfile": "/opt/aws/amazon-cloudwatch-agent/logs/amazon-cloudwatch-agent.log"
  },
  "metrics": {
    "metrics_collected": {
      "collectd": {
        "metrics_aggregation_interval": 60
      },
      "disk": {
        "measurement": ["used_percent"],
        "metrics_collection_interval": 60,
        "resources": ["*"]
      },
      "mem": {
        "measurement": ["mem_used_percent"],
        "metrics_collection_interval": 60
      }
    },
    "append_dimensions": {
      "ImageId": "\${aws:ImageId}",
      "InstanceId": "\${aws:InstanceId}",
      "InstanceType": "\${aws:InstanceType}",
      "AutoScalingGroupName": "\${aws:AutoScalingGroupName}"
    }
  },
  "logs": {
    "logs_collected": {
      "files": {
        "collect_list": [
          {
            "file_path": "/opt/aws/amazon-cloudwatch-agent/logs/amazon-cloudwatch-agent.log",
            "log_group_name": "ASG_SYSTEM_LOG_GROUP_PLACEHOLDER",
            "log_stream_name": "{instance_id}-/opt/aws/amazon-cloudwatch-agent/logs/amazon-cloudwatch-agent.log",
            "timezone": "UTC"
          },
          {
            "file_path": "/var/log/dpkg.log",
            "log_group_name": "ASG_SYSTEM_LOG_GROUP_PLACEHOLDER",
            "log_stream_name": "{instance_id}-/var/log/dpkg.log",
            "timezone": "UTC"
          },
          {
            "file_path": "/var/log/apt/history.log",
            "log_group_name": "ASG_SYSTEM_LOG_GROUP_PLACEHOLDER",
            "log_stream_name": "{instance_id}-/var/log/apt/history.log",
            "timezone": "UTC"
          },
          {
            "file_path": "/var/log/cloud-init.log",
            "log_group_name": "ASG_SYSTEM_LOG_GROUP_PLACEHOLDER",
            "log_stream_name": "{instance_id}-/var/log/cloud-init.log",
            "timezone": "UTC"
          },
          {
            "file_path": "/var/log/cloud-init-output.log",
            "log_group_name": "ASG_SYSTEM_LOG_GROUP_PLACEHOLDER",
            "log_stream_name": "{instance_id}-/var/log/cloud-init-output.log",
            "timezone": "UTC"
          },
          {
            "file_path": "/var/log/auth.log",
            "log_group_name": "ASG_SYSTEM_LOG_GROUP_PLACEHOLDER",
            "log_stream_name": "{instance_id}-/var/log/auth.log",
            "timezone": "UTC"
          },
          {
            "file_path": "/var/log/syslog",
            "log_group_name": "ASG_SYSTEM_LOG_GROUP_PLACEHOLDER",
            "log_stream_name": "{instance_id}-/var/log/syslog",
            "timezone": "UTC"
          },
          {
            "file_path": "/var/log/amazon/ssm/amazon-ssm-agent.log",
            "log_group_name": "ASG_SYSTEM_LOG_GROUP_PLACEHOLDER",
            "log_stream_name": "{instance_id}-/var/log/amazon/ssm/amazon-ssm-agent.log",
            "timezone": "UTC"
          },
          {
            "file_path": "/var/log/amazon/ssm/errors.log",
            "log_group_name": "ASG_SYSTEM_LOG_GROUP_PLACEHOLDER",
            "log_stream_name": "{instance_id}-/var/log/amazon/ssm/errors.log",
            "timezone": "UTC"
          },
          {
            "file_path": "/home/deploy/consul/shared/log/delayed_job.log",
            "log_group_name": "ASG_APP_LOG_GROUP_PLACEHOLDER",
            "log_stream_name": "{instance_id}-/home/deploy/consul/shared/log/delayed_job.log",
            "timezone": "UTC"
          },
          {
            "file_path": "/home/deploy/consul/shared/log/production.log",
            "log_group_name": "ASG_APP_LOG_GROUP_PLACEHOLDER",
            "log_stream_name": "{instance_id}-/home/deploy/consul/shared/log/production.log",
            "timezone": "UTC"
          },
          {
            "file_path": "/home/deploy/consul/shared/log/puma_access.log",
            "log_group_name": "ASG_APP_LOG_GROUP_PLACEHOLDER",
            "log_stream_name": "{instance_id}-/home/deploy/consul/shared/log/puma_access.log",
            "timezone": "UTC"
          },
          {
            "file_path": "/home/deploy/consul/shared/log/puma_error.log",
            "log_group_name": "ASG_APP_LOG_GROUP_PLACEHOLDER",
            "log_stream_name": "{instance_id}-/home/deploy/consul/shared/log/puma_error.log",
            "timezone": "UTC"
          },
          {
            "file_path": "/var/log/nginx/access.log",
            "log_group_name": "ASG_APP_LOG_GROUP_PLACEHOLDER",
            "log_stream_name": "{instance_id}-/var/log/nginx/access.log",
            "timezone": "UTC"
          },
          {
            "file_path": "/var/log/nginx/error.log",
            "log_group_name": "ASG_APP_LOG_GROUP_PLACEHOLDER",
            "log_stream_name": "{instance_id}-/var/log/nginx/error.log",
            "timezone": "UTC"
          }
        ]
      }
    },
    "log_stream_name": "{instance_id}"
  }
}
EOF

# Start Consul setup
install -d -m 700 /root/.ssh
ssh-keygen -b 2048 -t rsa -f /root/.ssh/id_rsa -q -N ""
# Debian's ansible (ansible-core 2.19), as the installer's own Debian CI uses
apt-get -y install ansible python3-psycopg2
ansible --version
git clone https://github.com/consuldemocracy/installer /root/installer
cd /root/installer
git checkout $CONSUL_DEMOCRACY_VERSION
printf "[servers]\nlocalhost ansible_user=root\n" > /root/installer/hosts
rm /root/installer/hosts.example
cp -r roles/rails roles/rails_ami
# the cut is tied to the installer version: line 34 must start the first task we drop
sed -n '34p' roles/rails_ami/tasks/main.yml | grep -qx -- '- name: Copy secrets configuration to shared folder' || { echo "rails_ami cut misaligned"; exit 1; }
sed -i '33,$d' roles/rails_ami/tasks/main.yml
cat <<EOF > /root/installer/aws_ami.yml
---
- import_playbook: user.yml
- import_playbook: system.yml
- name: Set up CONSUL DEMOCRACY
  hosts: all
  become: true
  become_user: "{{ deploy_user }}"
  vars:
    # https://github.com/ansible/proposals/issues/89
    ansible_user: "{{ deploy_user }}"
  roles:
    - folder_structure
    - ruby
    - nodejs
    - rails_ami

- name: Post-installation tasks
  hosts: all
  become: true
  vars:
    ansible_user: "{{ deploy_user }}"
  roles:
    - memcached
    - timezone
EOF
# Never set CI=true for these playbooks or for aws_boot.yml at first boot: on trixie the
# installer's puma role only runs when CI is not "true" (roles/puma/tasks/main.yml:25).
ansible-playbook -v aws_ami.yml --connection=local -i hosts -e 'rvm1_gpg_key_servers=["hkp://keys.openpgp.org"]' -e ssh_public_key_path=/root/.ssh/id_rsa.pub -e ansible_ssh_private_key_file=/root/.ssh/id_rsa || exit 1
echo "gem 'aws-sdk-s3', '~> 1.144'" >> /home/deploy/consul/current/Gemfile_custom
ansible-playbook -v aws_ami.yml --connection=local -i hosts -e 'rvm1_gpg_key_servers=["hkp://keys.openpgp.org"]' -e ssh_public_key_path=/root/.ssh/id_rsa.pub -e ansible_ssh_private_key_file=/root/.ssh/id_rsa || exit 1
rm -rf /home/deploy/.ssh
rm -rf /root/.ssh
rm -rf /home/deploy/consul/current/log/*

# https://medium.com/@igkuz/managing-unicorn-puma-with-systemd-93e95f75d1ae
# single quotes: expand `id -u` when deploy logs in, not here as root
echo 'export XDG_RUNTIME_DIR=/run/user/$(id -u)' >> /home/deploy/.profile
loginctl enable-linger deploy

apt-get install -y nginx

cp -r roles/rails roles/rails_boot
sed -i '2,87d' roles/rails_boot/tasks/main.yml
# the line-number cut above must leave the migrate task first; fail the
# build (not first boot) if an installer change shifts it
sed -n '2p' roles/rails_boot/tasks/main.yml | grep -qx -- '- name: Create Database' || { echo "rails_boot cut misaligned"; exit 1; }
# run upstream's per-release upgrade tasks (settings renames/additions,
# cache clear, data fixes) after migrations on every boot; all are
# idempotent, and a new AMI on an existing stack needs them
python3 - <<'PY'
p = "roles/rails_boot/tasks/main.yml"
s = open(p).read()
anchor = "- name: Precompile assets\n"
assert s.count(anchor) == 1, "Precompile assets task not found"
task = '''- name: Execute release tasks
  shell: "{{ rvm_command }} && bin/rake consul:execute_release_tasks RAILS_ENV={{ env }} EXECJS_RUNTIME=Disabled"
  args:
    chdir: "{{ release_dir }}"
    executable: /bin/bash

'''
open(p, "w").write(s.replace(anchor, task + anchor))
PY
cat <<EOF > /root/installer/aws_boot.yml
---
- name: Set up web server
  hosts: all
  become: true
  vars:
    ansible_user: "{{ deploy_user }}"
  roles:
    - nginx
- name: Set up CONSUL DEMOCRACY
  hosts: all
  become: true
  become_user: "{{ deploy_user }}"
  vars:
    # https://github.com/ansible/proposals/issues/89
    ansible_user: "{{ deploy_user }}"
  roles:
    - rails_boot
    - puma
EOF

apt-get -y install python3-boto3
cat <<EOF > /root/check-secrets.py
#!/usr/bin/env python3

import boto3
import json
import subprocess
import sys
import uuid

region_name = sys.argv[1]
secret_name = sys.argv[2]

client = boto3.client("secretsmanager", region_name=region_name)
response = client.list_secrets(
  Filters=[{"Key": "name", "Values": [secret_name]}]
)
arn = response["SecretList"][0]["ARN"]
response = client.get_secret_value(
  SecretId=arn
)
current_secret = json.loads(response["SecretString"])
needs_update = False

if not 'secret_key_base' in current_secret:
  needs_update = True
  cmd = "random_value=\$(seed=\$(date +%s%N); tr -dc '[:alnum:]' < /dev/urandom | head -c 64; echo \$seed | sha256sum | awk '{print substr(\$1, 1, 64)}'); echo \$random_value"
  output = subprocess.run(cmd, stdout=subprocess.PIPE, shell=True).stdout.decode('utf-8').strip()
  current_secret['secret_key_base'] = output
if not 'admin_password' in current_secret:
  needs_update = True
  cmd = "random_value=\$(seed=\$(date +%s%N); tr -dc '[:alnum:]' < /dev/urandom | head -c 16; echo \$seed | sha256sum | awk '{print substr(\$1, 1, 16)}'); echo \$random_value"
  output = subprocess.run(cmd, stdout=subprocess.PIPE, shell=True).stdout.decode('utf-8').strip()
  current_secret['admin_password'] = output
if needs_update:
  client.update_secret(
    SecretId=arn,
    SecretString=json.dumps(current_secret)
  )
else:
  print('Secrets already generated - no action needed.')
EOF
chown root:root /root/check-secrets.py
chmod 744 /root/check-secrets.py

cd -
# End Consul setup

# post install steps
curl -fO "https://raw.githubusercontent.com/ordinaryexperts/aws-marketplace-utilities/$SCRIPT_VERSION/packer_provisioning_scripts/$SCRIPT_POSTINSTALL"
chmod +x "$SCRIPT_POSTINSTALL"
./"$SCRIPT_POSTINSTALL"
rm "$SCRIPT_POSTINSTALL"
