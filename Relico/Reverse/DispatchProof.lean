import Relico.Reverse.Specification

set_option autoImplicit false

namespace Relico.Reverse

-- Label the declarative source step with the processed reaction. Disabled
-- reactions are included here and can be hidden in the observation projection.
inductive Process (p : Program) (tag : Tag) (startup : Bool) :
    SourceWork → Id → SourceWork → Prop where
  | process (s : SourceWork) (r : Reaction) (next : TagWork)
      (member : r ∈ s.remaining)
      (ready : ∀ pred ∈ s.remaining, ¬ Precedes p pred r)
      (effect : runReaction p tag startup s.work r = .ok next) :
      Process p tag startup s r.id
        { remaining := s.remaining.filter (fun x => x.id != r.id), work := next }

theorem process_is_source_step {p : Program} {tag : Tag} {startup : Bool}
    {s s' : SourceWork} {id : Id} (h : Process p tag startup s id s') :
    SourceStep p tag startup s s' := by
  cases h with
  | process r next member ready effect =>
    exact .process _ r next member ready effect

theorem source_step_is_process {p : Program} {tag : Tag} {startup : Bool}
    {s s' : SourceWork} (h : SourceStep p tag startup s s') :
    ∃ id, Process p tag startup s id s' := by
  cases h with
  | process r next member ready effect =>
    exact ⟨r.id, .process _ r next member ready effect⟩

-- The abstract dispatch stage records no choice of reaction. Selection occurs
-- at commit, so every source choice remains available after dispatch.
inductive DispatchState where
  | idle (work : SourceWork)
  | ready (work : SourceWork)
  deriving Repr, DecidableEq

