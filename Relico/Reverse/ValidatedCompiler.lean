import Relico.Reverse.TargetExplorer
import Relico.Reverse.FiniteExplorer
import Relico.Reverse.Transfer

set_option autoImplicit false

namespace Relico.Reverse

open FiniteExplorer FiniteBisim

def sourceStates (p : Program) (cfg : BackendConfig) : List ExplorerState :=
  explore (sourceNext p cfg.horizon) 5000 0 [initialSource p]

def targetStates (p : Program) (raw : List RawEdge) : List TargetState :=
  explore (targetNext p raw) 5000 0 [initialTarget]

def translationCheck (p : Program) (cfg : BackendConfig) (raw : List RawEdge)
    (relation : Relation) (fuel : Nat) : Bool :=
  let ss := sourceStates p cfg
  let ts := targetStates p raw
  decide (ExplorerState.fault ∉ ss ∧ TargetState.fault ∉ ts) &&
    !(ss.any fun s => match s with
      | .work _ _ _ => (sourceNext p cfg.horizon s).isEmpty
      | _ => false) &&
    !(ts.any fun t => match t with
      | .atNode _ _ _ => (targetNext p raw t).isEmpty
      | _ => false) &&
    validateBoth (sourceNext p cfg.horizon) ss (initialSource p)
      (targetNext p raw) ts initialTarget relation fuel

def progressCheck (p : Program) (cfg : BackendConfig) (raw : List RawEdge)
    (sourceRanks targetRanks : List Nat) : Bool :=
  rankCheck (graph (sourceNext p cfg.horizon) (sourceStates p cfg)) sourceRanks &&
  rankCheck (graph (targetNext p raw) (targetStates p raw)) targetRanks

-- The raw graph is supplied by the complete RMC run on the emitted text.
-- A failed or incomplete exploration cannot yield a validated model.
def compileValidated (p : Program) (cfg : BackendConfig) (q : SafetyQuery)
    (raw : List RawEdge) (relation : Relation) (fuel : Nat)
    (sourceRanks targetRanks : List Nat) : Except String (String × String) := do
  let model ← compileRebeca p cfg q
  if translationCheck p cfg raw relation fuel && progressCheck p cfg raw sourceRanks targetRanks then return model
  else throw "bounded translation validation failed"

def Corresponds (p : Program) (cfg : BackendConfig) (raw : List RawEdge)
    (relation : Relation) : Prop :=
  let rel := Paired (sourceStates p cfg) (targetStates p raw) relation
  rel (initialSource p) initialTarget ∧ ∀ s t, rel s t →
    (∀ l s', (l,s') ∈ sourceNext p cfg.horizon s →
      ∃ t', NextWeak (targetNext p raw) t l t' ∧ rel s' t') ∧
    (∀ l t', (l,t') ∈ targetNext p raw t →
      ∃ s', NextWeak (sourceNext p cfg.horizon) s l s' ∧ rel s' t')

theorem translationCheck_sound (p : Program) (cfg : BackendConfig) (raw : List RawEdge)
    (r : Relation) (fuel : Nat) (h : translationCheck p cfg raw r fuel = true) :
    Corresponds p cfg raw r := by
  simp only [translationCheck, Bool.and_eq_true] at h
  obtain ⟨_, hv⟩ := h
  exact validateBoth_sound _ _ _ _ _ _ _ _ hv

theorem compileValidated_sound (p : Program) (cfg : BackendConfig) (q : SafetyQuery)
    (raw : List RawEdge) (r : Relation) (fuel : Nat) (sr tr : List Nat) (model : String × String)
    (h : compileValidated p cfg q raw r fuel sr tr = .ok model) :
    compileRebeca p cfg q = .ok model ∧ Corresponds p cfg raw r ∧
      progressCheck p cfg raw sr tr = true := by
  unfold compileValidated at h
  cases hc : compileRebeca p cfg q with
  | error e =>
    simp [hc, bind, Except.bind] at h
  | ok m =>
    cases hv : translationCheck p cfg raw r fuel with
    | false => simp [hc, hv, bind, Except.bind, throw] at h
    | true =>
      cases hp : progressCheck p cfg raw sr tr with
      | false => simp [hc, hv, hp, bind, Except.bind, throw] at h
      | true =>
        have hm : m = model := by
          simpa [hc, hv, hp, bind, Except.bind, pure, Except.pure] using h
        subst m
        exact ⟨rfl, translationCheck_sound _ _ _ _ _ hv, rfl⟩

