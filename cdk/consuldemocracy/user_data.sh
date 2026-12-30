#!/bin/bash

# fail MSG: signal CloudFormation FAILURE and stop instead of running a broken instance
fail() { echo "ERROR: $1"; cfn-signal --exit-code 1 --stack ${AWS::StackName} --resource Asg --region ${AWS::Region}; exit 1; }
# need_keys FILE KEY...: fail unless the JSON in FILE has a value for each KEY (a failed
# fetch leaves FILE empty, and jq -r turns a missing key into "null")
need_keys() {
    local f=$1; shift
    jq -e '. as $o | all($ARGS.positional[]; (($o[.] // "") | tostring) != "")' "$f" --args "$@" >/dev/null \
        || fail "$f has no value for one of: $*"
}

# aws cloudwatch
sed -i 's/ASG_APP_LOG_GROUP_PLACEHOLDER/${AsgAppLogGroup}/g' /opt/aws/amazon-cloudwatch-agent/etc/amazon-cloudwatch-agent.json
sed -i 's/ASG_SYSTEM_LOG_GROUP_PLACEHOLDER/${AsgSystemLogGroup}/g' /opt/aws/amazon-cloudwatch-agent/etc/amazon-cloudwatch-agent.json
systemctl enable amazon-cloudwatch-agent
systemctl start amazon-cloudwatch-agent

# reprovision if access key is rotated
# access key serial: ${SesInstanceUserAccessKeySerial}

# /opt/oe/patterns/*.json hold the database and instance credentials and only
# root reads them (here, at boot): create files root-only by default
umask 077
mkdir -p /opt/oe/patterns
chmod 700 /opt/oe/patterns

# secretsmanager
SECRET_ARN="${DbSecretArn}"
echo $SECRET_ARN > /opt/oe/patterns/secret-arn.txt
SECRET_NAME=$(aws secretsmanager list-secrets --query "SecretList[?ARN=='$SECRET_ARN'].Name" --output text)
echo $SECRET_NAME > /opt/oe/patterns/secret-name.txt

aws ssm get-parameter \
    --name "/aws/reference/secretsmanager/$SECRET_NAME" \
    --with-decryption \
    --query Parameter.Value \
| jq -r . > /opt/oe/patterns/secret.json
need_keys /opt/oe/patterns/secret.json username password

DB_PASSWORD=$(cat /opt/oe/patterns/secret.json | jq -r .password)
DB_USERNAME=$(cat /opt/oe/patterns/secret.json | jq -r .username)
umask 022

mkdir -p /etc/letsencrypt/live/${Hostname}
openssl req -x509 -nodes -days 3650 -newkey rsa:2048 \
  -keyout /etc/letsencrypt/live/${Hostname}/privkey.pem \
  -out /etc/letsencrypt/live/${Hostname}/fullchain.pem \
  -subj '/CN=localhost'
cp /root/installer/roles/letsencrypt/templates/options-ssl-nginx.conf /etc/letsencrypt/options-ssl-nginx.conf
openssl dhparam -out /etc/letsencrypt/ssl-dhparams.pem 2048

/root/check-secrets.py ${AWS::Region} ${InstanceSecretName} || fail "check-secrets.py could not generate the instance secrets"

umask 077
aws ssm get-parameter \
    --name "/aws/reference/secretsmanager/${InstanceSecretName}" \
    --with-decryption \
    --query Parameter.Value \
| jq -r . > /opt/oe/patterns/instance.json
need_keys /opt/oe/patterns/instance.json access_key_id secret_access_key smtp_password \
    secret_key_base admin_password

