import Relico.Reverse.FiniteExplorer
import Relico.Reverse.Rebeca
import Relico.Reverse.SourceExplorer

set_option autoImplicit false

namespace Relico.Reverse

open FiniteExplorer

variable {S T : Type}
variable {sn : S → List (Option EventLabel × S)}
variable {tn : T → List (Option EventLabel × T)}
variable {rel : S → T → Prop}

theorem nextTau_trans {sn : S → List (Option EventLabel × S)} {a b c : S}
    (h : NextTau sn a b) (k : NextTau sn b c) : NextTau sn a c := by
  induction h with
  | refl => exact k
  | cons head tail ih => exact .cons head (ih k)

-- Match any finite internal path in the target with an internal source path.
theorem match_tau
    (back : ∀ s t, rel s t → ∀ l t', (l,t') ∈ tn t →
      ∃ s', NextWeak sn s l s' ∧ rel s' t')
    {s : S} {t t' : T} (hr : rel s t) (h : NextTau tn t t') :
    ∃ s', NextTau sn s s' ∧ rel s' t' := by
  induction h generalizing s with
  | refl => exact ⟨s, .refl s, hr⟩
  | cons head tail ih =>
    obtain ⟨s', hs, hr'⟩ := back _ _ hr _ _ head
    obtain ⟨s'', ht, hr''⟩ := ih hr'
    exact ⟨s'', nextTau_trans hs ht, hr''⟩

