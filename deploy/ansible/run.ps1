<#
.SYNOPSIS
  Run the Archon playbook from Windows.

.DESCRIPTION
  Ansible has no Windows control node, so this runs it inside a Linux container
  with the playbook and your SSH keys mounted read-only. Requires Docker Desktop.

.EXAMPLE
  .\run.ps1                       # full deploy
  .\run.ps1 --tags config         # re-render .env and Caddyfile only
  .\run.ps1 --check --diff        # dry run
#>
[CmdletBinding()]
param([Parameter(ValueFromRemainingArguments = $true)][string[]]$PlaybookArgs)

$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$sshDir = Join-Path $env:USERPROFILE '.ssh'

if (-not (Test-Path (Join-Path $here 'inventory/hosts.yml'))) {
    throw "inventory/hosts.yml is missing. Copy inventory/hosts.example.yml and edit it."
}
if (-not (Test-Path $sshDir)) {
    throw "No .ssh directory at $sshDir. The playbook connects over SSH key auth."
}

docker build -f (Join-Path $here 'Dockerfile.controller') -t archon-ansible "$here"
if ($LASTEXITCODE -ne 0) { throw 'Controller image build failed.' }

# The key is mounted read-only; the container never writes to your .ssh.
$dockerArgs = @(
    'run', '--rm', '-it',
    '-v', "${here}:/ansible",
    '-v', "${sshDir}:/root/.ssh:ro",
    'archon-ansible'
) + $PlaybookArgs

docker @dockerArgs
exit $LASTEXITCODE
