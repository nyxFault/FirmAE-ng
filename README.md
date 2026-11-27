# FirmAE-ng

> Fork of [FirmAE](https://github.com/pr0v3rbs/FirmAE) focused on **Kali / modern
> Linux** setup, clearer docs, and a friendlier colorful CLI.  
> *Towards Large-Scale Emulation of IoT Firmware for Dynamic Analysis*

Fully automated **firmware emulation** and vulnerability analysis for IoT devices
(wireless routers, IP cameras, and similar). FirmAE builds on
[Firmadyne](https://github.com/firmadyne/firmadyne) and raises the emulation
success rate from ~16% to ~79% using five arbitration techniques, evaluated on
1,124 images from eight vendors.

A companion dynamic analyzer infers web-service details from the filesystem and
kernel logs; on successfully emulated images it helped discover 12 new 0-days
affecting 23 devices.

> **Paper:** [ACSAC 2020](https://syssec.kaist.ac.kr/pub/2020/kim_acsac2020.pdf) ·
> Research by [SysSec Lab](https://syssec.kr) at KAIST

---

## Requirements

Tested upstream on **Ubuntu 20.04**. Also works on **Kali** and other modern
Debian-based systems with a few package differences (see below).

| Need | Notes |
|------|--------|
| Root / sudo | Emulation needs TAP devices, loop mounts, QEMU |
| PostgreSQL | Stores extraction metadata (`firmadyne` / `firmware`) |
| QEMU | `qemu-system-arm`, `qemu-system-mips`, … |
| `tunctl` | Historically from `uml-utilities` |

### Kali / modern Linux note

`uml-utilities` was **removed from kali-rolling** (late 2025). FirmAE still needs
`tunctl` for TAP networking. Install **`vde2`** instead and link:

```bash
sudo apt install -y vde2
sudo ln -sf "$(command -v vde_tunctl)" /usr/bin/tunctl
```

`install.sh` and `finish-setup.sh` do this automatically when `uml-utilities` is
missing. Prefer `/usr/bin/tunctl` — sudo’s `secure_path` often skips `/usr/local/bin`.

---

## Install

```bash
git clone --recursive https://github.com/nyxFault/FirmAE-ng
cd FirmAE-ng
./download.sh          # kernels / binaries
./install.sh           # packages, QEMU, binwalk, DB, Python deps
sudo ./finish-setup.sh # Kali/idempotent DB + tunctl + leftover deps
```

Upstream tree: [pr0v3rbs/FirmAE](https://github.com/pr0v3rbs/FirmAE) if you prefer vanilla install steps.

Then start the database whenever you begin a session:

```bash
./init.sh
```

---

## Modes

| Flag | Name | Behavior |
|------|------|----------|
| `-c` / `--check` | Check | Emulate; verify ping + web; **quit** |
| `-a` / `--analyze` | Analyze | Emulate; run built-in analyzers; quit |
| `-r` / `--run` | Run | Emulate and **keep QEMU running** (manual web/SSH testing) |
| `-d` / `--debug` | Debug | Same as run, plus firmadyne helpers: socat serial, `nc` **:31337**, telnet **:31338**; drops into `debug.py` |
| `-b` / `--boot` | Boot debug | Kernel boot debug via QEMU gdbstub `:1234` |

```bash
sudo ./run.sh <mode> <brand> <firmware|firmware_directory>
```

Brand examples: `dlink`, `netgear`, `tp-link` / `tplink`, or `auto` (infer from path/DB).

- **`-c`** — smoke-test that the image boots and the web UI answers, then tear down.
- **`-r`** — leave the guest up for browsers/`curl`/SSH; does **not** by itself open a root shell.
- **`-d`** — for a guest root shell / interactive debugger (see [Debug / root shell](#debug--root-shell)).

---

## Quick start

### DIR-868L (D-Link demo)

```bash
mkdir -p firmwares
wget -O firmwares/DIR-868L_fw_revB_2-05b02_eu_multi_20161117.zip \
  https://github.com/pr0v3rbs/FirmAE/releases/download/v1.0/DIR-868L_fw_revB_2-05b02_eu_multi_20161117.zip

# Check (extract → network → web probe, then quit)
sudo ./run.sh -c dlink firmwares/DIR-868L_fw_revB_2-05b02_eu_multi_20161117.zip

# Keep guest alive for manual testing
sudo ./run.sh -r dlink firmwares/DIR-868L_fw_revB_2-05b02_eu_multi_20161117.zip
```

After boot, LAN IP is typically `192.168.0.1`. Bypass local proxy env vars:

```bash
curl --noproxy '*' http://192.168.0.1/
```

Default web UI credentials: **Admin** / *(blank password)*. Give httpd a minute after QEMU starts.

### Archer C7 (TP-Link)

Place an unencrypted / squashfs-bearing C7 image under `firmwares/` (example name):

```bash
sudo ./run.sh -c tplink firmwares/Archer_C7_V5_1.3.1_Build_20260821.zip
sudo ./run.sh -r tplink firmwares/Archer_C7_V5_1.3.1_Build_20260821.zip
```

LAN IP is often `192.168.1.1`:

```bash
curl --noproxy '*' http://192.168.1.1/
```

#### Language tip (C7 Russian → English)

Some C7 builds default the UI to Russian (`/etc/config/locale` → `ru_RU`). Hard-refresh
the page after boot, or force English via the LuCI locale API:

```bash
curl --noproxy '*' -X POST \
  'http://192.168.1.1/cgi-bin/luci/;stok=/locale?form=lang' \
  --data 'operation=write&locale=en_US'
```

Then refresh again (or use **Language → English** in the UI).

---

## Debug / root shell

`-r` keeps QEMU up for web testing; it does **not** open a firmadyne root shell.
For interactive guest access, stop the `-r` session (Ctrl+C), then re-run in **debug** mode:

```bash
# Stop any active -r emulation first, then:
sudo ./run.sh -d tplink firmwares/Archer_C7_V5_1.3.1_Build_20260821.zip
```

When the debugger menu appears (or if you already know the IID from `scratch/<IID>/`):

```bash
./debug.py <IID>
# or connect directly (IP from scratch/<IID>/ip):
nc <IP> 31337
telnet <IP> 31338
```

Menu option **2** / `nc` / telnet talk to `/firmadyne/sh` as root when those helpers are listening.

### When 31337 / 31338 are down

Some guests (e.g. certain Archer C7 images) do not keep the firmadyne netcat/telnet helpers
up even under `-d`. Fallbacks:

```bash
# Guest SSH (algorithms may need relaxing on modern OpenSSH clients)
ssh -o HostKeyAlgorithms=+ssh-rsa -o PubkeyAcceptedAlgorithms=+ssh-rsa admin@<IP>

# QEMU serial console (IID from scratch/)
sudo socat -,raw,echo=0 UNIX-CONNECT:/tmp/qemu.<IID>.S1
```

`./debug.py` uses the system `telnet` binary and raw sockets — it does **not** need the
deprecated stdlib `telnetlib` / a working `telnetlib3` import to reach the shell menu.

---

## CloudFW / encrypted firmware

Stock FirmAE can only emulate images that **extract to a usable Linux rootfs**
(squashfs/UBI/etc.). Many recent TP-Link updates (e.g. **Archer AX21** and other
Wi‑Fi 6/7 CloudFW builds with `fw-type:Cloud` and no extractable `hsqs`) **will not
unpack** — `run.sh` fails at extraction even when your install is healthy.

Prefer older open layouts (DIR-868L, many C7/A7/AX53-style squashfs images) to validate
the toolchain. Encrypted/cloud images need a decrypted rootfs (or another unpacker)
before FirmAE can help.

---

## Arbitration toggles

Five arbitration switches live at the top of `firmae.config`:

```sh
FIRMAE_BOOT=true
FIRMAE_NET=true
FIRMAE_NVRAM=true
FIRMAE_KERNEL=true
FIRMAE_ETC=true
```

With `FIRMAE_ETC=true`, timeouts are longer (better success, slower runs).

---

## Docker

```bash
./docker-init.sh
./docker-helper.py -ec <brand> <firmware>   # check only
./docker-helper.py -ea <brand> <firmware>   # check + analyze
./docker-helper.py -ed <firmware>           # debug after success
```

`<firmware>` may be a file listing image paths — see
[./examples/test.list](./examples/test.list).

---

## Troubleshooting

| Symptom | Fix |
|---------|-----|
| `bash-static` / empty `cp` failure in `makeImage` | `sudo apt install -y bash-static busybox-static` (or place static bash at `binaries/bash-static`) |
| `tunctl: command not found` under sudo | Install `vde2`, symlink `vde_tunctl` → `/usr/bin/tunctl` (see Kali note) |
| `e2fsck` / loop device errors after failed runs | Clean IID (`sudo -E ./scripts/delete.sh <IID>` with `PGPASSWORD=firmadyne`); FirmAE-ng’s `makeImage.sh` e2fscks while the partition is still mapped to avoid flaky Kali re-attach |
| PostgreSQL / `firmadyne` connection errors | `./finish-setup.sh` then `./init.sh` |
| Ping works, curl fails / empty page | Wait for httpd after `-r`/`-d` boot; use `curl --noproxy '*' http://<ip>/` |
| `uml-utilities` apt failure on Kali | Expected — `install.sh` / `finish-setup.sh` fall back to `vde2` |
| Broken / odd `pip` after system Python upgrades | Optional — reinstall user pip or use `python3 -m pip`; not required for `debug.py` shell access |
| Extraction fail on AX21 / similar | Likely CloudFW / encrypted — see [CloudFW](#cloudfw--encrypted-firmware); try DIR-868L or a squashfs C7 to verify the stack |
| Colors unwanted / CI logs | Set `NO_COLOR=1` or redirect stdout (non-TTY → plain text) |

Scratch logs for a given image ID live under `scratch/<IID>/` (`makeImage.log`,
`makeNetwork.log`, `ip`, `result`, …).

---

## Evaluation & data

- Emulation results (spreadsheet):
  [view](https://docs.google.com/spreadsheets/d/1dbKxr_WOZ7UmneOogug1Zykj1erpfk-GzRNni8DjroI/edit?usp=sharing)
- Dataset:
  [download](https://drive.google.com/file/d/1hdm75NVKBvs-eVH9rKb5xfgryNSnsg_8/view?usp=sharing)

---

## CVEs found with FirmAE

### ASUS
- [CVE-2019-20082](https://github.com/pr0v3rbs/CVE/tree/master/CVE-2019-20082)

### Belkin
- [Belkin01](https://github.com/pr0v3rbs/CVE/tree/master/Belkin01)

### D-Link
- [CVE-2018-20114](https://github.com/pr0v3rbs/CVE/tree/master/CVE-2018-20114)
- [CVE-2018-19986](https://github.com/pr0v3rbs/CVE/tree/master/CVE-2018-19986%20-%2019990#cve-2018-19986---hnap1setroutersettings)
- [CVE-2018-19987](https://github.com/pr0v3rbs/CVE/tree/master/CVE-2018-19986%20-%2019990#cve-2018-19987---hnap1setaccesspointmode)
- [CVE-2018-19988](https://github.com/pr0v3rbs/CVE/tree/master/CVE-2018-19986%20-%2019990#cve-2018-19988---hnap1setclientinfodemo)
- [CVE-2018-19989](https://github.com/pr0v3rbs/CVE/tree/master/CVE-2018-19986%20-%2019990#cve-2018-19989---hnap1setqossettings)
- [CVE-2018-19990](https://github.com/pr0v3rbs/CVE/tree/master/CVE-2018-19986%20-%2019990#cve-2018-19990---hnap1setwifiverifyalpha)
- [CVE-2019-6258](https://github.com/pr0v3rbs/CVE/tree/master/CVE-2019-6258)
- [CVE-2019-20084](https://github.com/pr0v3rbs/CVE/tree/master/CVE-2019-20084)

### TRENDNet
- [CVE-2019-11399](https://github.com/pr0v3rbs/CVE/tree/master/CVE-2019-11399)
- [CVE-2019-11400](https://github.com/pr0v3rbs/CVE/tree/master/CVE-2019-11400)

---

## Authors

[SysSec Lab](https://syssec.kr) at KAIST:

- [Mingeun Kim](https://pr0v3rbs.blogspot.kr/)
- [Dongkwan Kim](https://0xdkay.me/)
- [Eunsoo Kim](https://hahah.kim)
- Suryeon Kim
- [Yeongjin Jang](https://www.unexploitable.systems/)
- [Yongdae Kim](https://syssec.kaist.ac.kr/~yongdaek/)

## Citation

```bibtex
@inproceedings{kim:2020:firmae,
  author = {Mingeun Kim and Dongkwan Kim and Eunsoo Kim and Suryeon Kim and Yeongjin Jang and Yongdae Kim},
  title = {{FirmAE}: Towards Large-Scale Emulation of IoT Firmware for Dynamic Analysis},
  booktitle = {Annual Computer Security Applications Conference (ACSAC)},
  year = 2020,
  month = dec,
  address = {Online}
}
```
