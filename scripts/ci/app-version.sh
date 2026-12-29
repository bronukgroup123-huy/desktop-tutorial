#!/usr/bin/env bash
# Одне джерело версії для збірок: назва — з pubspec.yaml, номер — номер запуску процесу.
#   app-version.sh <номер> test|store  →  рядки name=…, number=…, label=… для $GITHUB_OUTPUT
# У тестової й магазинної збірок свої лічильники, тож тестова завжди має позначку.
set -euo pipefail
number="${1:?build number}"
[[ "$number" =~ ^[1-9][0-9]*$ ]] || { echo "invalid build number" >&2; exit 1; }
case "${2:-}" in
  test) mark=", тестова" ;;
  store) mark="" ;;
  *) echo "channel must be test or store" >&2; exit 1 ;;
esac
name="$(sed -nE 's/^version: ([0-9]+\.[0-9]+\.[0-9]+)\+[0-9]+$/\1/p' "$(dirname "$0")/../../flutter_client/pubspec.yaml")"
[ -n "$name" ] || { echo "version not found in pubspec.yaml" >&2; exit 1; }
printf 'name=%s\nnumber=%s\nlabel=%s (%s%s)\n' "$name" "$number" "$name" "$number" "$mark"
