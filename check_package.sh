#!/usr/bin/env bash
# Asks the running service about one package, using live PyPI data.
# Run:  sudo bash check_package.sh flask 2.0.1
set -euo pipefail

if [ "$(id -u)" -ne 0 ] || [ "$#" -ne 2 ]; then
  echo "Usage: sudo bash check_package.sh PACKAGE VERSION"
  exit 1
fi

# shellcheck source=/dev/null
source /etc/pkgcheck/app.env

# The token goes in through a pipe, so it does not show up in "ps aux".
printf 'X-API-Token: %s\n' "$API_TOKEN" |
  curl --silent --show-error --max-time 15 --header @- \
    "http://127.0.0.1:$APP_PORT/check?package=$1&version=$2"
