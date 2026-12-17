# leanr

leanr is a lending market for SOL and USDC on Solana. The program is written in Lean 4 and compiled to sBPF with lean-svm (pinned commit `2d2d362`).

Site: https://useleanr.com · X: [@useleanr](https://x.com/useleanr) · Ticker: $LEANR

| | |
|---|---|
| Mainnet program | `8ifi5NTe7tkG6FJu97fornk4LbLWemXK3TvRukfip4L8` |
| Market | `8ejkHrXE52fyAty8HeJps27QH3T7gajVTTbJyu11XGW` |
| SHA-256 of `build/leanr.so` (29,144 bytes) | `e9df355e044673e8e33c58b80bab2859d8c38730b11fb3e041b1e21ecd973249` |
| SHA-256 of deployed code with trailing zeros removed (Lean Client style, 29,129 bytes) | `2535fa06a1dfeaaa8899098cc92e9184ee69cbdc6b9ef038893747e8d3f3fdd1` |
| Proof audit | 389 theorems, 0 `sorryAx`; every theorem uses only `propext`, `Classical.choice`, `Quot.sound`, or no axioms |
| Top theorem | `Leanr.Proofs.Final.leanr_solvency_final` |
| Upgrade authority | none. The program is frozen ([freeze tx](https://solscan.io/tx/P15o1haAx9EpMfp67eFSRcCesNeheVX72xpuhmkjy9jqD1HCrad3HZayfxbkFidkC5C6VngiFLN97PxGmtyYMaC), Dec 16 2026). |

## Layout

| Path | What |
|---|---|
| `Leanr/` | Program source (Lean 4): parameters, account layouts, Pyth checks, math, handlers, entrypoint |
| `LeanrProofs/` | Source-level proofs about the program's own Lean code (71 `.lean` files, including `Audit.lean`) |
| `LICENSE` | Apache License 2.0 |
| `.github/workflows/verify.yml` | CI: build and hash check, LiteSVM tests, on-chain hash check, proof audit |
| `LeanrProofs/Audit.lean` | Prints the axioms each audited theorem depends on |
| `LeanrProofs/Final.lean` | The top theorem, `leanr_solvency_final` |
| `build.sh` | Builds `build/leanr.so` with lean-svm `--certify` |
| `scripts/check-proofs.sh` | Builds the proofs and runs the axiom audit |
| `scripts/verify-onchain.py` | Hashes the live mainnet program bytes and compares them with the hash above |
| `tests/` | Rust LiteSVM tests and a separate reference model of the market |
| `tests/src/bin/adversarial_fuzz.rs` | Stateful and adversarial fuzzer (LiteSVM) |
| `scripts/audit-binary.py` | sBPF binary and syscall audit of `build/leanr.so` |
| `scripts/replay-proofs.sh` | Fresh kernel replay (`leanchecker --fresh`), axiom audit and source scan |
| `docs/VERIFICATION.md` | Verification checks, commands, recorded results and outputs |
| [`keeper/`](keeper/) | Open liquidation bot: scans positions, liquidates unhealthy ones, earns the liquidation bonus |
| `Dockerfile.repro` | Clean-room build and proof check |

## Build

Needs [elan](https://github.com/leanprover/elan). The Lean version comes from `lean-toolchain` (Lean 4.36.0). The first run fetches and builds lean-svm.

```bash
./build.sh
```

This prints the SHA-256 of `build/leanr.so`. It should be `e9df355e044673e8e33c58b80bab2859d8c38730b11fb3e041b1e21ecd973249`.

The proof build uses a lot of memory. `InitVaults.lean` alone peaked near 11 GB here, so allow about 12 GB of RAM or swap.

## Verify the proofs

```bash
./scripts/check-proofs.sh
```

This runs `lake build LeanrProofs` and then `lake env lean LeanrProofs/Audit.lean`, writes the audit to `audit.txt`, and fails if any theorem depends on `sorryAx`. Expected last line:

```
OK: 389 theorems, 0 sorryAx
```

The audit from this release: 282 theorems use `propext`, `Classical.choice`, `Quot.sound`; 80 use `propext`, `Quot.sound`; 13 use `propext`; 14 use no axioms. No other axioms appear, and there is no `sorry` or `axiom` declaration in the sources.

## Verify the on-chain program

```bash
python3 scripts/verify-onchain.py            # public mainnet RPC
python3 scripts/verify-onchain.py <rpc-url>  # or your own RPC
```

The script reads the program account `8ifi5NTe7tkG6FJu97fornk4LbLWemXK3TvRukfip4L8`, follows it to its program data account, takes the 29,144 program bytes after the 45-byte upgradeable-loader header, and checks two things: their SHA-256 equals `e9df355e...3249`, and every byte after them is zero padding. It also prints the upgrade authority. Output from this release:

```json
{
  "programId": "8ifi5NTe7tkG6FJu97fornk4LbLWemXK3TvRukfip4L8",
  "sha256": "e9df355e044673e8e33c58b80bab2859d8c38730b11fb3e041b1e21ecd973249",
  "verified": true,
  "upgradeAuthority": null,
  "immutable": true
}
```

The second hash, `2535fa06a1dfeaaa8899098cc92e9184ee69cbdc6b9ef038893747e8d3f3fdd1`, is the SHA-256 of the same deployed bytes with the trailing zero padding removed (29,129 bytes). Explorers that trim the padding show this value. To recompute it:

```bash
python3 - <<'PY'
import hashlib
b = open("build/leanr.so", "rb").read()
t = b.rstrip(b"\x00")
print(hashlib.sha256(b).hexdigest(), len(b))
print(hashlib.sha256(t).hexdigest(), len(t))
PY
```

A matching hash shows the deployed bytes are the bytes this source builds. The upgrade authority was removed on Dec 16 2026 ([freeze tx](https://solscan.io/tx/P15o1haAx9EpMfp67eFSRcCesNeheVX72xpuhmkjy9jqD1HCrad3HZayfxbkFidkC5C6VngiFLN97PxGmtyYMaC)), so the program is frozen and the deployed bytes cannot be replaced.

## What is proven

All proofs are source level: they are about the program's own Lean code as compiled by Lean, not about the sBPF bytecode.

- **Vault movement.** Every Deposit, Repay, Borrow, Withdraw and Liquidate moves the vault balance and the tracked cash by the same amount, and that amount is tied to the signed instruction data (`VM*.lean`, `DataTie.lean`).
- **Shares.** Every instruction keeps the sum of position shares equal to the reserve's total shares (`GlobalShares.lean`, `Gap3.lean`).
- **InitMarket.** After InitMarket every reserve accounting field is 0, the vaults are empty, the market is marked, and InitMarket cannot run twice (`InitFull.lean`, `InitAudit.lean`).
- **Gates.** Borrow stays within the borrow limit, withdraw stays within its bound, liquidation only runs on an unhealthy position, and stale prices are rejected (`Gates.lean`, `Handler*.lean`).
- **Asset checks.** The asset byte is 0 or 1 on every successful instruction; this is proved from the program's checks, not assumed (`Assets.lean`).
- **Run level.** `Final.leanr_solvency_final`: after InitMarket and any number of later steps, book shares sum to total shares, positions outside the book hold 0 shares, tracked cash is at most the vault balance in each asset, and all pro-rata claims fit in supplier assets. It also states the InitMarket facts.

## Assumptions

The run-level result holds given these runtime and modeling facts, which are not proved here:

- **Memory layout.** Accounts sit at least 500 bytes apart in account memory, and the stack is below the accounts (the Solana input buffer layout).
- **Token program.** Calls to the token program behave like SPL Token.
- **Untouched accounts.** Accounts not passed to an instruction keep their bytes.
- **No outside debit.** Nothing outside the program moves tokens out of a program-owned vault. Outside transfers into a vault are allowed.
- **Ledger model.** The ledger is read off each step's entry and exit states by account key; the world starts with no shares (`hw0`); ledger positions at the start are world positions of that market (`hL0`).

There is no bytecode-level proof. lean-svm's `--certify` checks the compilation steps; those checks are not an audit of leanr's rules.

## Continuous integration

`.github/workflows/verify.yml` runs on pushes to `main` and on pull requests:

- builds `build/leanr.so` and checks both SHA-256 values;
- runs the Rust LiteSVM tests and checks for `135 passed, 0 failed`;
- runs `scripts/verify-onchain.py` against mainnet;
- runs the sBPF binary audit;
- builds the proofs and checks for `OK: 389 theorems, 0 sorryAx`, only when the workflow is started by hand.

## Verification

Details and recorded outputs: [docs/VERIFICATION.md](docs/VERIFICATION.md).

| Check | Command | Result |
|---|---|---|
| Certified sBPF build | `./build.sh` | SHA-256 `e9df355e...3249`, matches mainnet |
| Source-level Lean 4 proofs | `./scripts/check-proofs.sh` | 389 theorems, 0 `sorryAx` |
| Fresh kernel replay | `./scripts/replay-proofs.sh` | `leanchecker --fresh` accepts every `LeanrProofs` module; only `propext`, `Classical.choice`, `Quot.sound` |
| LiteSVM tests | `cd tests && ./run.sh` | 135 passed, 0 failed |
| Stateful and adversarial fuzzing | `cd tests && cargo run --release --bin adversarial_fuzz` | 3,000 sequences, 120,000 steps, 0 invariant failures; 28,814 adversarial steps, all rejected |
| sBPF binary and syscall audit | `python3 scripts/audit-binary.py` | size and SHA-256 match; 0 writable sections; 2 syscalls (`sol_invoke_signed_c`, `sol_get_clock_sysvar`) |

The proofs are source level, not bytecode level. The program itself is frozen: its upgrade authority is none ([freeze tx](https://solscan.io/tx/P15o1haAx9EpMfp67eFSRcCesNeheVX72xpuhmkjy9jqD1HCrad3HZayfxbkFidkC5C6VngiFLN97PxGmtyYMaC)).

## License

Apache License 2.0. See `LICENSE`.

## Tests

Needs Rust stable.

```bash
./build.sh
cd tests && ./run.sh
```

The tests load `build/leanr.so` in LiteSVM and compare it with a reference model written from the spec. Last run of this release: 135 passed, 0 failed.

## Clean-room build

```bash
docker build -f Dockerfile.repro -t leanr-repro . && docker run --rm leanr-repro
```

Docker is not installed on the machine that prepared this repo, so the image has not been built. Every command in `Dockerfile.repro` was run directly on Debian 13 (x86_64) instead: `clang` and `lld` are not installed here and were not needed (`build.sh` and the proof check ran without them); the other listed packages (`bash`, `ca-certificates`, `coreutils`, `curl`, `git`, `python3`) are present, elan installed the pinned toolchain, `./build.sh` produced `build/leanr.so` with the expected SHA-256, and `./scripts/check-proofs.sh` printed `OK: 389 theorems, 0 sorryAx`.
