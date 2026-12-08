#!/usr/bin/env bash
# Same as: install.sh --uninstall
exec bash "$(dirname "${BASH_SOURCE[0]:-$0}")/install.sh" --uninstall "$@"
