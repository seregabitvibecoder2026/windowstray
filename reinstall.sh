#!/usr/bin/env bash
# Wipe any previous WindowsTray install and install the current version.
exec bash "$(dirname "${BASH_SOURCE[0]:-$0}")/install.sh" --reinstall "$@"
