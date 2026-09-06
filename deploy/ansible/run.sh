#!/usr/bin/env sh
# Linux/macOS equivalent of run.ps1. Use it when you would rather not install
# Ansible on the host; a native `ansible-playbook site.yml` works just as well.
set -eu
here=$(cd "$(dirname "$0")" && pwd)

[ -f "$here/inventory/hosts.yml" ] || {
  echo "inventory/hosts.yml is missing. Copy inventory/hosts.example.yml and edit it." >&2
  exit 1
}

docker build -f "$here/Dockerfile.controller" -t archon-ansible "$here"
exec docker run --rm -it \
  -v "$here:/ansible" \
  -v "$HOME/.ssh:/root/.ssh:ro" \
  archon-ansible "$@"
