# Unreleased

* Boot now fails (signals CloudFormation FAILURE) when the first-boot playbook (`aws_boot.yml`: migrations, seeds, release tasks, Puma) fails, and instead of configuring Rails with a secret that is missing, empty or `null` (a failed Secrets Manager or Parameter Store fetch, or a failed `check-secrets.py`) (before, e.g. `secret_key_base: "null"`).

# 2.1.1

* Security: the Rails credential files were world-readable (0644). `shared/config/database.yml`, `shared/config/secrets.yml` and `current/config/storage.yml` under `/home/deploy/consul` are now `root:wheel` 0640 (readable by the `deploy` user that runs Puma, delayed_job and rake), and `current/db/seeds.rb`, which holds the initial admin password, is now 0640. The credential files under `/opt/oe/patterns/` (database and instance secrets) are now root-only (0600, directory 0700). Existing stacks get the fix when the update replaces the instance
* Rebuild the AMI with current Debian 13 security updates (Consul Democracy stays at 2.6.1, the latest release)
* Upgrade aws-marketplace-utilities provisioning scripts 1.11.0 -> 1.14.0 (no change to the Debian 13 scripts)
* Upgrade oe-patterns-cdk-common 4.7.0 -> 4.11.0: the ASG system log group (boot and OS logs: cloud-init, syslog, auth.log) now keeps events for 90 days instead of 2 years. On stack update CloudFormation changes the retention in place, and CloudWatch then expires system log events older than 90 days. The app log group keeps 2 years. No other resource changes (this stack uses no ElastiCache)
* Bump versioned AMI parameter to `AsgAmiIdv211`

# 2.1.0

* Base image is now Debian 13 (trixie) instead of Ubuntu 24.04: Debian provides free security updates for the full package set
* The default SSH user is now `admin` (was `ubuntu`)
* Upgrade Consul Democracy 2.5.1 -> 2.6.1 (security fixes GHSA-2pw4-qvrc-x3x6 and GHSA-mm75-58x9-2hxg; Rails 8.0, Ruby 3.4, Node.js 22)
* Run `bin/rake consul:execute_release_tasks` after migrations and seeds on every boot, so an existing stack moved to a new AMI gets upstream's per-release upgrade steps (2.6.0 adds `votes:remove_duplicate_votes`); all the tasks are idempotent
* The AMI build now fails if the installer's `roles/rails/tasks/main.yml` changes enough to misalign the line-number cut used to build `rails_boot`, so the error shows at build time instead of first boot
* Upgrade oe-patterns-cdk-common 4.5.2 -> 4.7.0: Aurora PostgreSQL 15.13 -> 15.19 (15.13 reaches end of standard support 2026-12-31). The stack update upgrades the cluster in place; the database is offline for a few minutes, so run it in a maintenance window.
* devenv 2.8.3 -> 2.8.7
* Bump versioned AMI parameter to `AsgAmiIdv210`
# 2.0.1

* Upgrade Consul Democracy to 2.5.1 (from 2.5.0) - dependency-only patch release (gem/npm bumps), no Ruby/Node/Rails version changes
* Upgrade aws-marketplace-utilities packer scripts to 1.10.3 (from 1.10.0) - picks up an EFS-utils build reliability fix (cmake/golang-go/rustup toolchain)
* Introduce versioned AMI parameter `AsgAmiIdv201` (from `AsgAmiIdv200`)
* Fix `Dockerfile` missing `test/integration/requirements.txt` install - `make test-integration` had no pytest available
* Fix `docker-compose.yml` not passing `TEST_BASE_URL`/`TEST_STACK_NAME` through to the container, so integration test overrides were silently ignored

# 2.0.0

* Upgrade Consul Democracy to 2.5.0 (from 2.2.0)
  * Ruby 3.2.4 to 3.3.11
  * Node.js 18 to 20
  * Rails 7.0 to 7.2
  * AI/LLM translation support added upstream (not enabled by default)
* Upgrade Ubuntu 22.04 to 24.04
* Upgrade OE Common Constructs to 4.5.1 (from 3.20.0)
  * Upgrade Aurora PostgreSQL to 15.13 (was 15.4) *causes downtime during upgrade*
* Upgrade aws-cdk-lib to 2.225.0 (from 2.120.0)
* Upgrade OE devenv to 2.8.3 (from 2.5.3)
* Migrate to AWS Marketplace Catalog API submission (replaces PLF spreadsheet)
* Rebrand to "Consul Democracy on AWS by FOSSonCloud"
* Introduce versioned AMI parameter (`AsgAmiIdv200`)
* Add taskcat regression tests and pytest integration test scaffold
* Fix `consul/installer` clone URL to canonical `consuldemocracy/installer`

# 1.0.1

* Adding link to product

# 1.0.0

* Initial development
