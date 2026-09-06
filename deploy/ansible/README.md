# Ansible: multi-user Archon server

Deploys one Archon server over Docker Compose: PostgreSQL, Caddy with automatic
HTTPS, web login restricted to an email allowlist, and optionally GitHub App
mode so each user's commits and comments attribute to the human.

This is a community deployment recipe. Archon's maintained deployment surface is
the Compose file at the repository root, and this playbook drives it rather than
replacing it — see `.archon/direction.md` on deployment recipes.

## What one install is, and is not

One install serves **one** operator or client. Several humans can share it, each
with their own login and credentials. That is multi-user, not multi-tenant: to
serve a second client, run a second server.

Archon has an **identity** boundary, not a permission system. Every account that
exists can run every workflow on every registered project. The email allowlist is
therefore the whole access-control story, and the list of people you trust with
the server. Keep it short.

## Requirements

**Target**: 2 vCPU and 4 GB RAM upward, reachable over SSH as root or a sudo
user, running either

- Debian or Ubuntu, or
- a RHEL-family distribution: RHEL, Rocky, AlmaLinux, CentOS Stream, Fedora.

Anything else stops the run with a clear message rather than half-configuring
the host.

A DNS A record must already point at the server. Caddy requests a Let's Encrypt
certificate on the first run, and that fails if DNS has not propagated.

**Control node**: Ansible has no Windows control node, so `run.ps1` runs it
inside a Linux container instead. It needs Docker Desktop, and nothing else
installed. On Linux and macOS, use `run.sh` for the same containerised path or
run `ansible-playbook` natively.

## Use

Prepare the inventory once:

```bash
cp inventory/hosts.example.yml             inventory/hosts.yml
cp inventory/group_vars/archon.example.yml inventory/group_vars/archon.yml
# edit both: at minimum archon_domain and archon_allowed_emails
```

Then, from Windows:

```powershell
cd deploynsible
.un.ps1                  # everything
.un.ps1 preflight.yml    # only the checks
.un.ps1 configure.yml    # only settings, then restart
.un.ps1 --check --diff   # dry run
```

From Linux or macOS, `./run.sh` takes the same arguments. With Ansible already
installed, `ansible-galaxy collection install -r requirements.yml` then
`ansible-playbook site.yml` works directly.

Re-run any of them at any time. They are idempotent.

## The three phases

`site.yml` is only an ordered import of three playbooks, each usable on its own.

| Playbook | Does | Re-run it when |
| --- | --- | --- |
| `preflight.yml` | Verifies distribution, init system, architecture, disk, memory, DNS and outbound access. Changes nothing. | Before anything, or to diagnose a host |
| `install.yml` | Host packages, default-deny firewall, swap, Docker Engine. | Rarely, once a server is built |
| `configure.yml` | Checkout, secrets, `.env`, `Caddyfile`, then Compose up and health check. | Every settings change, the allowlist included |

Splitting them this way keeps the read-only checks genuinely read-only, and
means changing the allowlist never touches the host's packages or firewall.

Every role declares its inputs in `meta/argument_specs.yml`, so a missing
`archon_allowed_emails`, an unknown `archon_github_mode` or a mistyped number
fails on the first task with a message naming the variable, instead of part-way
through a deploy.

### SSH host keys on the containerised path

Your `~/.ssh` is mounted **read-only**, so the container cannot record a host
key it has never seen and the first connection to a new server fails. Connect
once from your own shell (`ssh root@your-server`) to accept the key, then re-run.
That is host-key checking working, not a bug — do not disable it.

## After the first run

Provisioning ends where human authorization begins. These steps are interactive
by design, one per person, and no playbook can do them for you:

1. Open `https://<your domain>` and register with an allowlisted address.
2. In Settings, connect an AI provider. Runs execute on the credentials of
   whoever starts them, so each user connects their own.
3. In App mode, connect GitHub from the same page.

## Secrets

Generated on the server on the first run and reused on every later run. Two of
them must never be rotated casually: `TOKEN_ENCRYPTION_KEY` invalidates every
stored user credential, and `BETTER_AUTH_SECRET` invalidates every live session.
They live in `/opt/archon/.env`, readable by root only. Back that file up.

## Changing who may sign up

Edit `archon_allowed_emails` and re-run `configure.yml`.

Removing an address prevents new signups. It does **not** revoke an existing
account, and an active session stays valid until it expires. To revoke for real,
delete the person's rows on the server:

```bash
docker compose -f /opt/archon/docker-compose.yml exec postgres \
  psql -U postgres -d remote_coding_agent \
  -c "DELETE FROM remote_agent_auth_user WHERE email = 'them@example.com';"
```

Sessions and stored credentials cascade from that row.

## RHEL specifics

Three differences are handled for you, and are worth knowing if you adapt the
kit:

- **Podman is removed first.** It ships by default, provides a conflicting
  `docker` command and its own `runc`, and Docker Engine will not install
  beside it.
- **firewalld replaces ufw**, with `443/udp` opened explicitly because the
  built-in `https` service covers TCP only and Caddy serves HTTP/3 over QUIC.
- **The data directory is relabelled `container_file_t`.** The root compose file
  bind-mounts it without a `:z` label, so under enforcing SELinux the container
  would be denied every write. The kit labels the directory instead of patching
  the upstream compose file.

## Two hardening choices this kit makes

The rendered `Caddyfile` is deliberately stricter than the example at the
repository root, which targets a solo install where neither risk exists.

**`X-Archon-User` is stripped from every inbound request.** Archon trusts that
header to name the current user as a reverse-proxy fallback, and the trust stays
armed whenever web login or per-user GitHub is on. A forged header would let an
outsider read or disconnect another user's GitHub connection.

**`/internal/*` returns 404.** That endpoint issues live GitHub App installation
tokens. In a container the app binds all interfaces, so Archon refuses to start
in App mode unless the operator acknowledges that the proxy blocks the path.
This kit sets that acknowledgement, which is only sound because the Caddyfile
above blocks it and the app container publishes no port to the host. If you
replace the proxy, keep both properties.

## What is not here

No identity provider. Better Auth is email and password against the allowlist.
For LDAP, OIDC or SAML, put an authentication proxy in front of Caddy and let it
set `X-Archon-User` — and then remove the `request_header` line that strips it,
since the proxy becomes the thing you trust.
