import Relico.Reverse.ValidatedCompiler

set_option autoImplicit false

namespace Relico.Reverse
open FiniteExplorer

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

-- A bounded witness search over the actual source transition system. The
-- witness must reach a visible snapshot carrying this commit's queried value.
def coversCommit (q : SafetyQuery) (tag : Tag) (c : Id × Store) : EventLabel → Bool
  | .fault => false
  | .snapshot t entries => t == tag && entries.any (fun d =>
      d.1 == c.1 && lookup d.2 q.state == lookup c.2 q.state)

def publicationSearch (p : Program) (horizon : Nat) (q : SafetyQuery) (tag : Tag) (c : Id × Store) :
    Nat → ExplorerState → Bool
  | 0, _ => false
  | n+1, s => (sourceNext p horizon s).any fun (label, dest) =>
      match label with
      | some l => coversCommit q tag c l
      | none => publicationSearch p horizon q tag c n dest

theorem publicationSearch_sound (p : Program) (horizon : Nat) (q : SafetyQuery)
    (tag : Tag) (c : Id × Store) (n : Nat) (s : ExplorerState)
    (h : publicationSearch p horizon q tag c n s = true) :
    ∃ l dest, NextWeak (sourceNext p horizon) s (some l) dest ∧ coversCommit q tag c l = true := by
  induction n generalizing s with
  | zero => simp [publicationSearch] at h
  | succ n ih =>
    simp only [publicationSearch, List.any_eq_true] at h
    obtain ⟨⟨label, dest⟩, he, hp⟩ := h
    cases label with
    | none =>
      obtain ⟨l, d, hw, hc⟩ := ih dest hp
      obtain ⟨x, y, hx, hxy, hy⟩ := hw
      exact ⟨l, d, ⟨x, y, .cons he hx, hxy, hy⟩, hc⟩
    | some l =>
      exact ⟨l, dest, ⟨s, dest, .refl s, he, .refl dest⟩, hp⟩

-- Every outgoing step must either publish the matching observation or
-- continue the bounded search. A dead end is rejected.
def publicationAll (p : Program) (horizon : Nat) (q : SafetyQuery) (tag : Tag)
    (c : Id × Store) : Nat → ExplorerState → Bool
  | 0, _ => false
  | n+1, s =>
    let edges := sourceNext p horizon s
    !edges.isEmpty && edges.all (fun (label, dest) =>
      match label with
      | some l => coversCommit q tag c l
      | none => publicationAll p horizon q tag c n dest)

theorem publicationAll_step (p : Program) (horizon : Nat) (q : SafetyQuery)
    (tag : Tag) (c : Id × Store) (n : Nat) (s : ExplorerState)
    (h : publicationAll p horizon q tag c (n+1) s = true)
    {label : Option EventLabel} {dest : ExplorerState}
    (edge : (label, dest) ∈ sourceNext p horizon s) :
    (match label with
      | some l => coversCommit q tag c l
      | none => publicationAll p horizon q tag c n dest) = true := by
  simp only [publicationAll, Bool.and_eq_true] at h
  have hh := List.all_eq_true.mp h.2 (label, dest) edge
  cases label <;> exact hh

theorem publicationAll_sound (p : Program) (horizon : Nat) (q : SafetyQuery)
    (tag : Tag) (c : Id × Store) (n : Nat) (s : ExplorerState)
    (h : publicationAll p horizon q tag c n s = true) :
    publicationSearch p horizon q tag c n s = true := by
  induction n generalizing s with
  | zero => simp [publicationAll] at h
  | succ n ih =>
    have hn : (sourceNext p horizon s).isEmpty = false := by
      have hh := h
      simp only [publicationAll, Bool.and_eq_true] at hh
      simpa using hh.1
    obtain ⟨e, he⟩ := List.exists_mem_of_ne_nil _ (List.isEmpty_eq_false_iff.mp hn)
    have step := publicationAll_step p horizon q tag c n s h he
    rcases e with ⟨label, dest⟩
    simp only [publicationSearch, List.any_eq_true]
    refine ⟨(label, dest), he, ?_⟩
    cases label with
    | none => exact ih dest step
    | some l => exact step

