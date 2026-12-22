#!/usr/bin/env bash
# DEvM - linux/install-linux-tools.sh
# Installs ONLY allowlisted apt packages (official Ubuntu repositories), after confirmation.
#
# Usage: ./install-linux-tools.sh [--dry-run] [--yes] package [package...]
# Allowed packages: openssh-client ansible git curl ca-certificates unzip jq
set -euo pipefail

ALLOWED=(openssh-client ansible git curl ca-certificates unzip jq)
DRY=0; YES=0; PKGS=()

for arg in "$@"; do
  case "$arg" in
    --dry-run) DRY=1 ;;
    --yes) YES=1 ;;
    -h|--help) sed -n '2,6p' "$0"; exit 0 ;;
    -*) echo "Unknown option: $arg" >&2; exit 2 ;;
    *) PKGS+=("$arg") ;;
  esac
done

[ "${#PKGS[@]}" -gt 0 ] || { echo "No packages given." >&2; exit 2; }

for p in "${PKGS[@]}"; do
  if ! [[ "$p" =~ ^[a-z0-9][a-z0-9+.-]+$ ]]; then echo "Invalid package name: $p" >&2; exit 2; fi
  ok=0
  for a in "${ALLOWED[@]}"; do [ "$p" = "$a" ] && ok=1; done
  [ "$ok" -eq 1 ] || { echo "Package not in allowlist: $p" >&2; exit 2; }
done

echo "Planned: sudo apt-get install ${PKGS[*]}"
if [ "$DRY" -eq 1 ]; then
  apt-get install --simulate "${PKGS[@]}" || true
  echo "Dry run: nothing installed."; exit 0
fi

if [ "$YES" -ne 1 ]; then
  read -r -p "Proceed? Type 'yes': " answer
  [ "$answer" = "yes" ] || { echo "Cancelled."; exit 0; }
fi

sudo apt-get install -y "${PKGS[@]}"

for p in "${PKGS[@]}"; do
  if dpkg -s "$p" >/dev/null 2>&1; then echo "Verified: $p installed"; else echo "FAILED to verify: $p" >&2; exit 1; fi
done
