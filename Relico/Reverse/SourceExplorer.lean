import Relico.Reverse.DispatchProof
import Relico.Reverse.FiniteBisim

set_option autoImplicit false

namespace Relico.Reverse

def BeforeList (a b : Reaction) : List Reaction → Prop
  | [] => False
  | x :: xs => (x = a ∧ b ∈ xs) ∨ BeforeList a b xs

def beforeListDecidable (a b : Reaction) : (xs : List Reaction) → Decidable (BeforeList a b xs)
  | [] => isFalse (by simp [BeforeList])
  | x :: xs => by
    letI := beforeListDecidable a b xs
    change Decidable ((x = a ∧ b ∈ xs) ∨ BeforeList a b xs)
    exact inferInstance

attribute [instance, reducible] beforeListDecidable

theorem beforeList_iff (a b : Reaction) (xs : List Reaction) :
    BeforeList a b xs ↔ ∃ pre mid post, xs = pre ++ a :: mid ++ b :: post := by
  induction xs with
  | nil => simp [BeforeList]
  | cons x xs ih =>
    constructor
    · intro h
      rcases h with ⟨h, hb⟩ | h
      · subst x
        obtain ⟨mid, post, he⟩ := List.mem_iff_append.mp hb
        exact ⟨[], mid, post, by simp [he]⟩
      · obtain ⟨pre, mid, post, he⟩ := ih.mp h
        exact ⟨x :: pre, mid, post, by simp [he]⟩
    · rintro ⟨pre, mid, post, he⟩
      cases pre with
      | nil =>
        simp at he
        obtain ⟨hx, hxs⟩ := he
        subst x
        left
        exact ⟨rfl, by simp [hxs]⟩
      | cons y pre =>
        simp at he
        obtain ⟨_, hxs⟩ := he
        right
        exact ih.mpr ⟨pre, mid, post, by simpa [List.append_assoc] using hxs⟩

instance declaredBeforeDecidable (p : Program) (a b : Reaction) :
    Decidable (DeclaredBefore p a b) :=
  decidable_of_iff (BeforeList a b p.reactions) (beforeList_iff a b p.reactions)

instance precedesDecidable (p : Program) (a b : Reaction) : Decidable (Precedes p a b) := by
  unfold Precedes DirectDependency
  infer_instance

-- Store fields are normalized in declaration order, independently of the
-- internal order used by the interpreter's association lists.
def localFields (owner : Id) (states : Store) : List StateDecl → Store
  | [] => []
  | s :: rest =>
    let tail := localFields owner states rest
    if s.owner != owner then tail
    else match lookup states s.id with
      | none => tail
      | some v => (s.id, v) :: tail

def localObservation (p : Program) (r : Reaction) (states : Store) : Store :=
  localFields r.owner states p.states

theorem lookup_cons (key id : Id) (v : Val) (rest : Store) :
    lookup ((key,v) :: rest) id = (if key = id then some v else lookup rest id) := by
  by_cases h : key = id <;> simp [lookup, h]

theorem lookup_localFields_none (owner id : Id) (states : Store) (decls : List StateDecl)
    (h : lookup states id = none) : lookup (localFields owner states decls) id = none := by
  induction decls with
  | nil => rfl
  | cons d ds ih =>
    by_cases ho : d.owner = owner
    · cases hv : lookup states d.id with
      | none => simpa [localFields, ho, hv] using ih
      | some v =>
        have hi : d.id ≠ id := by
          intro he
          rw [he, h] at hv
          contradiction
        simpa [localFields, ho, hv, lookup_cons, hi] using ih
    · simpa [localFields, ho] using ih

theorem lookup_localFields (owner id : Id) (states : Store) (decls : List StateDecl)
    (h : ∃ s ∈ decls, s.id = id ∧ s.owner = owner) :
    lookup (localFields owner states decls) id = lookup states id := by
  induction decls with
  | nil => simp at h
  | cons d ds ih =>
    by_cases ho : d.owner = owner
    · by_cases hi : d.id = id
      · subst id
        cases hv : lookup states d.id with
        | none =>
          simpa [localFields, ho, hv] using (lookup_localFields_none owner d.id states ds hv)
        | some v => simp [localFields, ho, hv, lookup_cons]
      · have ht : ∃ s ∈ ds, s.id = id ∧ s.owner = owner := by
          obtain ⟨s, hs, he, heo⟩ := h
          rcases List.mem_cons.mp hs with rfl | hs
          · exact False.elim (hi he)
          · exact ⟨s, hs, he, heo⟩
        cases hv : lookup states d.id <;> simpa [localFields, ho, hv, lookup_cons, hi] using ih ht
    · have ht : ∃ s ∈ ds, s.id = id ∧ s.owner = owner := by
        obtain ⟨s, hs, he, heo⟩ := h
        rcases List.mem_cons.mp hs with rfl | hs
        · exact False.elim (ho heo)
        · exact ⟨s, hs, he, heo⟩
      simpa [localFields, ho] using ih ht