def publicationAudit (p : Program) (cfg : BackendConfig) (q : SafetyQuery) :
    ExplorerState → Bool
  | .work tag startup w => w.work.commits.all fun c =>
      c.1 != q.reaction || publicationAll p cfg.horizon q tag c (w.remaining.length + 1) (.work tag startup w)
  | _ => true

theorem publicationAudit_sound (p : Program) (cfg : BackendConfig) (q : SafetyQuery)
    (h : (sourceStates p cfg).all (publicationAudit p cfg q) = true)
    {tag : Tag} {startup : Bool} {w : SourceWork}
    (mem : ExplorerState.work tag startup w ∈ sourceStates p cfg)
    {c : Id × Store} (hc : c ∈ w.work.commits) (hq : c.1 = q.reaction) :
    ∃ l dest, NextWeak (sourceNext p cfg.horizon) (.work tag startup w) (some l) dest ∧
      coversCommit q tag c l = true := by
  have ha := List.all_eq_true.mp h _ mem
  have hb := List.all_eq_true.mp ha c hc
  simp only [hq, bne_self_eq_false, Bool.false_or] at hb
  exact publicationSearch_sound p cfg.horizon q tag c _ _
    (publicationAll_sound p cfg.horizon q tag c _ _ hb)

theorem coversCommit_safe (q : SafetyQuery) (tag : Tag) (c : Id × Store) (l : EventLabel)
    (hq : c.1 = q.reaction) (cover : coversCommit q tag c l = true)
    (safe : LabelSafe q l) : lookup c.2 q.state = some q.expected := by
  cases l with
  | fault => simp [coversCommit] at cover
  | snapshot t entries =>
    simp only [coversCommit, Bool.and_eq_true, beq_iff_eq] at cover
    obtain ⟨_, cover⟩ := cover
    simp only [List.any_eq_true, Bool.and_eq_true, beq_iff_eq] at cover
    obtain ⟨d, hd, hi, hv⟩ := cover
    exact hv.symm.trans (safe d hd (hi.trans hq))

theorem VisibleTrace.prepend {A : Type} {next : A → List (Option EventLabel × A)}
    {a b c : A} {labels : List EventLabel} {l : Option EventLabel}
    (edge : (l,b) ∈ next a) (tail : VisibleTrace next b labels c) :
    VisibleTrace next a (l.toList ++ labels) c := by
  cases l with
  | none =>
    cases tail with
    | nil h => exact .nil (.cons edge h)
    | cons head rest =>
      obtain ⟨x,y,hx,hxy,hy⟩ := head
      exact .cons ⟨x,y,.cons edge hx,hxy,hy⟩ rest
  | some l =>
    exact .cons ⟨a,b,.refl a,edge,.refl b⟩ tail

theorem Reach.prependTrace {A : Type} {next : A → List (Option EventLabel × A)}
    {a b : A} (path : Reach next a b) :
    ∀ {c labels}, VisibleTrace next b labels c →
      ∃ pref, VisibleTrace next a (pref ++ labels) c := by
  induction path with
  | refl => intro c labels trace; exact ⟨[], trace⟩
  | @step a b l path edge ih =>
    intro c labels trace
    obtain ⟨pref, hp⟩ := ih (VisibleTrace.prepend edge trace)
    exact ⟨pref ++ l.toList, by simpa [List.append_assoc] using hp⟩

