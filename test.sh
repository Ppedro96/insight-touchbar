#!/bin/zsh
# Compila Sources (sem o main do app) + Tests e roda. Não toca na Touch Bar nem no app instalado.
set -euo pipefail
cd "$(dirname "$0")"
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT
sources=(Sources/*.swift)
swiftc -swift-version 5 -target "$(uname -m)-apple-macos13.0" -framework AppKit -lsqlite3 ${sources:#Sources/main.swift} Tests/main.swift -o "$out/testes"
"$out/testes" "$@"
