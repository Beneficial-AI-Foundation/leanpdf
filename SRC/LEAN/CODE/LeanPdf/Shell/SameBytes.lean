/-!
# Comparing byte strings in place (tasks 29.7b, 29.10)

Plan.md §5.2 (resource bounds). Shared by `Shell.App.Save` (the prefix check of a save, whether a
file changed on disk) and `Shell.Run` (the read-back of the atomic write). Comparing the arrays
behind two `ByteArray`s (`ByteArray.data`) takes 8 bytes of memory per byte and side: saving a
180 MiB file peaked at 4.5 GB. The names stay in `Shell.App.Save`, where they were first proved.
-/

namespace LeanPdf.Shell.App.Save

/-- Whether the first `k` bytes of `a` and `b` agree, compared in place from the last one. -/
def sameUpTo (a b : ByteArray) : (k : Nat) → k ≤ a.size → k ≤ b.size → Bool
  | 0, _, _ => true
  | k + 1, ha, hb => if a[k] == b[k] then sameUpTo a b k (by omega) (by omega) else false

/-- `sameUpTo` compares every byte below `k`. -/
theorem sameUpTo_iff (a b : ByteArray) : ∀ (k : Nat) (ha : k ≤ a.size) (hb : k ≤ b.size),
    sameUpTo a b k ha hb = true ↔ ∀ (i : Nat) (h : i < k), a[i] = b[i]
  | 0, _, _ => by simp [sameUpTo]
  | k + 1, ha, hb => by
    have ih := sameUpTo_iff a b k (by omega) (by omega)
    simp only [sameUpTo, beq_iff_eq]
    split
    · rename_i h
      rw [ih]
      refine ⟨fun hh i hi => ?_, fun hh i hi => hh i (by omega)⟩
      by_cases e : i = k
      · subst e; exact h
      · exact hh i (by omega)
    · rename_i h
      simp only [Bool.false_eq_true, false_iff]
      exact fun hh => h (hh k (by omega))

/-- **Whether two byte strings are the same**, compared in place (task 29.10): their arrays
(`ByteArray.data`) take 8 bytes of memory per byte and side. -/
def sameBytes (a b : ByteArray) : Bool :=
  if h : a.size = b.size then sameUpTo a b a.size (Nat.le_refl _) (Nat.le_of_eq h) else false

/-- `sameBytes` is equality. -/
theorem sameBytes_iff (a b : ByteArray) : sameBytes a b = true ↔ a = b := by
  unfold sameBytes
  split
  · rename_i h
    rw [sameUpTo_iff]
    exact ⟨fun hh => ByteArray.ext_getElem h fun i h1 _ => hh i h1, fun e i hi => by subst e; rfl⟩
  · rename_i h
    simp only [Bool.false_eq_true, false_iff]
    exact fun e => h (congrArg ByteArray.size e)

/-- `sameBytes` is the comparison of the sizes and of the arrays that it replaces. -/
theorem sameBytes_eq_data (a b : ByteArray) :
    sameBytes a b = (a.size == b.size && a.data == b.data) := by
  rw [Bool.eq_iff_iff, sameBytes_iff]
  simp only [Bool.and_eq_true, beq_iff_eq]
  exact ⟨fun e => by subst e; exact ⟨rfl, rfl⟩, fun ⟨_, h⟩ => ByteArray.ext h⟩

end LeanPdf.Shell.App.Save