inductive DispatchStep (p : Program) (tag : Tag) (startup : Bool) :
    DispatchState → Option Id → DispatchState → Prop where
  | dispatch (s : SourceWork) : DispatchStep p tag startup (.idle s) none (.ready s)
  | commit {s s' : SourceWork} {id : Id} :
      Process p tag startup s id s' →
      DispatchStep p tag startup (.ready s) (some id) (.idle s')

def DispatchRel (s : SourceWork) : DispatchState → Prop
  | .idle t | .ready t => s = t

inductive DispatchWeak (p : Program) (tag : Tag) (startup : Bool) :
    DispatchState → Id → DispatchState → Prop where
  | direct {a b : DispatchState} {id : Id} :
      DispatchStep p tag startup a (some id) b → DispatchWeak p tag startup a id b
  | dispatch {a b c : DispatchState} {id : Id} :
      DispatchStep p tag startup a none b →
      DispatchWeak p tag startup b id c → DispatchWeak p tag startup a id c

theorem dispatch_forward {p : Program} {tag : Tag} {startup : Bool}
    {s s' : SourceWork} {q : DispatchState} {id : Id}
    (rel : DispatchRel s q) (step : Process p tag startup s id s') :
    ∃ q', DispatchWeak p tag startup q id q' ∧ DispatchRel s' q' := by
  cases q with
  | idle t =>
    have h : s = t := rel
    subst t
    exact ⟨.idle s', .dispatch (.dispatch s) (.direct (.commit step)), rfl⟩
  | ready t =>
    have h : s = t := rel
    subst t
    exact ⟨.idle s', .direct (.commit step), rfl⟩

theorem dispatch_backward {p : Program} {tag : Tag} {startup : Bool}
    {s : SourceWork} {q q' : DispatchState} {label : Option Id}
    (rel : DispatchRel s q) (step : DispatchStep p tag startup q label q') :
    (label = none ∧ DispatchRel s q') ∨
      ∃ id s', label = some id ∧ Process p tag startup s id s' ∧ DispatchRel s' q' := by
  cases step with
  | dispatch t => exact .inl ⟨rfl, rel⟩
  | commit h =>
    rename_i t t' id
    have e : s = t := rel
    subst t
    exact .inr ⟨id, t', rfl, h, rfl⟩

-- Administrative transitions cannot form a silent cycle.
theorem dispatch_tau_only {p : Program} {tag : Tag} {startup : Bool}
    {q q' : DispatchState} (h : DispatchStep p tag startup q none q') :
    ∃ s, q = .idle s ∧ q' = .ready s := by
  cases h with
  | dispatch s => exact ⟨s, rfl, rfl⟩

theorem dispatch_no_tau_chain {p : Program} {tag : Tag} {startup : Bool}
    {a b c : DispatchState} (h : DispatchStep p tag startup a none b)
    (k : DispatchStep p tag startup b none c) : False := by
  cases h
  cases k

theorem process_decreases {p : Program} {tag : Tag} {startup : Bool}
    {s s' : SourceWork} {id : Id} (h : Process p tag startup s id s') :
    s'.remaining.length < s.remaining.length := by
  cases h with
  | process r next member ready effect =>
    apply List.length_filter_lt_length_iff_exists.mpr
    exact ⟨r, member, by simp⟩

inductive ProcessTrace (p : Program) (tag : Tag) (startup : Bool) :
    SourceWork → List Id → SourceWork → Prop where
  | nil (s : SourceWork) : ProcessTrace p tag startup s [] s
  | cons {s t u : SourceWork} {id : Id} {ids : List Id} :
      Process p tag startup s id t → ProcessTrace p tag startup t ids u →
      ProcessTrace p tag startup s (id :: ids) u

inductive DispatchTrace (p : Program) (tag : Tag) (startup : Bool) :
    DispatchState → List Id → DispatchState → Prop where
  | nil (q : DispatchState) : DispatchTrace p tag startup q [] q
  | cons {q q' q'' : DispatchState} {id : Id} {ids : List Id} :
      DispatchWeak p tag startup q id q' → DispatchTrace p tag startup q' ids q'' →
      DispatchTrace p tag startup q (id :: ids) q''

theorem process_trace_bound {p : Program} {tag : Tag} {startup : Bool}
    {s s' : SourceWork} {ids : List Id} (h : ProcessTrace p tag startup s ids s') :
    ids.length + s'.remaining.length ≤ s.remaining.length := by
  induction h with
  | nil => simp
  | cons head tail ih =>
    have ht := process_decreases head
    simp only [List.length_cons]
    omega

theorem dispatch_trace_forward {p : Program} {tag : Tag} {startup : Bool}
    {s s' : SourceWork} {ids : List Id} (h : ProcessTrace p tag startup s ids s')
    {q : DispatchState} (rel : DispatchRel s q) :
    ∃ q', DispatchTrace p tag startup q ids q' ∧ DispatchRel s' q' := by
  induction h generalizing q with
  | nil s => exact ⟨q, .nil q, rel⟩
  | cons head tail ih =>
    obtain ⟨q', hq, hr⟩ := dispatch_forward rel head
    obtain ⟨q'', ht, he⟩ := ih hr
    exact ⟨q'', .cons hq ht, he⟩

theorem dispatch_weak_backward {p : Program} {tag : Tag} {startup : Bool}
    {q q' : DispatchState} {id : Id} (h : DispatchWeak p tag startup q id q')
    {s : SourceWork} (rel : DispatchRel s q) :
    ∃ s', Process p tag startup s id s' ∧ DispatchRel s' q' := by
  induction h generalizing s with
  | direct step =>
    rcases dispatch_backward rel step with ⟨bad, _⟩ | ⟨_, s', eq, hs, hr⟩
    · contradiction
    · cases Option.some.inj eq
      exact ⟨s', hs, hr⟩
  | dispatch step rest ih =>
    rcases dispatch_backward rel step with ⟨_, hr⟩ | ⟨_, _, bad, _⟩
    · exact ih hr
    · contradiction

theorem dispatch_trace_backward {p : Program} {tag : Tag} {startup : Bool}
    {q q' : DispatchState} {ids : List Id} (h : DispatchTrace p tag startup q ids q')
    {s : SourceWork} (rel : DispatchRel s q) :
    ∃ s', ProcessTrace p tag startup s ids s' ∧ DispatchRel s' q' := by
  induction h generalizing s with
  | nil q => exact ⟨s, .nil s, rel⟩
  | cons head tail ih =>
    obtain ⟨s', hs, hr⟩ := dispatch_weak_backward head rel
    obtain ⟨s'', ht, he⟩ := ih hr
    exact ⟨s'', .cons hs ht, he⟩

-- Any boundary predicate transfers along these related executions.
theorem dispatch_safety_transfer {p : Program} {tag : Tag} {startup : Bool}
    (safe : SourceWork → Prop) (initial : SourceWork) (ids : List Id)
    (h : ∀ s, ProcessTrace p tag startup initial ids s → safe s)
    {q : DispatchState} (trace : DispatchTrace p tag startup (.idle initial) ids q) :
    ∃ s, DispatchRel s q ∧ safe s := by
  obtain ⟨s, hs, hr⟩ := dispatch_trace_backward trace (show DispatchRel initial (.idle initial) from rfl)
  exact ⟨s, hr, h s hs⟩

end Relico.Reverse
