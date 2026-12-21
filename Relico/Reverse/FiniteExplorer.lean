import Relico.Reverse.FiniteBisim

set_option autoImplicit false

namespace Relico.Reverse.FiniteExplorer

open FiniteBisim

variable {S : Type} [DecidableEq S]

def graph (next : S → List (Option EventLabel × S)) (states : List S) : Graph :=
  letI : BEq S := instBEqOfDecidableEq
  (List.range states.length).flatMap fun i =>
    (states[i]?).toList.flatMap fun s =>
      (next s).filterMap fun (l,t) =>
        (states.idxOf? t).map fun j => { src := i, label := l, dst := j }

def Closed (next : S → List (Option EventLabel × S)) (states : List S) : Prop :=
  ∀ s ∈ states, ∀ e ∈ next s, e.2 ∈ states

def closedCheck (next : S → List (Option EventLabel × S)) (states : List S) : Bool :=
  states.all fun s => (next s).all fun e => decide (e.2 ∈ states)

theorem closedCheck_sound (next : S → List (Option EventLabel × S)) (states : List S)
    (h : closedCheck next states = true) : Closed next states := by
  intro s hs e he
  have h' := List.all_eq_true.mp h s hs
  exact of_decide_eq_true (List.all_eq_true.mp h' e he)

-- The explorer is untrusted for termination. A separate closure check
-- rejects truncated explorations.
def explore (next : S → List (Option EventLabel × S)) : Nat → Nat → List S → List S
  | 0, _, states => states
  | fuel+1, i, states =>
    match states[i]? with
    | none => states
    | some s =>
      let updated := (next s).foldl (fun acc e =>
        if e.2 ∈ acc then acc else acc ++ [e.2]) states
      explore next fuel (i+1) updated

theorem graph_step (next : S → List (Option EventLabel × S)) (states : List S)
    (closed : Closed next states) {i : Nat} {s : S} (hi : states[i]? = some s)
    {l : Option EventLabel} {t : S} (ht : (l,t) ∈ next s) :
    ∃ j, states[j]? = some t ∧ Step (graph next states) i l j := by
  letI : BEq S := instBEqOfDecidableEq
  have hs : s ∈ states := by
    obtain ⟨h, he⟩ := List.getElem?_eq_some_iff.mp hi
    exact List.mem_iff_getElem.mpr ⟨i, h, he⟩
  have ht' := closed s hs (l,t) ht
  have hex : ∃ j, states.idxOf? t = some j := by
    have := List.isSome_idxOf?.mpr ht'
    cases he : states.idxOf? t with
    | none => simp [he] at this
    | some j => exact ⟨j, rfl⟩
  obtain ⟨j, hj⟩ := hex
  have hj' : states[j]? = some t := by
    obtain ⟨h, he, _⟩ := List.idxOf?_eq_some_iff.mp hj
    exact List.getElem?_eq_some_iff.mpr ⟨h, he⟩
  refine ⟨j, hj', ?_⟩
  unfold Step graph
  simp only [List.mem_flatMap, List.mem_range, List.mem_filterMap]
  obtain ⟨h, _⟩ := List.getElem?_eq_some_iff.mp hi
  exact ⟨i, h, s, by simp [hi], (l,t), ht, by simp [hj]⟩

theorem graph_step_sound (next : S → List (Option EventLabel × S)) (states : List S)
    {i j : Nat} {s : S} (hi : states[i]? = some s) {l : Option EventLabel}
    (h : Step (graph next states) i l j) :
    ∃ t, states[j]? = some t ∧ (l,t) ∈ next s := by
  letI : BEq S := instBEqOfDecidableEq
  unfold Step graph at h
  simp only [List.mem_flatMap, List.mem_range, List.mem_filterMap] at h
  obtain ⟨i', _, s', hs', ⟨l',t⟩, ht, he⟩ := h
  simp only [Option.mem_toList] at hs'
  cases hj : states.idxOf? t with
  | none => simp [hj] at he
  | some j' =>
    simp [hj] at he
    obtain ⟨rfl, rfl, rfl⟩ := he
    have hs : s' = s := Option.some.inj (hs'.symm.trans hi)
    subst s'
    obtain ⟨h, ht', _⟩ := List.idxOf?_eq_some_iff.mp hj
    exact ⟨t, List.getElem?_eq_some_iff.mpr ⟨h, ht'⟩, ht⟩