theorem reachableCommit_safe (p : Program) (cfg : BackendConfig) (q : SafetyQuery)
    (closed : FiniteExplorer.Closed (sourceNext p cfg.horizon) (sourceStates p cfg))
    (initial : initialSource p ∈ sourceStates p cfg)
    (audit : (sourceStates p cfg).all (publicationAudit p cfg q) = true)
    (safe : ∀ labels s, VisibleTrace (sourceNext p cfg.horizon) (initialSource p) labels s →
      ∀ l ∈ labels, LabelSafe q l)
    {tag : Tag} {startup : Bool} {w : SourceWork}
    (path : Reach (sourceNext p cfg.horizon) (initialSource p) (.work tag startup w))
    {c : Id × Store} (hc : c ∈ w.work.commits) (hq : c.1 = q.reaction) :
    lookup c.2 q.state = some q.expected := by
  obtain ⟨l, dest, hw, hl⟩ :=
    publicationAudit_sound p cfg q audit (path.mem_closed closed initial) hc hq
  obtain ⟨pref, trace⟩ := path.prependTrace (.cons hw (.nil (.refl dest)))
  have hs := safe _ _ trace l (List.mem_append_right pref (by simp))
  exact coversCommit_safe q tag c l hq hl hs

-- The executable checker uses these checks together.
def researchCheck (p : Program) (cfg : BackendConfig) (q : SafetyQuery)
    (raw : List RawEdge) (r : FiniteBisim.Relation) (fuel : Nat)
    (sr tr : List Nat) : Bool :=
  translationCheck p cfg raw r fuel && progressCheck p cfg raw sr tr &&
    reachableBufferCheck p cfg q && (sourceStates p cfg).all (publicationAudit p cfg q)

-- A negative verdict requires a present, unequal value in a snapshot.
def badObservation (q : SafetyQuery) : EventLabel → Prop
  | .fault => False
  | .snapshot _ entries => ∃ c ∈ entries, c.1 = q.reaction ∧
      ∃ v, lookup c.2 q.state = some v ∧ v ≠ q.expected

def badObservationB (q : SafetyQuery) : EventLabel → Bool
  | .fault => false
  | .snapshot _ entries => entries.any fun c =>
      c.1 == q.reaction && match lookup c.2 q.state with
        | none => false
        | some v => v != q.expected

theorem badObservationB_sound (q : SafetyQuery) (l : EventLabel)
    (h : badObservationB q l = true) : badObservation q l ∧ ¬ LabelSafe q l := by
  cases l with
  | fault => simp [badObservationB] at h
  | snapshot tag entries =>
    simp only [badObservationB, List.any_eq_true, Bool.and_eq_true, beq_iff_eq] at h
    obtain ⟨c, hc, hi, hv⟩ := h
    cases he : lookup c.2 q.state with
    | none => simp [he] at hv
    | some v =>
      have hn : v ≠ q.expected := by simpa [he] using hv
      exact ⟨⟨c, hc, hi, v, he, hn⟩, fun safe => hn (Option.some.inj (he.symm.trans (safe c hc hi)))⟩

-- Search for a reachable unsafe visible label, including its silent prefix.
def violationSearch (p : Program) (raw : List RawEdge) (q : SafetyQuery) :
    Nat → TargetState → Bool
  | 0, _ => false
  | n+1, s => (targetNext p raw s).any fun (label, dest) =>
      match label with
      | none => violationSearch p raw q n dest
      | some l => badObservationB q l || violationSearch p raw q n dest

theorem labelSafeB_complete (q : SafetyQuery) (l : EventLabel) (h : LabelSafe q l) :
    labelSafeB q l = true := by
  cases l with
  | fault => exact False.elim h
  | snapshot tag entries =>
    apply List.all_eq_true.mpr
    intro c hc
    by_cases he : c.1 = q.reaction
    · simp [he, h c hc he]
    · simp [he]