-- The validated relation transfers all finite post-reaction safety queries.
theorem validated_safety (p : Program) (cfg : BackendConfig) (raw : List RawEdge)
    (r : Relation) (h : Corresponds p cfg raw r) (q : SafetyQuery)
    (safe : ∀ labels s, VisibleTrace (sourceNext p cfg.horizon) (initialSource p) labels s →
      ∀ l ∈ labels, LabelSafe q l) :
    ∀ labels t, VisibleTrace (targetNext p raw) initialTarget labels t →
      ∀ l ∈ labels, LabelSafe q l := by
  apply safety_transfer (rel := Paired (sourceStates p cfg) (targetStates p raw) r)
    (fun s t hr l t' he => (h.2 s t hr).2 l t' he) h.1 q safe

-- A successful target safety check transfers back to the LF source.
theorem validated_safety_reflection (p : Program) (cfg : BackendConfig) (raw : List RawEdge)
    (r : Relation) (h : Corresponds p cfg raw r) (q : SafetyQuery)
    (safe : ∀ labels t, VisibleTrace (targetNext p raw) initialTarget labels t →
      ∀ l ∈ labels, LabelSafe q l) :
    ∀ labels s, VisibleTrace (sourceNext p cfg.horizon) (initialSource p) labels s →
      ∀ l ∈ labels, LabelSafe q l := by
  apply safety_transfer (rel := fun t s => Paired (sourceStates p cfg) (targetStates p raw) r s t)
    (fun t s hr l s' he => (h.2 s t hr).1 l s' he) h.1 q safe

-- The executable target safety check and the correspondence certificate
-- jointly establish the source query over every published tag.
theorem checked_safety_reflection (p : Program) (cfg : BackendConfig) (raw : List RawEdge)
    (r : Relation) (fuel : Nat) (q : SafetyQuery)
    (valid : translationCheck p cfg raw r fuel = true)
    (safe : safetyCheck (targetNext p raw) (targetStates p raw) q = true) :
    ∀ labels s, VisibleTrace (sourceNext p cfg.horizon) (initialSource p) labels s →
      ∀ l ∈ labels, LabelSafe q l := by
  have hv := valid
  simp only [translationCheck, validateBoth, Bool.and_eq_true] at hv
  have hc : closedCheck (targetNext p raw) (targetStates p raw) = true := hv.2.1.1.2
  have hi : initialTarget ∈ targetStates p raw := by
    exact List.mem_iff_getElem.mpr ⟨0, by
      have h := hv.2.1.2
      simp only [decide_eq_true_eq] at h
      obtain ⟨_, ht, _⟩ := h
      exact (List.getElem?_eq_some_iff.mp ht).choose, by
      have h := hv.2.1.2
      simp only [decide_eq_true_eq] at h
      obtain ⟨_, ht, _⟩ := h
      exact (List.getElem?_eq_some_iff.mp ht).choose_spec⟩
  exact validated_safety_reflection p cfg raw r (translationCheck_sound _ _ _ _ _ valid) q
    (fun _ _ trace => safetyCheck_sound (closedCheck_sound _ _ hc) safe hi trace)

theorem validated_source_progress (p : Program) (cfg : BackendConfig) (raw : List RawEdge)
    (r : Relation) (fuel : Nat) (sr tr : List Nat)
    (valid : translationCheck p cfg raw r fuel = true)
    (progress : progressCheck p cfg raw sr tr = true)
    {i n : Nat} {s t : ExplorerState} (hi : (sourceStates p cfg)[i]? = some s)
    (path : NextTauN (sourceNext p cfg.horizon) n s t) : n ≤ sr[i]?.getD 0 := by
  have hv := valid
  simp only [translationCheck, validateBoth, Bool.and_eq_true] at hv
  have hp := progress
  simp only [progressCheck, Bool.and_eq_true] at hp
  exact tau_length_bound _ _ (closedCheck_sound _ _ hv.2.1.1.1) sr hp.1 hi path

theorem validated_target_progress (p : Program) (cfg : BackendConfig) (raw : List RawEdge)
    (r : Relation) (fuel : Nat) (sr tr : List Nat)
    (valid : translationCheck p cfg raw r fuel = true)
    (progress : progressCheck p cfg raw sr tr = true)
    {i n : Nat} {s t : TargetState} (hi : (targetStates p raw)[i]? = some s)
    (path : NextTauN (targetNext p raw) n s t) : n ≤ tr[i]?.getD 0 := by
  have hv := valid
  simp only [translationCheck, validateBoth, Bool.and_eq_true] at hv
  have hp := progress
  simp only [progressCheck, Bool.and_eq_true] at hp
  exact tau_length_bound _ _ (closedCheck_sound _ _ hv.2.1.1.2) tr hp.2 hi path

end Relico.Reverse
