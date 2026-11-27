#!/bin/bash
# Start FirmAE dependencies (PostgreSQL).
set -e
cd "$(dirname "$0")"

# shellcheck source=scripts/lib_ui.sh
source ./scripts/lib_ui.sh

ui_banner
ui_info "Starting PostgreSQL..."
if command -v systemctl >/dev/null 2>&1; then
  sudo systemctl restart postgresql || sudo service postgresql restart
else
  sudo service postgresql restart
fi

ui_info "Waiting for database to become ready..."
sleep 5

if PGPASSWORD=firmadyne psql -h 127.0.0.1 -U firmadyne -d firmware -c 'SELECT 1' >/dev/null 2>&1; then
  ui_ok "Database ready (firmadyne@127.0.0.1/firmware)"
else
  ui_warn "Could not query firmware DB — run ./finish-setup.sh if this is a fresh install"
fi

ui_ok "Init complete. Example: sudo ./run.sh -c dlink firmwares/<firmware>.zip"
