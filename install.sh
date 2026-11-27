#!/bin/bash

sudo apt update
sudo apt install -y curl wget tar git ruby python3 python3-pip bc build-essential libglib2.0-dev
sudo python3 -m pip install --upgrade pip
sudo python3 -m pip install coloredlogs

# for docker
sudo apt install -y docker.io
sudo groupadd docker
sudo usermod -aG docker $USER

# postgresql
sudo apt install -y postgresql
sudo /etc/init.d/postgresql restart
sudo -u postgres bash -c "psql -c \"CREATE USER firmadyne WITH PASSWORD 'firmadyne';\""
sudo -u postgres createdb -O firmadyne firmware
sudo -u postgres psql -d firmware < ./database/schema
echo "listen_addresses = '172.17.0.1,127.0.0.1,localhost'" | sudo -u postgres tee --append /etc/postgresql/*/main/postgresql.conf
echo "host all all 172.17.0.1/24 trust" | sudo -u postgres tee --append /etc/postgresql/*/main/pg_hba.conf

sudo apt install -y libpq-dev
python3 -m pip install psycopg2 psycopg2-binary

# uml-utilities provides tunctl; removed from Kali rolling — fall back to vde2's vde_tunctl
sudo apt install -y busybox-static bash-static fakeroot dmsetup kpartx netcat-openbsd nmap python3-psycopg2 snmp util-linux vlan
sudo apt install -y uml-utilities || {
  echo "[!] uml-utilities unavailable; installing vde2 and linking tunctl -> vde_tunctl"
  sudo apt install -y vde2
  if ! command -v tunctl >/dev/null 2>&1 && command -v vde_tunctl >/dev/null 2>&1; then
    sudo ln -sf "$(command -v vde_tunctl)" /usr/bin/tunctl
  fi
}

# for binwalk
wget https://github.com/ReFirmLabs/binwalk/archive/refs/tags/v2.3.4.tar.gz && \
  tar -xf v2.3.4.tar.gz && \
  cd binwalk-2.3.4 && \
  sed -i 's/^install_ubireader//g' deps.sh && \
  sed -i 's/^REQUIRED_UTILS="wget tar python"/REQUIRED_UTILS="wget tar python3"/g' deps.sh && \
  echo y | ./deps.sh && \
  sudo python3 setup.py install
sudo apt install -y mtd-utils gzip bzip2 tar arj lhasa p7zip p7zip-full cabextract fusecram cramfsswap squashfs-tools sleuthkit default-jdk cpio lzop lzma srecord zlib1g-dev liblzma-dev liblzo2-dev unzip

cd - # back to root of project

sudo cp core/unstuff /usr/local/bin/

# liblzo2-dev (above) must be present before building python-lzo.
# ubi_reader/python-lzo are optional (UBI images only); squashfs demos like DIR-868L do not need them.
python3 -m pip install --break-system-packages cstruct
python3 -m pip install --break-system-packages python-lzo ubi_reader || {
  echo "[!] python-lzo / ubi_reader failed (optional UBI support). Continuing."
  echo "    Fix: sudo apt-get install -y liblzo2-dev && python3 -m pip install --break-system-packages python-lzo ubi_reader"
}
sudo apt install -y python3-magic openjdk-8-jdk unrar

# for analyzer, initializer
sudo apt install -y python3-bs4
wget https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb
sudo dpkg -i google-chrome-stable_current_amd64.deb; sudo apt -fy install
rm google-chrome-stable_current_amd64.deb
python3 -m pip install -r ./analyses/routersploit/requirements.txt
cd ./analyses/routersploit && patch -p1 < ../routersploit_patch && cd -

# install FirmAE's pinned python deps last so they win over routersploit's
# older pins (e.g. requests==2.21.0, which would otherwise downgrade urllib3)
python3 -m pip install -r ./requirements.txt

# for qemu
sudo apt install -y qemu-system-arm qemu-system-mips qemu-system-x86 qemu-utils

if ! test -e "./analyses/chromedriver"; then
    wget https://chromedriver.storage.googleapis.com/2.38/chromedriver_linux64.zip
    unzip chromedriver_linux64.zip -d ./analyses/
    rm -rf chromedriver_linux64.zip
fi
