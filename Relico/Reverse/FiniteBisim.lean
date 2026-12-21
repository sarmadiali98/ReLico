import Relico.Reverse.Syntax

set_option autoImplicit false

namespace Relico.Reverse.FiniteBisim

-- Finite transition systems. Labels are canonical observation strings and none
-- denotes an internal transition.
structure Edge where
  src : Nat
  label : Option EventLabel
  dst : Nat
  deriving Lean.ToJson, Lean.FromJson, Repr, DecidableEq, Inhabited

abbrev Graph := List Edge
abbrev Relation := List (Nat × Nat)

def Step (g : Graph) (a : Nat) (label : Option EventLabel) (b : Nat) : Prop :=
  { src := a, label, dst := b : Edge } ∈ g

inductive Tau (g : Graph) : Nat → Nat → Prop where
  | refl (a : Nat) : Tau g a a
  | cons {a b c : Nat} : Step g a none b → Tau g b c → Tau g a c

def Weak (g : Graph) (a : Nat) : Option EventLabel → Nat → Prop
  | none, b => Tau g a b
  | some l, b => ∃ x y, Tau g a x ∧ Step g x (some l) y ∧ Tau g y b

def tauReach (g : Graph) : Nat → Nat → Nat → Bool
  | 0, a, b => a == b
  | n+1, a, b => a == b || g.any (fun e =>
      e.src == a && e.label == none && tauReach g n e.dst b)

theorem tauReach_sound (g : Graph) (n a b : Nat) (h : tauReach g n a b = true) :
    Tau g a b := by
  induction n generalizing a with
  | zero =>
    have eq : a = b := by simpa [tauReach] using h
    subst b
    exact .refl _
  | succ n ih =>
    simp only [tauReach, Bool.or_eq_true, beq_iff_eq, List.any_eq_true,
      Bool.and_eq_true] at h
    rcases h with eq | ⟨e, he, ⟨hs, hl⟩, hr⟩
    · subst b; exact .refl _
    · subst a
      cases e with
      | mk src label dst =>
        simp only at hl
        subst label
        exact .cons he (ih dst hr)

def weakReach (g : Graph) (n a : Nat) (l : Option EventLabel) (b : Nat) : Bool :=
  match l with
  | none => tauReach g n a b
  | some _ => g.any (fun e =>
      e.label == l && tauReach g n a e.src && tauReach g n e.dst b)

theorem weakReach_sound (g : Graph) (n a : Nat) (l : Option EventLabel) (b : Nat)
    (h : weakReach g n a l b = true) : Weak g a l b := by
  cases l with
  | none => exact tauReach_sound g n a b h
  | some l =>
    simp only [weakReach, List.any_eq_true, Bool.and_eq_true, beq_iff_eq] at h
    obtain ⟨e, he, ⟨hl, ht⟩, hu⟩ := h
    refine ⟨e.src, e.dst, tauReach_sound _ _ _ _ ht, ?_, tauReach_sound _ _ _ _ hu⟩
    cases e with
    | mk src label dst =>
      simp only at hl
      subst label
      exact he

def Related (r : Relation) (a b : Nat) : Prop := (a,b) ∈ r

def Bisim (g h : Graph) (r : Relation) : Prop :=
  ∀ a b, Related r a b →
    (∀ l a', Step g a l a' → ∃ b', Weak h b l b' ∧ Related r a' b') ∧
    (∀ l b', Step h b l b' → ∃ a', Weak g a l a' ∧ Related r a' b')

def checkPair (g h : Graph) (r : Relation) (fuel a b : Nat) : Bool :=
  (g.all fun e => e.src != a || r.any (fun (x,y) =>
    x == e.dst && weakReach h fuel b e.label y)) &&
  (h.all fun e => e.src != b || r.any (fun (x,y) =>
    y == e.dst && weakReach g fuel a e.label x))

def check (g h : Graph) (r : Relation) (fuel : Nat) : Bool :=
  r.all (fun (a,b) => checkPair g h r fuel a b)

theorem check_sound (g h : Graph) (r : Relation) (fuel : Nat)
    (ok : check g h r fuel = true) : Bisim g h r := by
  intro a b hab
  have hp : checkPair g h r fuel a b = true :=
    List.all_eq_true.mp ok (a,b) hab
  simp only [checkPair, Bool.and_eq_true, List.all_eq_true] at hp
  constructor
  · intro l a' he
    have hx := hp.1 {src := a, label := l, dst := a'} he
    simp only [bne_self_eq_false, Bool.false_or, List.any_eq_true,
      Bool.and_eq_true, beq_iff_eq] at hx
    obtain ⟨⟨x,y⟩, hr, heq, hw⟩ := hx
    change x = a' at heq
    subst x
    exact ⟨y, weakReach_sound _ _ _ _ _ hw, hr⟩
  · intro l b' he
    have hx := hp.2 {src := b, label := l, dst := b'} he
    simp only [bne_self_eq_false, Bool.false_or, List.any_eq_true,
      Bool.and_eq_true, beq_iff_eq] at hx
    obtain ⟨⟨x,y⟩, hr, heq, hw⟩ := hx
    change y = b' at heq
    subst y
    exact ⟨x, weakReach_sound _ _ _ _ _ hw, hr⟩

end Relico.Reverse.FiniteBisim