def tagObservation (p : Program) (tag : Tag) (commits : List (Id × Store)) : Option EventLabel :=
  let entries := p.reactions.filterMap fun r =>
    (commits.find? (fun c => c.1 == r.id)).map fun c => (r.id, localObservation p r c.2)
  if entries.isEmpty then none else some (.snapshot tag entries)

inductive ExplorerState where
  | work (tag : Tag) (startup : Bool) (source : SourceWork)
  | done
  | fault
  deriving Repr, DecidableEq

def initialSource (p : Program) : ExplorerState :=
  .work ⟨0,0⟩ true {
    remaining := p.reactions
    work := {
      boundary := { states := p.states.map (fun s => (s.id, s.initial)), pending := initialPending p }
      inputs := [], outputs := [], fired := [], actions := initialTimerValues p } }

def sourceNext (p : Program) (horizon : Nat) : ExplorerState → List (Option EventLabel × ExplorerState)
  | .done | .fault => []
  | .work tag startup s =>
    if s.remaining.isEmpty then
      match minimumTag s.work.boundary.pending with
      | none => [(tagObservation p tag s.work.commits, .done)]
      | some t =>
        if t.time > horizon then [(tagObservation p tag s.work.commits, .done)]
        else if !tag.before t then [(some .fault, .fault)]
        else match takeTag p s.work.boundary t with
          | .error _ => [(some .fault, .fault)]
          | .ok (boundary, inputs, actions) =>
            [(tagObservation p tag s.work.commits, .work t false {
              remaining := p.reactions
              work := { boundary, inputs, actions, outputs := [], fired := [] } })]
    else
      (s.remaining.filter (fun r => decide (∀ pred ∈ s.remaining, ¬ Precedes p pred r))).map fun r =>
        match runReaction p tag startup s.work r with
        | .error _ => (some .fault, .fault)
        | .ok work =>
          (none, .work tag startup {
            remaining := s.remaining.filter (fun x => x.id != r.id), work })

-- Each successful reaction edge is an instance of the declarative rule.
theorem sourceNext_reaction_sound (p : Program) (horizon : Nat) (tag : Tag)
    (startup : Bool) (s : SourceWork) (label : Option EventLabel) (next : ExplorerState)
    (nonempty : s.remaining.isEmpty = false)
    (h : (label, next) ∈ sourceNext p horizon (.work tag startup s))
    (notFault : next ≠ .fault) :
    ∃ r work, r ∈ s.remaining ∧
      (∀ pred ∈ s.remaining, ¬ Precedes p pred r) ∧
      runReaction p tag startup s.work r = .ok work ∧
      next = .work tag startup { remaining := s.remaining.filter (fun x => x.id != r.id), work } ∧
      label = none := by
  simp only [sourceNext, nonempty, Bool.false_eq_true, ↓reduceIte,
    List.mem_map, List.mem_filter] at h
  obtain ⟨r, ⟨hr, hp⟩, he⟩ := h
  have hp' : ∀ pred ∈ s.remaining, ¬ Precedes p pred r := of_decide_eq_true hp
  cases heval : runReaction p tag startup s.work r with
  | error e =>
    simp [heval] at he
    exact False.elim (notFault he.2.symm)
  | ok work =>
    simp only [heval] at he
    exact ⟨r, work, hr, hp', heval, (congrArg Prod.snd he).symm,
      (congrArg Prod.fst he).symm⟩

theorem sourceNext_reaction_complete (p : Program) (horizon : Nat) (tag : Tag)
    (startup : Bool) (s : SourceWork) (r : Reaction) (work : TagWork)
    (member : r ∈ s.remaining)
    (ready : ∀ pred ∈ s.remaining, ¬ Precedes p pred r)
    (effect : runReaction p tag startup s.work r = .ok work) :
    (none,
      ExplorerState.work tag startup {
        remaining := s.remaining.filter (fun x => x.id != r.id), work }) ∈
      sourceNext p horizon (.work tag startup s) := by
  have ne : s.remaining.isEmpty = false := by
    cases hs : s.remaining with
    | nil => simp [hs] at member
    | cons a rest => simp
  simp only [sourceNext, ne, Bool.false_eq_true, ↓reduceIte, List.mem_map,
    List.mem_filter]
  exact ⟨r, ⟨member, decide_eq_true ready⟩, by simp [effect]⟩

end Relico.Reverse
