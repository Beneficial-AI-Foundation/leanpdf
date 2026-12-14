import SafePdf.Core.Doc

/-!
# Model: the page tree seen as a graph of `/Kids` links

Plan.md §10 (specification library), §5.2 (page tree), §6 Phase 4; ISO 32000-2 §7.7.3; the
VeriApps Guide's Appendix C.1 (SPECS holds "any definitions needed only to state them"). Moved
verbatim from `SafePdfProof.Spec.Doc` by task 19.3a, keeping its namespace
(`SafePdf.Spec.PageTree`), so every proof that uses these names is unchanged. The primary specs
`SafePdfSpec.openDoc_cycle_error` and `SafePdfSpec.walk_shared_error` are stated with them.
-/

set_option autoImplicit false

namespace SafePdf.Spec.PageTree

open SafePdf
open SafePdf.Core.Open (OpenDoc)
open SafePdf.Core.Doc

/-- Node `x` is an intermediate node (rule W4) whose resolved `/Kids` are `ks` (rule W5). -/
def KidsOf (d : OpenDoc) (limits : Limits) (x : Nat × Nat) (ks : List (Nat × Nat)) : Prop :=
  ∃ nd ko, d.getObject limits x.1 x.2 = .ok (.obj (.dict nd)) ∧ kindOf nd = .inner ∧
    key d limits nd "Kids" = .ok ko ∧ kidsOf ko = some ks

/-- `y` is among the resolved `/Kids` of node `x`. -/
def Kid (d : OpenDoc) (limits : Limits) (x y : Nat × Nat) : Prop :=
  ∃ ks, KidsOf d limits x ks ∧ y ∈ ks

/-- `KidPath d limits x ys`: `x :: ys` is a descending path along `Kid`. -/
inductive KidPath (d : OpenDoc) (limits : Limits) : Nat × Nat → List (Nat × Nat) → Prop
  /-- The one-node path. -/
  | nil (x : Nat × Nat) : KidPath d limits x []
  /-- Step to a kid. -/
  | cons {x y : Nat × Nat} {ys : List (Nat × Nat)} :
      Kid d limits x y → KidPath d limits y ys → KidPath d limits x (y :: ys)

/-- Node `x` is a dictionary whose own inheritable attributes are `a` (rules A1, A2). -/
def NodeAttrs (d : OpenDoc) (limits : Limits) (x : Nat × Nat) (a : Attrs) : Prop :=
  ∃ nd, d.getObject limits x.1 x.2 = .ok (.obj (.dict nd)) ∧ attrsOf d limits nd = .ok a

/-- `Descends d limits root anc x`: `x` is reached from `root` along `Kid`; `anc` lists the
proper ancestors of `x` on that path, root-first, each with its own attributes. -/
inductive Descends (d : OpenDoc) (limits : Limits) (root : Nat × Nat) :
    List ((Nat × Nat) × Attrs) → Nat × Nat → Prop
  /-- The root itself. -/
  | root : Descends d limits root [] root
  /-- A kid of a reached node. -/
  | kid {anc : List ((Nat × Nat) × Attrs)} {x y : Nat × Nat} {a : Attrs} :
      Descends d limits root anc x → NodeAttrs d limits x a → Kid d limits x y →
      Descends d limits root (anc ++ [(x, a)]) y

/-- Node `x` is **live**: its object is not `null` (a dangling reference, rule W3, is not
live). -/
def Live (d : OpenDoc) (limits : Limits) (x : Nat × Nat) : Prop :=
  d.getObject limits x.1 x.2 ≠ .ok (.obj .null)

/-- Node `x`, at depth `k` below the root, is **well formed**: a dangling reference (`null`,
rule W3), or a dictionary within the depth limit whose attributes resolve (A1) and whose kind
is a leaf or an intermediate node with a valid `/Kids` (W4, W5, W6). Exactly the conditions
under which `visitNode` succeeds. -/
def NodeOK (d : OpenDoc) (limits : Limits) (k : Nat) (x : Nat × Nat) : Prop :=
  d.getObject limits x.1 x.2 = .ok (.obj .null) ∨
    ∃ nd own, d.getObject limits x.1 x.2 = .ok (.obj (.dict nd)) ∧
      attrsOf d limits nd = .ok own ∧ k ≤ limits.maxObjectDepth ∧
      (kindOf nd = .leaf ∨
        ∃ ko ks, kindOf nd = .inner ∧ key d limits nd "Kids" = .ok ko ∧ kidsOf ko = some ks)

/-- The tree below `root` is **well formed**: every node reached from `root` along a path of
pairwise distinct object numbers is well formed at its depth (`NodeOK`). Nothing is required
of paths that repeat a number, so a cyclic or shared `/Kids` graph can be well formed. -/
def WellFormedTree (d : OpenDoc) (limits : Limits) (root : Nat × Nat) : Prop :=
  ∀ anc x, Descends d limits root anc x → (anc.map (·.1.1) ++ [x.1]).Nodup →
    NodeOK d limits anc.length x

end SafePdf.Spec.PageTree
