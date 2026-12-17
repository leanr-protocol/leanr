# leanr verification

This page lists the verification checks in this repository, how to reproduce each one, and the result recorded for this release. All checks are local and reproducible from a clean checkout.

The program is `8ifi5NTe7tkG6FJu97fornk4LbLWemXK3TvRukfip4L8` on mainnet. The upgrade authority is none, so the program is frozen ([freeze tx](https://solscan.io/tx/P15o1haAx9EpMfp67eFSRcCesNeheVX72xpuhmkjy9jqD1HCrad3HZayfxbkFidkC5C6VngiFLN97PxGmtyYMaC), Dec 16 2026). The Lean 4 proofs are source level: they are about the program's own Lean code, not about the sBPF bytecode.

| Check | Command | Result |
|---|---|---|
| Certified sBPF build | `./build.sh` | `build/leanr.so`, 29,144 bytes, SHA-256 `e9df355e044673e8e33c58b80bab2859d8c38730b11fb3e041b1e21ecd973249` |
| On-chain bytes | `python3 scripts/verify-onchain.py` | deployed bytes match the same SHA-256 |
| LiteSVM tests | `cd tests && ./run.sh` | 135 passed, 0 failed (includes 24 randomized differential seeds, 10,560 ops) |
| Source-level proofs and axioms | `./scripts/check-proofs.sh` | `OK: 389 theorems, 0 sorryAx` |
| Fresh kernel replay | `./scripts/replay-proofs.sh` | `leanchecker --fresh` accepted every `LeanrProofs` module; 389 theorems, 0 `sorryAx`; only `propext`, `Classical.choice`, `Quot.sound`; no `sorry`, `axiom`, `native_decide`, `implemented_by`, `extern` or `unsafe` in the sources |
| Stateful and adversarial fuzzing | `cd tests && cargo run --release --bin adversarial_fuzz` | 3,000 sequences, 120,000 steps, 0 invariant failures; 28,814 adversarial steps, all rejected |
| sBPF binary and syscall audit | `python3 scripts/audit-binary.py` | size and SHA-256 match; 0 writable sections; 2 syscalls (`sol_invoke_signed_c`, `sol_get_clock_sysvar`) |

## 1. Fresh kernel replay

```bash
./scripts/replay-proofs.sh
```

`lake env leanchecker --fresh LeanrProofs` re-checks every declaration of every `LeanrProofs` module from scratch in a fresh environment with Lean's own kernel. It takes about 8 to 9 minutes. The script then runs the axiom audit and a source scan. Recorded output: [proof-replay-output.txt](proof-replay-output.txt).

```
OK: leanchecker --fresh accepted every LeanrProofs module (521s)
audited theorems: 389, lines mentioning sorryAx: 0
OK: only propext, Classical.choice, Quot.sound (or no axioms)
      282 depends on axioms: [propext, Classical.choice, Quot.sound]
       80 depends on axioms: [propext, Quot.sound]
       13 depends on axioms: [propext]
  14 no axioms
OK: no sorry, axiom, native_decide, implemented_by, extern or unsafe in the Lean sources
OK: proof replay passed
```

No second external kernel is reported here. The proofs are source level, not bytecode level.

## 2. Stateful and adversarial fuzzing

```bash
./build.sh
cd tests
cargo run --release --bin adversarial_fuzz            # 3000 sequences x 40 steps (default)
cargo run --release --bin adversarial_fuzz -- 5000 40 # more sequences
```

`tests/src/bin/adversarial_fuzz.rs` loads `build/leanr.so` in LiteSVM. Each sequence starts a fresh market with 4 users; each user first supplies one asset and borrows the other. Then 40 random steps run. The generator is a seeded xorshift PRNG, so the same arguments give the same steps every time.

Step kinds:

- honest operations: deposit, withdraw, borrow, repay, liquidate, time warp;
- price changes: price shocks, stale prices, future timestamps, wide confidence, zero or negative prices, wrong feed id, price account not owned by the Pyth receiver, truncated or partially verified price accounts;
- adversarial steps, which must all be rejected: withdraw or borrow on another user's position, missing owner signature, spoofed vault, wrong mint, spoofed vault authority, malformed instruction bytes, missing accounts, running InitMarket twice, liquidation misuse (same debt and collateral asset, or the target position as the liquidator position), deposit into another user's open position, deposit paid from another user's token account.

Two kinds of step are allowed by the program and are not counted as adversarial: an owner-signed withdraw that pays to another user's token account (the program does not restrict the payout token account owner), and an owner-signed withdraw or borrow with the two Pyth accounts in swapped order (each price account is checked by its feed id).

Invariants checked after every step, read straight from account bytes:

| | Invariant |
|---|---|
| I1 | tracked cash equals the SPL vault token balance, for SOL and USDC |
| I2 | a failed step changes no market, position, vault or user token account |
| I3 | supplier claims (position shares valued at the share price, rounded down) fit in supplier assets (cash + borrows - protocol reserve) |
| I4 | the sum of position shares equals the reserve's total shares, for both assets |
| I5 | supplier assets stay within the deposit cap (10,000 SOL, 1,000,000 USDC) |
| I6 | a vault balance falls only on a withdraw or borrow signed by the position owner |
| I7 | the sum of both vault balances and all user token balances is constant |
| I8 | every adversarial step is rejected |

Recorded output (3,000 sequences x 40 steps): [fuzz-output.txt](fuzz-output.txt).

```
steps: 120000, honest steps succeeded: 34285, honest steps rejected by program rules: 56901, liquidations: 839
adversarial steps: 28814, rejected: 28814
OK: 3000 sequences, 120000 steps, 0 invariant failures
```

The run took about 44 seconds. "Honest steps rejected by program rules" are random requests the program correctly refuses, such as a borrow over the limit, a withdraw of cash that is lent out, or an operation priced with a stale feed.

## 3. sBPF binary and syscall audit

```bash
./build.sh
python3 scripts/audit-binary.py
```

The script checks the file size and SHA-256, the ELF header, sections, program headers, relocations, and decodes every call in `.text` (skipping 16-byte `lddw` instructions). Syscall hashes are murmur3-32 hashes of the syscall names. Recorded output: [binary-audit.txt](binary-audit.txt).

Summary of the recorded output:

- 29,144 bytes, SHA-256 `e9df355e044673e8e33c58b80bab2859d8c38730b11fb3e041b1e21ecd973249`;
- ELF64, DYN, machine BPF, sBPF version 3;
- sections: `.text` (executable, not writable) and `.shstrtab`; no `.data`, `.bss` or other writable allocated section;
- one `LOAD` segment, executable only, `memsz` equals `filesz` (no zero-filled globals);
- no relocations, no dynamic section;
- 2 syscall call sites, 2 distinct syscalls: `sol_invoke_signed_c` (token transfers through the token program) and `sol_get_clock_sysvar` (the clock for interest and price age);
- no `sol_alloc_free_` (no heap allocator), no indirect calls (`callx`).

This audit describes the compiled binary. It is not a proof of the bytecode.

## 4. Live mainnet tests

These transactions ran on Solana mainnet against program `8ifi5NTe7tkG6FJu97fornk4LbLWemXK3TvRukfip4L8`, market `8ejkHrXE52fyAty8HeJps27QH3T7gajVTTbJyu11XGW`, on Dec 16 2026 (times ET). All succeeded.

Earlier, one wallet supplied 0.05 SOL and withdrew it:

| Step | Transaction |
|---|---|
| Supply 0.05 SOL | [`35jYjKXhQzMeUUrphAanJA5F7gWcddf9CQNXkhKMga7V5rhKefFaiXPMFFNVohiucZ3U4EgWB3D9PXAXHFGX2WJp`](https://solscan.io/tx/35jYjKXhQzMeUUrphAanJA5F7gWcddf9CQNXkhKMga7V5rhKefFaiXPMFFNVohiucZ3U4EgWB3D9PXAXHFGX2WJp) |
| Withdraw 0.05 SOL | [`3WBziGmS9jm2gz1D69ncmEtpjytmoBeuPoNZJ6WUKHvfunc8pdw4gepLGPS1se7EWyEv1H52N1qRAAH6qNUUYDfD`](https://solscan.io/tx/3WBziGmS9jm2gz1D69ncmEtpjytmoBeuPoNZJ6WUKHvfunc8pdw4gepLGPS1se7EWyEv1H52N1qRAAH6qNUUYDfD) |

Borrow and repay test. One position cannot borrow an asset it supplies, so the test used two positions of the same wallet: position A supplied USDC as pool liquidity, and position B supplied SOL as collateral and borrowed USDC against it.

| Time (ET) | Step | Transaction |
|---|---|---|
| 8:29 PM | Swap 0.06 SOL to 3.2734 USDC (Jupiter) | [`3rZEGjZM9fjoppxKE4UMQ9v9C5nd9J2xsKReyya4Fra6v1P85g4XR43Zfwcf4CMS8Z963XQK2uyt8LkXENMCwjWh`](https://solscan.io/tx/3rZEGjZM9fjoppxKE4UMQ9v9C5nd9J2xsKReyya4Fra6v1P85g4XR43Zfwcf4CMS8Z963XQK2uyt8LkXENMCwjWh) |
| 8:30 PM | Position A: supply 2.9734 USDC | [`2bzgHJuRaxeakvnv1Tx5FQWpJ5n9THi43GbtB2vMHma1mWqs4KLRRUgdZvkG62eiw1UZXzV5rv5k4z8tLBjfoC8`](https://solscan.io/tx/2bzgHJuRaxeakvnv1Tx5FQWpJ5n9THi43GbtB2vMHma1mWqs4KLRRUgdZvkG62eiw1UZXzV5rv5k4z8tLBjfoC8) |
| 8:30 PM | Position A: supply 0.1 SOL | [`3ZUCikzWfodAc97tm8oD2uAqpJbvJKJZ4dgL41mYszPVUTNX6cVZc5STfshoy45kGQQ9sVgBLMcZKstfQFDDQVZ1`](https://solscan.io/tx/3ZUCikzWfodAc97tm8oD2uAqpJbvJKJZ4dgL41mYszPVUTNX6cVZc5STfshoy45kGQQ9sVgBLMcZKstfQFDDQVZ1) |
| 8:31 PM | Position A: withdraw 0.1 SOL | [`5EenLP9v5uyAicfSMKUA4Z78Drsz59kYZVZcnfihcwodZNGQiFfmgnmw7xXZdNki8r7FAx1haNZfDQHTGCRYF9GU`](https://solscan.io/tx/5EenLP9v5uyAicfSMKUA4Z78Drsz59kYZVZcnfihcwodZNGQiFfmgnmw7xXZdNki8r7FAx1haNZfDQHTGCRYF9GU) |
| 8:31 PM | Position B: supply 0.1 SOL | [`2bJR2BUjwmfBpNUmuqthdqh7LieJPjBQihRF8noqWGRemVHuM66VBrPS2638Dah4xzUh6xh96zonGYebxCfyS1ab`](https://solscan.io/tx/2bJR2BUjwmfBpNUmuqthdqh7LieJPjBQihRF8noqWGRemVHuM66VBrPS2638Dah4xzUh6xh96zonGYebxCfyS1ab) |
| 8:32 PM | Position B: borrow 1 USDC | [`2YHn3o5CoXrGoJhaB9jd1rH4eKZ4M8S6iMBAUnVBE45ZS3FkG6Jik6GTgG3MKfhsDtUgy71AP7bHUhTookoVBJXE`](https://solscan.io/tx/2YHn3o5CoXrGoJhaB9jd1rH4eKZ4M8S6iMBAUnVBE45ZS3FkG6Jik6GTgG3MKfhsDtUgy71AP7bHUhTookoVBJXE) |
| 8:32 PM | Position B: repay all USDC debt, interest included (1.000001 USDC) | [`59VigYmVKRHqiJVfpKEKN5SAGz8gZwwQ2GnrukzvLkBVFTg41q1fxBTU138vXe3kjmEUCZX9WXSrZTAGiqpKcSJu`](https://solscan.io/tx/59VigYmVKRHqiJVfpKEKN5SAGz8gZwwQ2GnrukzvLkBVFTg41q1fxBTU138vXe3kjmEUCZX9WXSrZTAGiqpKcSJu) |
| 8:32 PM | Position B: withdraw all SOL | [`ufYSzWYYCcbt79J3o7AwWkLe4o6rhf4sAtvoBkVwGAUE16xwWu5paT3rH6zGTEJupK46vS7HL9yYqdV4mDuBpxc`](https://solscan.io/tx/ufYSzWYYCcbt79J3o7AwWkLe4o6rhf4sAtvoBkVwGAUE16xwWu5paT3rH6zGTEJupK46vS7HL9yYqdV4mDuBpxc) |
| 8:32 PM | Position A: withdraw all USDC | [`48CHxyxRr4H4aGfs5BP1pqZ3pLHkTrqAWHWKoYvCAVCH23DegnqEyniqCgnhHTtgtV9zZcY6B3JuXuiQvamgy4AW`](https://solscan.io/tx/48CHxyxRr4H4aGfs5BP1pqZ3pLHkTrqAWHWKoYvCAVCH23DegnqEyniqCgnhHTtgtV9zZcY6B3JuXuiQvamgy4AW) |

After the last step, both positions held zero supply shares and zero debt, and both vaults held 0.
