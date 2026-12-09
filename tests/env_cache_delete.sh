#!/bin/bash
#
# OPENVOXSERVER_ENABLE_ENV_CACHE_DEL_API lets any client with a valid
# certificate clear the environment cache, for example r10k after a deployment.
#
# Usage: tests/env_cache_delete.sh <image>

set -euo pipefail

image="$1"
container="env-cache-delete-$$"

main() {
  trap remove_container EXIT

  start_server
  create_client_certificate

  echo "A client without pp_cli_auth may clear the environment cache"
  expect 204 environment-cache
}

# expect <status> <endpoint>: send a DELETE to the admin API endpoint with the
# client certificate and compare the HTTP status.
expect() {
  local wanted="$1" endpoint="$2" got
  got=$(docker exec "$container" bash -c '
    ssldir=$(puppet config print ssldir)
    curl -s -o /dev/null -w "%{http_code}" -X DELETE \
      --resolve "$HOSTNAME:8140:127.0.0.1" \
      --cert "$ssldir/certs/client.pem" \
      --key "$ssldir/private_keys/client.pem" \
      --cacert "$ssldir/certs/ca.pem" \
      "https://$HOSTNAME:8140/puppet-admin-api/v1/$1"
  ' _ "$endpoint")

  if [ "$got" != "$wanted" ]; then
    echo "  FAILED: DELETE $endpoint returned $got, expected $wanted" >&2
    exit 1
  fi
  echo "  ok: DELETE $endpoint returned $got"
}

start_server() {
  docker run -d --name "$container" --hostname puppet -e USE_OPENVOXDB=false "$image" >/dev/null
  wait_for_server
}

wait_for_server() {
  for _ in $(seq 1 60); do
    if [ "$(docker exec "$container" curl -sk https://localhost:8140/status/v1/simple 2>/dev/null)" = running ]; then
      return 0
    fi
    sleep 5
  done
  echo "  FAILED: the server did not start" >&2
  docker logs "$container" >&2
  exit 1
}

# The server signs it without the pp_cli_auth extension.
create_client_certificate() {
  docker exec "$container" puppetserver ca generate --certname client >/dev/null
}

remove_container() {
  docker rm -f "$container" >/dev/null 2>&1 || true
}

main
