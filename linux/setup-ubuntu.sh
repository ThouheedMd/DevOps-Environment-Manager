#!/usr/bin/env bash
# DEvM - linux/setup-ubuntu.sh
# Refreshes the apt package index inside Ubuntu (WSL2). Optionally upgrades installed packages.
# It asks before doing anything and never installs extra tools.
#
# Usage: ./setup-ubuntu.sh [--upgrade] [--dry-run] [--yes]
set -euo pipefail

UPGRADE=0; DRY=0; YES=0
for arg in "$@"; do
  case "$arg" in
    --upgrade) UPGRADE=1 ;;
    --dry-run) DRY=1 ;;
    --yes) YES=1 ;;
    -h|--help) sed -n '2,8p' "$0"; exit 0 ;;
    *) echo "Unknown option: $arg" >&2; exit 2 ;;
  esac
done

if [ -r /etc/os-release ]; then . /etc/os-release; echo "Detected: ${PRETTY_NAME:-unknown}"; fi
if [ "${ID:-}" != "ubuntu" ]; then echo "This script supports Ubuntu only." >&2; exit 1; fi

echo "Planned: sudo apt-get update$([ "$UPGRADE" -eq 1 ] && echo ' && sudo apt-get upgrade')"
if [ "$DRY" -eq 1 ]; then echo "Dry run: nothing executed."; exit 0; fi

if [ "$YES" -ne 1 ]; then
  read -r -p "Proceed? Type 'yes': " answer
  [ "$answer" = "yes" ] || { echo "Cancelled."; exit 0; }
fi

sudo apt-get update
if [ "$UPGRADE" -eq 1 ]; then sudo apt-get upgrade; fi
echo "Done."