inductive NextTau (next : S → List (Option EventLabel × S)) : S → S → Prop where
  | refl (s : S) : NextTau next s s
  | cons {s t u : S} : (none,t) ∈ next s → NextTau next t u → NextTau next s u

def NextWeak (next : S → List (Option EventLabel × S)) (s : S) : Option EventLabel → S → Prop
  | none, t => NextTau next s t
  | some l, t => ∃ x y, NextTau next s x ∧ (some l,y) ∈ next x ∧ NextTau next y t

theorem lift_tau (next : S → List (Option EventLabel × S)) (states : List S)
    {i j : Nat} {s : S} (hi : states[i]? = some s)
    (h : Tau (graph next states) i j) :
    ∃ t, states[j]? = some t ∧ NextTau next s t := by
  induction h generalizing s with
  | refl => exact ⟨s, hi, .refl s⟩
  | cons head tail ih =>
    obtain ⟨t, ht, he⟩ := graph_step_sound next states hi head
    obtain ⟨u, hu, hr⟩ := ih ht
    exact ⟨u, hu, .cons he hr⟩

theorem lift_weak (next : S → List (Option EventLabel × S)) (states : List S)
    {i j : Nat} {s : S} {l : Option EventLabel} (hi : states[i]? = some s)
    (h : Weak (graph next states) i l j) :
    ∃ t, states[j]? = some t ∧ NextWeak next s l t := by
  cases l with
  | none => exact lift_tau next states hi h
  | some l =>
    obtain ⟨x,y,hx,he,hy⟩ := h
    obtain ⟨sx, hsx, htx⟩ := lift_tau next states hi hx
    obtain ⟨sy, hsy, hxy⟩ := graph_step_sound next states hsx he
    obtain ⟨t, ht, hyt⟩ := lift_tau next states hsy hy
    exact ⟨t, ht, sx, sy, htx, hxy, hyt⟩

def Represents (states : List S) (r : Relation) (s : S) (b : Nat) : Prop :=
  ∃ i, states[i]? = some s ∧ Related r i b