theorem violationSearch_sound (p : Program) (raw : List RawEdge) (q : SafetyQuery)
    (n : Nat) (s : TargetState) (h : violationSearch p raw q n s = true) :
    ∃ labels dest l, VisibleTrace (targetNext p raw) s labels dest ∧
      l ∈ labels ∧ badObservation q l := by
  induction n generalizing s with
  | zero => simp [violationSearch] at h
  | succ n ih =>
    simp only [violationSearch, List.any_eq_true] at h
    obtain ⟨⟨label, dest⟩, edge, hp⟩ := h
    cases label with
    | none =>
      obtain ⟨ls, d, l, ht, hm, hb⟩ := ih dest hp
      exact ⟨ls, d, l, VisibleTrace.prepend edge ht, hm, hb⟩
    | some l =>
      simp only [Bool.or_eq_true] at hp
      rcases hp with bad | more
      · have hb := (badObservationB_sound q l bad).1
        exact ⟨[l], dest, l, VisibleTrace.prepend edge (.nil (.refl dest)), by simp, hb⟩
      · obtain ⟨ls, d, k, ht, hm, hb⟩ := ih dest more
        exact ⟨l :: ls, d, k, VisibleTrace.prepend edge ht, by simp [hm], hb⟩

def researchVerdictCheck (p : Program) (cfg : BackendConfig) (q : SafetyQuery)
    (raw : List RawEdge) (r : FiniteBisim.Relation) (fuel : Nat) (sr tr : List Nat) : Bool :=
  researchCheck p cfg q raw r fuel sr tr &&
    (safetyCheck (targetNext p raw) (targetStates p raw) q ||
      violationSearch p raw q ((targetStates p raw).length + 1) initialTarget)

theorem researchCheck_positive (p : Program) (cfg : BackendConfig) (q : SafetyQuery)
    (raw : List RawEdge) (r : FiniteBisim.Relation) (fuel : Nat) (sr tr : List Nat)
    (accepted : researchCheck p cfg q raw r fuel sr tr = true)
    (safe : safetyCheck (targetNext p raw) (targetStates p raw) q = true) :
    ∀ labels s, VisibleTrace (sourceNext p cfg.horizon) (initialSource p) labels s →
      ∀ l ∈ labels, LabelSafe q l := by
  have h := accepted
  simp only [researchCheck, Bool.and_eq_true] at h
  exact checked_safety_reflection p cfg raw r fuel q h.1.1.1 safe

-- Every queried successful commit in a reachable work state is safe,
-- including commits not yet published at that state.
theorem researchCheck_commit_safe (p : Program) (cfg : BackendConfig) (q : SafetyQuery)
    (raw : List RawEdge) (r : FiniteBisim.Relation) (fuel : Nat) (sr tr : List Nat)
    (accepted : researchCheck p cfg q raw r fuel sr tr = true)
    (safe : safetyCheck (targetNext p raw) (targetStates p raw) q = true)
    {tag : Tag} {startup : Bool} {w : SourceWork}
    (path : Reach (sourceNext p cfg.horizon) (initialSource p) (.work tag startup w))
    {c : Id × Store} (hc : c ∈ w.work.commits) (hq : c.1 = q.reaction) :
    lookup c.2 q.state = some q.expected := by
  have h := accepted
  simp only [researchCheck, Bool.and_eq_true] at h
  have hv := h.1.1.1
  simp only [translationCheck, validateBoth, Bool.and_eq_true] at hv
  have closed := FiniteExplorer.closedCheck_sound _ _ hv.2.1.1.1
  have initial : initialSource p ∈ sourceStates p cfg := by
    have hi := hv.2.1.2
    simp only [decide_eq_true_eq] at hi
    exact List.mem_iff_getElem?.mpr ⟨0, hi.1⟩
  exact reachableCommit_safe p cfg q closed initial h.2
    (researchCheck_positive p cfg q raw r fuel sr tr accepted safe) path hc hq

