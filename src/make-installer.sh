#!/bin/sh
# builds storm-install.sh: one file with everything inside
cd "$(dirname "$0")"
tar czf /tmp/storm-payload.tgz storm.py apps icon.svg
{
  echo '#!/bin/bash'
  echo '# Storm apps for Linux / Blank OS installer. Run:  bash storm-install.sh'
  echo 'PAYLOAD=$(mktemp -d); trap "rm -rf $PAYLOAD" EXIT'
  echo 'sed -n "/^__PAYLOAD__$/,\$p" "$0" | tail -n +2 | base64 -d | tar xzf - -C "$PAYLOAD"'
  cat install-body.sh
  echo 'exit 0'
  echo '__PAYLOAD__'
  base64 /tmp/storm-payload.tgz
} > storm-install.sh
chmod +x storm-install.sh
ls -la storm-install.sh
