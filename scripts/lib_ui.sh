#!/bin/bash
# Shared ANSI color / logging helpers for FirmAE user-facing scripts.
# Colors degrade gracefully when stdout is not a TTY or NO_COLOR is set.
# Safe to source multiple times.

if [ -n "${FIRMAE_UI_LOADED:-}" ]; then
  return 0 2>/dev/null || true
fi
FIRMAE_UI_LOADED=1

firmae_ui_init() {
  if [ -n "${NO_COLOR:-}" ] || [ ! -t 1 ]; then
    FIRMAE_USE_COLOR=0
  else
    FIRMAE_USE_COLOR=1
  fi

  if [ "${FIRMAE_USE_COLOR}" -eq 1 ]; then
    C_RESET=$'\033[0m'
    C_BOLD=$'\033[1m'
    C_DIM=$'\033[2m'
    C_RED=$'\033[31m'
    C_GREEN=$'\033[32m'
    C_YELLOW=$'\033[33m'
    C_BLUE=$'\033[34m'
    C_CYAN=$'\033[36m'
  else
    C_RESET= C_BOLD= C_DIM= C_RED= C_GREEN= C_YELLOW= C_BLUE= C_CYAN=
  fi
}

firmae_ui_init

ui_info()  { printf '%s[*]%s %s\n' "${C_CYAN}" "${C_RESET}" "$*"; }
ui_ok()    { printf '%s[+]%s %s\n' "${C_GREEN}" "${C_RESET}" "$*"; }
ui_warn()  { printf '%s[!]%s %s\n' "${C_YELLOW}" "${C_RESET}" "$*" >&2; }
ui_err()   { printf '%s[-]%s %s\n' "${C_RED}" "${C_RESET}" "$*" >&2; }
ui_step()  { printf '%s---- %s ----%s\n' "${C_DIM}" "$*" "${C_RESET}"; }
ui_mode()  { printf '%s[MODE]%s %s\n' "${C_YELLOW}" "${C_RESET}" "$*"; }
ui_iid()   { printf '%s[IID]%s %s\n' "${C_BLUE}" "${C_RESET}" "$*"; }

ui_banner() {
  printf '%s\n' "${C_BOLD}${C_CYAN}FirmAE${C_RESET}${C_DIM} — firmware emulation & analysis${C_RESET}"
}

ui_usage_run() {
  local prog="${1:-./run.sh}"
  ui_banner
  echo
  printf '%sUsage:%s %s <mode> <brand> <firmware|firmware_directory>\n' "${C_BOLD}" "${C_RESET}" "${prog}"
  echo
  printf '%sModes%s (use one):\n' "${C_BOLD}" "${C_RESET}"
  printf '  %s-c, --check%s     Check network reachability and web access, then quit\n' "${C_GREEN}" "${C_RESET}"
  printf '  %s-a, --analyze%s   Emulate and run the built-in vulnerability analyzer, then quit\n' "${C_GREEN}" "${C_RESET}"
  printf '  %s-r, --run%s       Run emulation and keep it alive (for manual testing)\n' "${C_GREEN}" "${C_RESET}"
  printf '  %s-d, --debug%s     User-level debug (socat / nc:31337 / telnet:31338)\n' "${C_GREEN}" "${C_RESET}"
  printf '  %s-b, --boot%s      Kernel boot debug via QEMU gdbstub (:1234)\n' "${C_GREEN}" "${C_RESET}"
  echo
  printf '%sExample%s (DIR-868L):\n' "${C_BOLD}" "${C_RESET}"
  printf '  sudo %s -c dlink firmwares/DIR-868L_fw_revB_2-05b02_eu_multi_20161117.zip\n' "${prog}"
  printf '  sudo %s -r dlink firmwares/DIR-868L_fw_revB_2-05b02_eu_multi_20161117.zip\n' "${prog}"
  echo
  printf "%sTip:%s after -r, try:  curl --noproxy '*' http://192.168.0.1/\n" "${C_DIM}" "${C_RESET}"
}