-- A target violation must be a reachable published observation.
theorem researchCheck_negative (p : Program) (cfg : BackendConfig) (q : SafetyQuery)
    (raw : List RawEdge) (r : FiniteBisim.Relation) (fuel : Nat) (sr tr : List Nat)
    (accepted : researchCheck p cfg q raw r fuel sr tr = true)
    {labels : List EventLabel} {t : TargetState}
    (trace : VisibleTrace (targetNext p raw) initialTarget labels t)
    {l : EventLabel} (_member : l ∈ labels) (bad : ¬ LabelSafe q l) :
    ∃ s, VisibleTrace (sourceNext p cfg.horizon) (initialSource p) labels s ∧ ¬ LabelSafe q l := by
  have h := accepted
  simp only [researchCheck, Bool.and_eq_true] at h
  have corr := translationCheck_sound p cfg raw r fuel h.1.1.1
  obtain ⟨s, hs, _⟩ := trace_transfer
    (sn := sourceNext p cfg.horizon) (tn := targetNext p raw)
    (rel := FiniteExplorer.Paired (sourceStates p cfg) (targetStates p raw) r)
    (fun s t hr label t' edge => (corr.2 s t hr).2 label t' edge) corr.1 trace
  exact ⟨s, hs, bad⟩

theorem researchVerdictCheck_positive (p : Program) (cfg : BackendConfig) (q : SafetyQuery)
    (raw : List RawEdge) (r : FiniteBisim.Relation) (fuel : Nat) (sr tr : List Nat)
    (accepted : researchVerdictCheck p cfg q raw r fuel sr tr = true)
    (safe : safetyCheck (targetNext p raw) (targetStates p raw) q = true) :
    (∀ labels s, VisibleTrace (sourceNext p cfg.horizon) (initialSource p) labels s →
      ∀ l ∈ labels, LabelSafe q l) ∧
    (∀ {tag startup w}, Reach (sourceNext p cfg.horizon) (initialSource p)
      (.work tag startup w) → ∀ c ∈ w.work.commits, c.1 = q.reaction →
      lookup c.2 q.state = some q.expected) := by
  have h := accepted
  simp only [researchVerdictCheck, Bool.and_eq_true] at h
  exact ⟨researchCheck_positive p cfg q raw r fuel sr tr h.1 safe,
    fun path c hc hq => researchCheck_commit_safe p cfg q raw r fuel sr tr h.1 safe path hc hq⟩

theorem researchVerdictCheck_negative (p : Program) (cfg : BackendConfig) (q : SafetyQuery)
    (raw : List RawEdge) (r : FiniteBisim.Relation) (fuel : Nat) (sr tr : List Nat)
    (accepted : researchVerdictCheck p cfg q raw r fuel sr tr = true)
    (bad : safetyCheck (targetNext p raw) (targetStates p raw) q = false) :
    ∃ labels s l, VisibleTrace (sourceNext p cfg.horizon) (initialSource p) labels s ∧
      l ∈ labels ∧ badObservation q l := by
  simp only [researchVerdictCheck, Bool.and_eq_true, Bool.or_eq_true, bad,
    Bool.false_eq_true, false_or] at accepted
  obtain ⟨labels, t, l, ht, hl, hb⟩ := violationSearch_sound p raw q _ _ accepted.2
  obtain ⟨s, hs, _⟩ := trace_transfer
    (sn := sourceNext p cfg.horizon) (tn := targetNext p raw)
    (rel := FiniteExplorer.Paired (sourceStates p cfg) (targetStates p raw) r)
    (fun s t hr label t' edge =>
      ((translationCheck_sound p cfg raw r fuel (by
        have h := accepted.1
        simp only [researchCheck, Bool.and_eq_true] at h
        exact h.1.1.1)).2 s t hr).2 label t' edge)
    (translationCheck_sound p cfg raw r fuel (by
      have h := accepted.1
      simp only [researchCheck, Bool.and_eq_true] at h
      exact h.1.1.1)).1 ht
  exact ⟨labels, s, l, hs, hl, hb⟩

end Relico.Reverse
