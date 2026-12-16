/-
  leanr proofs (Dec 16 2026): final run-level solvency statement.
-/
import LeanrProofs.InitAudit
import LeanrProofs.Assets

namespace Leanr.Proofs.Final
open Leanr.Proofs.Pin
open Leanr.Proofs.Pin
open LeanSVM LeanSVM.Verify
open LeanSVM LeanSVM.Verify LeanSVM.Verify.SvmPeel LeanSVM.CPI
open Leanr.Params Leanr.Ids Leanr.Layout Leanr.Oracle Leanr.Program Leanr.MathOps
open Leanr.Proofs.Solvency Leanr.Proofs.WriteOff Leanr.Proofs.Deposit Leanr.Proofs.SolvencySource
open Leanr.Proofs.Accrue Leanr.Proofs.VaultFrame Leanr.Proofs.LiquidatePost
open Leanr.Proofs.PreFrames Leanr.Proofs.OpenPos Leanr.Proofs.WriteOffFrame Leanr.Proofs.ShareKeepD
open Leanr.Proofs.Repay Leanr.Proofs.Borrow Leanr.Proofs.GateFrame Leanr.Proofs.PayoutFrame
open Leanr.Proofs.BorrowFinal Leanr.Proofs.VaultBorrow Leanr.Proofs.Withdraw Leanr.Proofs.WithdrawFinal
open Leanr.Proofs.LiquidateFinal Leanr.Proofs.Liquidate Leanr.Proofs.ShareLiqEntry Leanr.Proofs.VaultKey Leanr.Proofs.KeyLink
open Leanr.Proofs.VaultRun Leanr.Proofs.SolvencyGoals
open Leanr.Proofs.GlobalShares Leanr.Proofs.ShareKeep Leanr.Proofs.InitOnce Leanr.Proofs.ShareKeepW
open Leanr.Proofs.LiqLinks Leanr.Proofs.InitShares Leanr.Proofs.InitRun Leanr.Proofs.Joint
open Leanr.Proofs.Gap2 Leanr.Proofs.Gap3 Leanr.Proofs.InitVaults Leanr.Proofs.InitCash
open Leanr.Proofs.SolvRun Leanr.Proofs.InitFull Leanr.Proofs.InitAudit Leanr.Proofs.Assets

variable {K : Type} [DecidableEq K]

set_option maxHeartbeats 8000000 in
/-- FINAL. The strongest run-level statement in this repo: leanr_full_solvency2 (steps as SolvStep2, asset checks proved from the program, not assumed) with the InitMarket audit attached. Conclusion: FullSolvency after n ledger steps (book shares sum to total shares, positions outside the book hold 0, cash <= vault balance in each asset, all pro-rata claims fit in supplier assets), the market was fresh before InitMarket and marked after it, every reserve accounting field was 0 after InitMarket, and the ledger started at cash 0, vault 0, total shares 0. Still assumed: the runtime and modeling facts listed in the README (memory layout, CPI behaving like SPL Token, accounts not passed in keep their bytes, no outside vault debit, ledger read off the states). -/
theorem leanr_solvency_final
    (mag : Nat → Pubkey → UInt64) (shr : Nat → K → UInt64) (mk : Nat → K → Pubkey)
    (hw0 : ∀ p, shr 0 p = 0) (n0 : Nat) (hsw : ∀ i < n0, ProgStep mag shr mk i)
    {a0 : AccountView} {progId ix ixLen : UInt64} {s s' : SvmState}
    (hI : handleInit a0 progId ix ixLen s = .ok () s')
    (hR : mag n0 (readPubkey s' (AccountView.keyPtr a0)) = s.readU64 (a0 + (ABI.accDataOffset + M_MAGIC)))
    (L : Ledger K) (mg : Nat → K → UInt64)
    (hL : InitLedgerEv L s s' a0)
    (hL0 : ∀ k (b : UInt8), (b = 0 ∨ b = 1) → L.shares 0 k b ≠ 0 →
      mk n0 k = readPubkey s' (AccountView.keyPtr a0) ∧ shr n0 k ≠ 0)
    (n : Nat) (hs : ∀ i < n, SolvStep2 L mg i) (hM : a0.toNat + 500 < 2 ^ 64) :
    FullSolvency L n ∧
    s.readU64 (a0 + (ABI.accDataOffset + M_MAGIC)) = 0 ∧
    s'.readU64 (a0 + (ABI.accDataOffset + M_MAGIC)) = MARKET_MAGIC ∧
    ∀ b : UInt8, (b = 0 ∨ b = 1) →
      fld s' a0 b R_CASH = 0 ∧ fld s' a0 b R_BORROWS = 0 ∧ fld s' a0 b R_RESERVES = 0 ∧
      fld s' a0 b R_SHARES = 0 ∧
      assets (fld s' a0 b R_CASH) (fld s' a0 b R_BORROWS) (fld s' a0 b R_RESERVES) = 0 ∧
      L.cash 0 b = 0 ∧ L.vault 0 b = 0 ∧ L.total 0 b = 0 := by
  refine ⟨leanr_full_solvency2 mag shr mk hw0 n0 hsw hI hR L mg hL hL0 n hs, handleInit_fresh hI,
    handleInit_magic hI hM, fun b hb => ?_⟩
  obtain ⟨c1, c2, c3, c4⟩ := handleInit_zero_full hI hM b hb
  obtain ⟨-, Z⟩ := initZero_of_init hI hL
  obtain ⟨z1, z2, z3⟩ := Z b hb
  exact ⟨c1, c2, c3, c4, handleInit_assets_zero hI hM b hb, z1, z2, z3⟩


end Leanr.Proofs.Final
