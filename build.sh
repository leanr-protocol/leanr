#!/usr/bin/env bash
# Build the leanr program to build/leanr.so with lean-svm's certified pipeline.
# Needs elan (Lean toolchain from lean-toolchain). First run fetches and builds lean-svm.
set -euo pipefail
cd "$(dirname "$0")"
lake build Leanr
mkdir -p build
lake exe lean-svm build Leanr.Program Leanr.Program.entrypoint -o build/leanr.so --certify \
  | grep -E 'Compiled|instructions|ELF|cert|refinement|output'
sha256sum build/leanr.so