-- A checked graph certificate induces a weak bisimulation on the actual
-- successor function, including every successor of every represented state.
theorem certificate_sound (next : S → List (Option EventLabel × S)) (states : List S)
    (target : Graph) (r : Relation) (fuel : Nat)
    (closed : Closed next states) (valid : check (graph next states) target r fuel = true)
    {s : S} {b : Nat} (rel : Represents states r s b) :
    (∀ l t, (l,t) ∈ next s → ∃ b', Weak target b l b' ∧ Represents states r t b') ∧
    (∀ l b', Step target b l b' → ∃ t, NextWeak next s l t ∧ Represents states r t b') := by
  obtain ⟨i, hi, hr⟩ := rel
  have bis := check_sound _ _ _ _ valid i b hr
  constructor
  · intro l t ht
    obtain ⟨j, hj, he⟩ := graph_step next states closed hi ht
    obtain ⟨b', hw, hr'⟩ := bis.1 _ _ he
    exact ⟨b', hw, j, hj, hr'⟩
  · intro l b' he
    obtain ⟨j, hw, hr'⟩ := bis.2 _ _ he
    obtain ⟨t, ht, hs⟩ := lift_weak next states hi hw
    exact ⟨t, hs, j, ht, hr'⟩

def validate (next : S → List (Option EventLabel × S)) (states : List S) (initial : S)
    (target : Graph) (r : Relation) (fuel : Nat) : Bool :=
  closedCheck next states && decide (states[0]? = some initial) &&
    decide ((0,0) ∈ r) && FiniteBisim.check (graph next states) target r fuel

theorem validate_sound (next : S → List (Option EventLabel × S)) (states : List S)
    (initial : S) (target : Graph) (r : Relation) (fuel : Nat)
    (ok : validate next states initial target r fuel = true) :
    ∃ b, b = 0 ∧ Represents states r initial b ∧
      ∀ s b, Represents states r s b →
        (∀ l t, (l,t) ∈ next s → ∃ b', Weak target b l b' ∧ Represents states r t b') ∧
        (∀ l b', Step target b l b' → ∃ t, NextWeak next s l t ∧ Represents states r t b') := by
  simp only [validate, Bool.and_eq_true, decide_eq_true_eq] at ok
  obtain ⟨⟨⟨hc, hi⟩, hr⟩, hb⟩ := ok
  exact ⟨0, rfl, ⟨0, hi, hr⟩, fun _ _ h =>
    certificate_sound next states target r fuel (closedCheck_sound _ _ hc) hb h⟩

variable {T : Type} [DecidableEq T]

def Paired (ss : List S) (ts : List T) (r : Relation) (s : S) (t : T) : Prop :=
  ∃ i j, ss[i]? = some s ∧ ts[j]? = some t ∧ Related r i j

def validateBoth (sn : S → List (Option EventLabel × S)) (ss : List S) (si : S)
    (tn : T → List (Option EventLabel × T)) (ts : List T) (ti : T)
    (r : Relation) (fuel : Nat) : Bool :=
  closedCheck sn ss && closedCheck tn ts &&
    decide (ss[0]? = some si ∧ ts[0]? = some ti ∧ (0,0) ∈ r) &&
    FiniteBisim.check (graph sn ss) (graph tn ts) r fuel

theorem validateBoth_sound (sn : S → List (Option EventLabel × S)) (ss : List S) (si : S)
    (tn : T → List (Option EventLabel × T)) (ts : List T) (ti : T)
    (r : Relation) (fuel : Nat)
    (ok : validateBoth sn ss si tn ts ti r fuel = true) :
    Paired ss ts r si ti ∧ ∀ s t, Paired ss ts r s t →
      (∀ l s', (l,s') ∈ sn s → ∃ t', NextWeak tn t l t' ∧ Paired ss ts r s' t') ∧
      (∀ l t', (l,t') ∈ tn t → ∃ s', NextWeak sn s l s' ∧ Paired ss ts r s' t') := by
  simp only [validateBoth, Bool.and_eq_true, decide_eq_true_eq] at ok
  obtain ⟨⟨⟨hs, ht⟩, hi, hj, hr⟩, hb⟩ := ok
  have cs := closedCheck_sound _ _ hs
  have ct := closedCheck_sound _ _ ht
  refine ⟨⟨0, 0, hi, hj, hr⟩, ?_⟩
  intro s t rel
  obtain ⟨i,j,hi',hj',hr'⟩ := rel
  have bis := check_sound _ _ _ _ hb i j hr'
  constructor
  · intro l s' he
    obtain ⟨i', hi'', he'⟩ := graph_step sn ss cs hi' he
    obtain ⟨j', hw, hr''⟩ := bis.1 _ _ he'
    obtain ⟨t', hj'', ht'⟩ := lift_weak tn ts hj' hw
    exact ⟨t', ht', i', j', hi'', hj'', hr''⟩
  · intro l t' he
    obtain ⟨j', hj'', he'⟩ := graph_step tn ts ct hj' he
    obtain ⟨i', hw, hr''⟩ := bis.2 _ _ he'
    obtain ⟨s', hi'', hs'⟩ := lift_weak sn ss hi' hw
    exact ⟨s', hs', i', j', hi'', hj'', hr''⟩

def rankCheck (g : Graph) (ranks : List Nat) : Bool :=
  g.all fun e => e.label.isSome || (ranks[e.dst]?.getD 0 < ranks[e.src]?.getD 0)

theorem rankCheck_sound (g : Graph) (ranks : List Nat) (h : rankCheck g ranks = true)
    {a b : Nat} (edge : Step g a none b) :
    ranks[b]?.getD 0 < ranks[a]?.getD 0 := by
  have he := List.all_eq_true.mp h {src := a, label := none, dst := b} edge
  simpa [rankCheck] using he

inductive NextTauN (next : S → List (Option EventLabel × S)) : Nat → S → S → Prop where
  | zero (s : S) : NextTauN next 0 s s
  | succ {n : Nat} {s t u : S} : (none,t) ∈ next s → NextTauN next n t u →
      NextTauN next (n+1) s u

-- A checked rank rules out infinite internal execution of the normalized
-- system. Terminal keeper spinning is removed only at verified spin sinks.
theorem tau_length_bound (next : S → List (Option EventLabel × S)) (states : List S)
    (closed : Closed next states) (ranks : List Nat)
    (ok : rankCheck (graph next states) ranks = true)
    {n i : Nat} {s t : S} (hi : states[i]? = some s)
    (h : NextTauN next n s t) : n ≤ ranks[i]?.getD 0 := by
  induction h generalizing i with
  | zero => omega
  | succ head tail ih =>
    obtain ⟨j, hj, he⟩ := graph_step next states closed hi head
    have hl := rankCheck_sound _ _ ok he
    have hn := ih hj
    omega

end Relico.Reverse.FiniteExplorer