theorem match_weak
    (back : ∀ s t, rel s t → ∀ l t', (l,t') ∈ tn t →
      ∃ s', NextWeak sn s l s' ∧ rel s' t')
    {s : S} {t t' : T} {l : Option EventLabel}
    (hr : rel s t) (h : NextWeak tn t l t') :
    ∃ s', NextWeak sn s l s' ∧ rel s' t' := by
  cases l with
  | none => exact match_tau back hr h
  | some label =>
    obtain ⟨x,y,hx,he,hy⟩ := h
    obtain ⟨sx,hsx,hrx⟩ := match_tau back hr hx
    obtain ⟨sy,hsy,hry⟩ := back _ _ hrx _ _ he
    obtain ⟨sz,hsz,hrz⟩ := match_tau back hry hy
    obtain ⟨a,b,ha,hab,hb⟩ := hsy
    exact ⟨sz, ⟨a,b,nextTau_trans hsx ha,hab,nextTau_trans hb hsz⟩, hrz⟩

inductive VisibleTrace {A : Type} (next : A → List (Option EventLabel × A)) :
    A → List EventLabel → A → Prop where
  | nil {a b} : NextTau next a b → VisibleTrace next a [] b
  | cons {a b c : A} {label : EventLabel} {labels : List EventLabel} :
      NextWeak next a (some label) b → VisibleTrace next b labels c →
      VisibleTrace next a (label :: labels) c

theorem trace_transfer
    (back : ∀ s t, rel s t → ∀ l t', (l,t') ∈ tn t →
      ∃ s', NextWeak sn s l s' ∧ rel s' t')
    {s : S} {t t' : T} {labels : List EventLabel}
    (hr : rel s t) (trace : VisibleTrace tn t labels t') :
    ∃ s', VisibleTrace sn s labels s' ∧ rel s' t' := by
  induction trace generalizing s with
  | nil h =>
    obtain ⟨s', hs, hr'⟩ := match_tau back hr h
    exact ⟨s', .nil hs, hr'⟩
  | cons head tail ih =>
    obtain ⟨s', hs, hr'⟩ := match_weak back hr head
    obtain ⟨s'', ht, hr''⟩ := ih hr'
    exact ⟨s'', .cons hs ht, hr''⟩

def LabelSafe (q : SafetyQuery) : EventLabel → Prop
  | .fault => False
  | .snapshot _ commits => ∀ c ∈ commits, c.1 = q.reaction →
      lookup c.2 q.state = some q.expected

def labelSafeB (q : SafetyQuery) : EventLabel → Bool
  | .fault => false
  | .snapshot _ commits => commits.all fun c =>
      c.1 != q.reaction || lookup c.2 q.state == some q.expected

theorem labelSafeB_sound (q : SafetyQuery) (l : EventLabel)
    (h : labelSafeB q l = true) : LabelSafe q l := by
  cases l with
  | fault => simp [labelSafeB] at h
  | snapshot tag commits =>
    intro c hc he
    have ht := List.all_eq_true.mp h c hc
    simp [he] at ht
    exact ht

def edgeSafeB (q : SafetyQuery) : Option EventLabel → Bool
  | none => true
  | some l => labelSafeB q l

def safetyCheck {A : Type} (next : A → List (Option EventLabel × A))
    (states : List A) (q : SafetyQuery) : Bool :=
  states.all fun s => (next s).all fun e => edgeSafeB q e.1

theorem tau_member {A : Type} {next : A → List (Option EventLabel × A)}
    {states : List A} (closed : Closed next states)
    {a b : A} (h : NextTau next a b) (ha : a ∈ states) : b ∈ states := by
  induction h with
  | refl => exact ha
  | cons head tail ih => exact ih (closed _ ha _ head)

theorem safetyCheck_sound {A : Type} {next : A → List (Option EventLabel × A)}
    {states : List A} (closed : Closed next states) {q : SafetyQuery}
    (ok : safetyCheck next states q = true) {a b : A} (ha : a ∈ states)
    {labels : List EventLabel} (trace : VisibleTrace next a labels b) :
    ∀ l ∈ labels, LabelSafe q l := by
  have edge {s t : A} {l : EventLabel} (hs : s ∈ states)
      (he : (some l,t) ∈ next s) : LabelSafe q l := by
    have h := List.all_eq_true.mp (List.all_eq_true.mp ok s hs) (some l,t) he
    exact labelSafeB_sound q l h
  have weak {s t : A} {l : EventLabel} (hs : s ∈ states)
      (hw : NextWeak next s (some l) t) : LabelSafe q l ∧ t ∈ states := by
    obtain ⟨x,y,hx,he,hy⟩ := hw
    have hm := tau_member closed hx hs
    exact ⟨edge hm he, tau_member closed hy (closed _ hm _ he)⟩
  induction trace with
  | nil h => simp
  | cons head tail ih =>
    obtain ⟨hh, hb⟩ := weak ha head
    intro l hl
    rcases List.mem_cons.mp hl with rfl | hl
    · exact hh
    · exact ih hb l hl

def CommitsSafe (q : SafetyQuery) (commits : List (Id × Store)) : Prop :=
  ∀ c ∈ commits, c.1 = q.reaction → lookup c.2 q.state = some q.expected

-- Reflection requires coverage of every raw commit, including its queried
-- value. This premise must be established for reachable commits separately.
theorem commitsSafe_of_labelSafe (q : SafetyQuery) (raw published : List (Id × Store))
    (coverage : ∀ c ∈ raw, c.1 = q.reaction →
      ∃ d ∈ published, d.1 = c.1 ∧ lookup d.2 q.state = lookup c.2 q.state)
    (safe : ∀ d ∈ published, d.1 = q.reaction →
      lookup d.2 q.state = some q.expected) : CommitsSafe q raw := by
  intro c hc hq
  obtain ⟨d, hd, hi, hv⟩ := coverage c hc hq
  exact hv.symm.trans (safe d hd (hi.trans hq))

-- A raw commit is represented when its reaction is declared and its ID
-- uniquely identifies it in the tag's commit list.
theorem tagObservation_member (p : Program) (tag : Tag) (commits : List (Id × Store))
    (c : Id × Store) (hc : c ∈ commits)
    (unique : ∀ d ∈ commits, d.1 = c.1 → d = c)
    (r : Reaction) (hr : r ∈ p.reactions) (hi : r.id = c.1) :
    ∃ entries, tagObservation p tag commits = some (.snapshot tag entries) ∧
      (r.id, localObservation p r c.2) ∈ entries := by
  have found : (commits.find? (fun d => d.1 == r.id)) = some c := by
    cases hf : commits.find? (fun d => d.1 == r.id) with
    | none =>
      have hn := List.find?_eq_none.mp hf c hc
      simp [hi] at hn
    | some d =>
      have hd := List.mem_of_find?_eq_some hf
      have hdtrue := List.find?_some hf
      have hdid : d.1 = r.id := beq_iff_eq.mp hdtrue
      have he : d.1 = c.1 := hdid.trans hi
      exact congrArg some (unique d hd he)
  let entries := p.reactions.filterMap fun a =>
    (commits.find? (fun d => d.1 == a.id)).map fun d => (a.id, localObservation p a d.2)
  have hm : (r.id, localObservation p r c.2) ∈ entries := by
    exact List.mem_filterMap.mpr ⟨r, hr, by simp [found]⟩
  have hn : entries.isEmpty = false := List.isEmpty_eq_false_iff.mpr (List.ne_nil_of_mem hm)
  refine ⟨entries, ?_, hm⟩
  change (if entries.isEmpty then none else some (EventLabel.snapshot tag entries)) = _
  simp [hn]

theorem commitsSafe_of_tagObservation (p : Program) (q : SafetyQuery) (tag : Tag)
    (commits : List (Id × Store))
    (unique : ∀ c ∈ commits, ∀ d ∈ commits, d.1 = c.1 → d = c)
    (declared : ∀ c ∈ commits, c.1 = q.reaction →
      ∃ r ∈ p.reactions, r.id = c.1 ∧
        ∃ s ∈ p.states, s.id = q.state ∧ s.owner = r.owner)
    (safe : ∀ l, tagObservation p tag commits = some l → LabelSafe q l) :
    CommitsSafe q commits := by
  intro c hc hq
  obtain ⟨r, hr, hi, hs⟩ := declared c hc hq
  obtain ⟨entries, he, hm⟩ := tagObservation_member p tag commits c hc (unique c hc) r hr hi
  have hl := safe _ he
  have hv := hl _ hm (hi.trans hq)
  have ho := lookup_localFields r.owner q.state c.2 p.states hs
  exact ho.symm.trans hv

-- Normalizing the source's global stores preserves the queried local value.
theorem tagObservation_safe (p : Program) (q : SafetyQuery) (tag : Tag)
    (commits : List (Id × Store))
    (owned : ∀ r ∈ p.reactions, r.id = q.reaction →
      ∃ s ∈ p.states, s.id = q.state ∧ s.owner = r.owner)
    (safe : CommitsSafe q commits) {label : EventLabel}
    (h : tagObservation p tag commits = some label) : LabelSafe q label := by
  unfold tagObservation at h
  dsimp only at h
  split at h
  · contradiction
  · cases Option.some.inj h
    intro c hc hq
    obtain ⟨r, hr, he⟩ := List.mem_filterMap.mp hc
    cases hf : commits.find? (fun c => c.1 == r.id) with
    | none => simp [hf] at he
    | some found =>
      simp [hf] at he
      subst c
      have hm : found ∈ commits := List.mem_of_find?_eq_some hf
      have hi : found.1 = r.id := by simpa using (List.find?_some hf)
      obtain ⟨decl, hd, hdid, hdo⟩ := owned r hr hq
      have hl := lookup_localFields r.owner q.state found.2 p.states
        ⟨decl, hd, hdid, hdo⟩
      exact hl.trans (safe found hm (hi.trans hq))

theorem safety_transfer
    (back : ∀ s t, rel s t → ∀ l t', (l,t') ∈ tn t →
      ∃ s', NextWeak sn s l s' ∧ rel s' t')
    {s : S} {t : T} (hr : rel s t) (q : SafetyQuery)
    (safe : ∀ labels s', VisibleTrace sn s labels s' → ∀ l ∈ labels, LabelSafe q l) :
    ∀ labels t', VisibleTrace tn t labels t' → ∀ l ∈ labels, LabelSafe q l := by
  intro labels t' ht
  obtain ⟨s', hs, _⟩ := trace_transfer back hr ht
  exact safe labels s' hs

end Relico.Reverse
