# Builds the program from the repository root, into "$OUT" (Lean Verify, ghcr.io/midtermdev/lean-verify).
set -e
lake build Leanr && lake exe lean-svm build Leanr.Program Leanr.Program.entrypoint -o "$OUT" --certify
