import Relico.Reverse.ValidatedCompiler

set_option autoImplicit false

namespace Relico.Reverse

-- Finite paths, including silent and visible edges.
inductive Reach {A : Type} (next : A → List (Option EventLabel × A)) (start : A) : A → Prop where
  | refl : Reach next start start
  | step {a b : A} {l : Option EventLabel} :
      Reach next start a → (l,b) ∈ next a → Reach next start b

theorem Reach.mem_closed {A : Type} {next : A → List (Option EventLabel × A)}
    {states : List A} {start dest : A} (closed : FiniteExplorer.Closed next states)
    (initial : start ∈ states) (path : Reach next start dest) : dest ∈ states := by
  induction path with
  | refl => exact initial
  | step _ edge ih => exact closed _ ih _ edge

-- This checks buffered commits in intermediate work states as well as
-- completed buffers. It does not establish eventual publication.
def bufferAudit (p : Program) (q : SafetyQuery) : ExplorerState → Bool
  | .work _ _ w =>
    let cs := w.work.commits
    ((cs.map Prod.fst).eraseDups.length == cs.length) &&
    cs.all (fun c =>
      !(w.remaining.any (fun r => r.id == c.1)) &&
      p.reactions.any (fun r => r.id == c.1 &&
        (c.1 != q.reaction || p.states.any (fun s =>
          s.id == q.state && s.owner == r.owner && (lookup c.2 q.state).isSome))))
  | _ => true

def reachableBufferCheck (p : Program) (cfg : BackendConfig) (q : SafetyQuery) : Bool :=
  let states := sourceStates p cfg
  FiniteExplorer.closedCheck (sourceNext p cfg.horizon) states &&
    states.contains (initialSource p) && states.all (bufferAudit p q)

theorem reachableBufferCheck_sound (p : Program) (cfg : BackendConfig) (q : SafetyQuery)
    (h : reachableBufferCheck p cfg q = true) {s : ExplorerState}
    (path : Reach (sourceNext p cfg.horizon) (initialSource p) s) :
    bufferAudit p q s = true := by
  unfold reachableBufferCheck at h
  simp only [Bool.and_eq_true] at h
  have hc := FiniteExplorer.closedCheck_sound _ _ h.1.1
  have hi : initialSource p ∈ sourceStates p cfg := List.contains_iff_mem.mp h.1.2
  exact List.all_eq_true.mp h.2 s (path.mem_closed hc hi)

-- Once all reactions at a tag have been processed, every successful
-- outgoing step publishes the accumulated observation.
theorem completedBuffer_publication (p : Program) (horizon : Nat) (tag : Tag)
    (startup : Bool) (w : SourceWork) (empty : w.remaining.isEmpty = true)
    {l : Option EventLabel} {dest : ExplorerState}
    (edge : (l, dest) ∈ sourceNext p horizon (.work tag startup w))
    (ok : dest ≠ .fault) :
    l = tagObservation p tag w.work.commits := by
  unfold sourceNext at edge
  simp only [empty, ↓reduceIte] at edge
  cases hm : minimumTag w.work.boundary.pending with
  | none =>
    simp [hm] at edge
    exact edge.1
  | some t =>
    by_cases ht : t.time > horizon
    · simp [hm, ht] at edge
      exact edge.1
    · by_cases hb : tag.before t = true
      · cases he : takeTag p w.work.boundary t with
        | error err =>
          simp [hm, ht, hb, he] at edge
          exact False.elim (ok edge.2)
        | ok result =>
          rcases result with ⟨boundary, inputs, actions⟩
          simp [hm, ht, hb, he] at edge
          exact edge.1
      · simp [hm, ht, hb] at edge
        exact False.elim (ok edge.2)

end Relico.Reverse