ACCESS_KEY_ID=$(cat /opt/oe/patterns/instance.json | jq -r .access_key_id)
SECRET_ACCESS_KEY=$(cat /opt/oe/patterns/instance.json | jq -r .secret_access_key)
SMTP_PASSWORD=$(cat /opt/oe/patterns/instance.json | jq -r .smtp_password)
SECRET_KEY_BASE=$(cat /opt/oe/patterns/instance.json | jq -r .secret_key_base)
ADMIN_PASSWORD=$(cat /opt/oe/patterns/instance.json | jq -r .admin_password)
chmod 600 /opt/oe/patterns/*

# database.yml, secrets.yml and storage.yml hold the database password,
# secret_key_base, SMTP and S3 credentials. Rails (puma, delayed_job, rake)
# runs as deploy, whose group is wheel (installer group_vars/all): create each
# file root:wheel 0640 before writing any secret into it
install -m 0640 -o root -g wheel /dev/null /home/deploy/consul/shared/config/database.yml
cat <<EOF > /home/deploy/consul/shared/config/database.yml
default: &default
  adapter: postgresql
  encoding: unicode
  host: ${DbCluster.Endpoint.Address}
  pool: 5
  schema_search_path: "public,shared_extensions"
  username: $DB_USERNAME
  password: $DB_PASSWORD

production:
  <<: *default
  database: consul_production
EOF
install -m 0640 -o root -g wheel /dev/null /home/deploy/consul/shared/config/secrets.yml
cat <<EOF > /home/deploy/consul/shared/config/secrets.yml
aps: &maps
  map_tiles_provider: "//{s}.tile.openstreetmap.org/{z}/{x}/{y}.png"
  map_tiles_provider_attribution: "&copy; <a href=\"http://osm.org/copyright\">OpenStreetMap</a> contributors"

apis: &apis
  microsoft_api_key: ""
  census_api_end_point: ""
  census_api_institution_code: ""
  census_api_portal_name: ""
  census_api_user_code: ""
  sms_end_point:  ""
  sms_username: ""
  sms_password: ""

http_basic_auth: &http_basic_auth
  http_basic_auth: true

production:
  secret_key_base: "$SECRET_KEY_BASE"
  server_name: "${Hostname}"
  # time_zone: ""
  mailer_delivery_method: :smtp
  smtp_settings:
    :address: "email-smtp.${AWS::Region}.amazonaws.com"
    :port: 587
    :domain: "${HostedZoneName}"
    :user_name: "$ACCESS_KEY_ID"
    :password: "$SMTP_PASSWORD"
    :authentication: "login"
    :enable_starttls_auto: true
  force_ssl: true
  delay_jobs: true
  errbit_host: ""
  errbit_project_key: ""
  errbit_project_id: 1
  errbit_self_hosted_ssl: false
  http_basic_username: ""
  http_basic_password: ""
  authentication_logs: false
  devise_lockable: false
  managers_url: ""
  managers_application_key: ""
  multitenancy: false
  security:
    last_sign_in: false
    password_complexity: false
    # lockable:
      # maximum_attempts: 20
      # unlock_in: 1 # In hours
  tenants:
    # If you've enabled multitenancy, you can overwrite secrets for a
    # specific tenant with:
    #
    # my_tenant_subdomain:
    #   secret_key: my_secret_value
    #
    # Currently you can overwrite SMTP, SMS, manager, microsoft API,
    # HTTP basic, twitter, facebook, google, wordpress and security settings.
  twitter_key: ""
  twitter_secret: ""
  facebook_key: ""
  facebook_secret: ""
  google_oauth2_key: ""
  google_oauth2_secret: ""
  wordpress_oauth2_key: ""
  wordpress_oauth2_secret: ""
  wordpress_oauth2_site: ""
  <<: *maps
  <<: *apis
EOF

rm /home/deploy/consul/current/config/storage.yml
install -m 0640 -o root -g wheel /dev/null /home/deploy/consul/current/config/storage.yml
cat <<EOF > /home/deploy/consul/current/config/storage.yml
local:
  service: TenantDisk
  root: <%= Rails.root.join("storage") %>

s3:
  service: S3
  access_key_id: $ACCESS_KEY_ID
  secret_access_key: $SECRET_ACCESS_KEY
  region: ${AWS::Region}
  bucket: ${AssetsBucketName}
EOF
umask 022
cat <<EOF > /home/deploy/consul/current/config/environments/custom/production.rb
Rails.application.configure do
  # Store uploaded files on s3
  config.active_storage.service = :s3
end
EOF

ln -s /home/deploy/consul/shared/config/database.yml /home/deploy/consul/current/config/database.yml
ln -s /home/deploy/consul/shared/config/secrets.yml /home/deploy/consul/current/config/secrets.yml

cd /root/installer
sed -i 's/#domain: your_domain.com/domain: ${Hostname}/' group_vars/all
# update AdminEmail
if [ -n "${AdminEmail}" ]; then
    ADMIN_EMAIL="${AdminEmail}"
else
    ADMIN_EMAIL="admin@${HostedZoneName}"
fi
sed -i "s/12345678/$ADMIN_PASSWORD/g" /home/deploy/consul/current/db/seeds.rb
sed -i "s/admin@consul.dev/$ADMIN_EMAIL/g" /home/deploy/consul/current/db/seeds.rb
# seeds.rb now holds the initial admin password; only deploy (db:seed) reads it
chmod 0640 /home/deploy/consul/current/db/seeds.rb
# migrations, seeds, release tasks and puma: ansible stops at the first failed
# task, so a failure means the app was not (fully) set up
ansible-playbook -v aws_boot.yml --connection=local -i hosts || fail "aws_boot.yml failed"

sed -i "/client_max_body_size/a\  location /elb-check { access_log off; return 200 'ok'; add_header Content-Type text/plain; }" /etc/nginx/sites-enabled/default
service nginx restart

cat <<EOF > /etc/systemd/system/delayed_job@.service
[Unit]
Description=Delayed Job %i
After=network.target

[Service]
Type=forking
User=deploy
WorkingDirectory=/home/deploy/consul/current
ExecStart=/usr/bin/bash -lc 'source /home/deploy/.rvm/scripts/rvm && RAILS_ENV=production EXECJS_RUNTIME=Disabled bundle exec bin/delayed_job -i %i start'
ExecStop=/usr/bin/bash -lc 'source /home/deploy/.rvm/scripts/rvm && RAILS_ENV=production EXECJS_RUNTIME=Disabled bundle exec bin/delayed_job -i %i stop'
TimeoutSec=120
PIDFile=/home/deploy/consul/current/tmp/pids/delayed_job.%i.pid
Restart=always

[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload
systemctl enable delayed_job@{1..${DelayedJobCount}}.service
systemctl start delayed_job@{1..${DelayedJobCount}}.service

wget https://localhost --no-check-certificate
success=$?
rm -f index.html
cfn-signal --exit-code $success --stack ${AWS::StackName} --resource Asg --region ${AWS::Region}
