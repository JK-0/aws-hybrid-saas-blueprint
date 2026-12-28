#!/usr/bin/env bash
# Runs "/opt/app/bin/deploy <commit>" on a server through Systems Manager and
# waits for the result. Needs no SSH key and no inbound port.
# Usage: ssm-deploy.sh <instance-id> <commit-sha>
set -euo pipefail

instance_id=${1:?instance ID}
commit=${2:?commit SHA}

# The value ends up in a root shell on the server, so accept nothing but a SHA.
[[ $commit =~ ^[0-9a-f]{40}$ ]] || { echo "Not a full commit SHA: $commit" >&2; exit 2; }

command_id=$(aws ssm send-command \
  --instance-ids "$instance_id" \
  --document-name AWS-RunShellScript \
  --comment "deploy $commit" \
  --parameters "commands=['sudo -u app /opt/app/bin/deploy $commit && systemctl restart app-web']" \
  --query Command.CommandId --output text)
echo "SSM command: $command_id"

for _ in {1..120}; do
  sleep 5
  status=$(aws ssm get-command-invocation --instance-id "$instance_id" --command-id "$command_id" \
    --query Status --output text 2>/dev/null || echo Pending)
  case $status in
    Pending | InProgress | Delayed) ;;
    *) break ;;
  esac
done

aws ssm get-command-invocation --instance-id "$instance_id" --command-id "$command_id" \
  --query '[StandardOutputContent, StandardErrorContent]' --output text
echo "Status: $status"
[[ $status == Success ]]
