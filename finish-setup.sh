#!/bin/bash
# Complete FirmAE setup pieces that install.sh left incomplete on Kali.
set -e
cd "$(dirname "$0")"

# shellcheck source=scripts/lib_ui.sh
source ./scripts/lib_ui.sh

TARGET_USER="${SUDO_USER:-$USER}"

ui_banner
ui_info "Creating firmadyne DB (idempotent)..."
# Kali/glibc upgrades can leave template DBs with a collation version mismatch.
sudo -u postgres psql -c "ALTER DATABASE postgres REFRESH COLLATION VERSION;" || true
sudo -u postgres psql -c "ALTER DATABASE template1 REFRESH COLLATION VERSION;" || true
sudo -u postgres psql -tc "SELECT 1 FROM pg_roles WHERE rolname='firmadyne'" | grep -q 1 \
  || sudo -u postgres psql -c "CREATE USER firmadyne WITH PASSWORD 'firmadyne' CREATEDB;"
sudo -u postgres psql -tc "SELECT 1 FROM pg_database WHERE datname='firmware'" | grep -q 1 \
  || sudo -u postgres createdb -O firmadyne firmware
sudo -u postgres psql -d firmware -c '\dt' | grep -q brand \
  || sudo -u postgres psql -d firmware < ./database/schema
ui_ok "Database schema ready"

ui_info "Ensuring postgres listens for docker/host..."
grep -q "172.17.0.1" /etc/postgresql/*/main/postgresql.conf \
  || echo "listen_addresses = '172.17.0.1,127.0.0.1,localhost'" | sudo -u postgres tee -a /etc/postgresql/*/main/postgresql.conf
grep -q "172.17.0.1/24" /etc/postgresql/*/main/pg_hba.conf \
  || echo "host all all 172.17.0.1/24 trust" | sudo tee -a /etc/postgresql/*/main/pg_hba.conf

ui_info "Installing missing packages (kpartx; tunctl via vde2 on Kali)..."
# uml-utilities was removed from kali-rolling (2025-11); FirmAE needs tunctl.
# vde2 provides a CLI-compatible vde_tunctl; symlink it as tunctl.
sudo apt-get install -y kpartx vde2
if ! command -v tunctl >/dev/null 2>&1; then
  if command -v vde_tunctl >/dev/null 2>&1; then
    ui_info "Linking tunctl -> vde_tunctl in /usr/bin (sudo secure_path skips /usr/local/bin on some Kali setups)..."
    sudo ln -sf "$(command -v vde_tunctl)" /usr/bin/tunctl
  else
    ui_warn "No tunctl or vde_tunctl found; TAP networking will fail."
  fi
fi

ui_info "Configuring docker group for ${TARGET_USER}..."
sudo groupadd -f docker
sudo usermod -aG docker "$TARGET_USER"
sudo systemctl restart postgresql || sudo service postgresql restart

ui_info "Python extras used by FirmAE extractor/helpers..."
# liblzo2-dev headers are required to build python-lzo (used by ubi_reader for UBI images).
# DIR-868L / typical squashfs demos do not need this; failure here is non-fatal.
sudo apt-get install -y build-essential liblzo2-dev
pip_ok=1
if ! python3 -m pip install --user --break-system-packages cstruct 2>/dev/null; then
  sudo python3 -m pip install --break-system-packages cstruct || pip_ok=0
fi
if ! python3 -m pip install --user --break-system-packages python-lzo ubi_reader 2>/dev/null; then
  if ! sudo python3 -m pip install --break-system-packages python-lzo ubi_reader; then
    ui_warn "python-lzo / ubi_reader install failed (optional; needed only for UBI firmware)."
    echo "    Fix later: sudo apt-get install -y liblzo2-dev && sudo python3 -m pip install --break-system-packages python-lzo ubi_reader" >&2
  fi
fi
if [ "$pip_ok" -eq 0 ]; then
  ui_warn "cstruct install failed; extractor helpers may be incomplete."
fi

ui_info "Verifying DB..."
PGPASSWORD=firmadyne psql -h 127.0.0.1 -U firmadyne -d firmware -c '\dt'

ui_ok "Done. Next steps:"
echo "    newgrp docker   # or re-login for docker group"
echo "    ./init.sh"
echo "    sudo ./run.sh -c dlink firmwares/DIR-868L_fw_revB_2-05b02_eu_multi_20161117.zip"
