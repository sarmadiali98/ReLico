import Relico.Reverse.Specification

set_option autoImplicit false

namespace Relico.Reverse

-- Rebecs with a direct dependency must execute in producer-before-consumer order.
-- This backend requires the instantaneous owner graph to be acyclic as well.
def ownerEdge (p : Program) (a b : Id) : Bool :=
  a != b && p.reactions.any (fun r =>
    r.owner == a && p.reactions.any (fun s => s.owner == b && depends p r s))

def ownerTopo (edge : Id → Id → Bool) : Nat → List Id → Option (List Id)
  | _, [] => some []
  | 0, _ :: _ => none
  | fuel + 1, remaining@(_ :: _) => do
    let next ← remaining.find? (fun b => !(remaining.any (fun a => edge a b)))
    let tail ← ownerTopo edge fuel (remaining.filter (· != next))
    return next :: tail

structure PriorityPlan where
  owners : List Id
  reactions : List Id
  deriving Repr, DecidableEq

def priorityPlan (p : Program) : Except String PriorityPlan := do
  let reactions ← check p
  let some owners := ownerTopo (ownerEdge p) p.owners.length p.owners
    | throw "instantaneous reactor dependency cycle for priority backend"
  return { owners, reactions := reactions.map (·.id) }

-- Lower numeric values denote higher priority.
def PriorityPlan.actorPriority (plan : PriorityPlan) (owner : Id) : Option Nat :=
  if plan.owners.contains owner then some (plan.owners.idxOf owner + 1) else none

-- Reserve priority 1 for ingress and startup message servers.
def PriorityPlan.reactionPriority (plan : PriorityPlan) (reaction : Id) : Option Nat :=
  if plan.reactions.contains reaction then some (plan.reactions.idxOf reaction + 2) else none

-- Bounded superdense tags are encoded into Rebeca arrival times.
-- The caller must establish the microstep bound for every reachable tag.
def encodeTag (radix : Nat) (tag : Tag) : Option Nat :=
  if radix > 0 && tag.micro < radix then some (tag.time * radix + tag.micro) else none

def encodedDelay (radix : Nat) (source dest : Tag) : Option Nat := do
  let src ← encodeTag radix source
  let dst ← encodeTag radix dest
  if dst < src then none else some (dst - src)

theorem encode_same_time (radix time micro : Nat) (h : micro < radix) :
    encodeTag radix ⟨time, micro⟩ = some (time * radix + micro) := by
  have hr : radix > 0 := by omega
  simp [encodeTag, hr, h]

theorem tag_encoding_strict (radix : Nat) (a b : Tag)
    (ha : a.micro < radix)
    (hab : a.time < b.time ∨ (a.time = b.time ∧ a.micro < b.micro)) :
    a.time * radix + a.micro < b.time * radix + b.micro := by
  rcases hab with ht | ⟨ht, hm⟩
  · have hmul : (a.time + 1) * radix ≤ b.time * radix :=
      Nat.mul_le_mul_right radix (by omega)
    simp only [Nat.add_mul, Nat.one_mul] at hmul
    omega
  · rw [ht]
    omega

theorem tag_encoding_injective (radix : Nat) (a b : Tag)
    (ha : a.micro < radix) (hb : b.micro < radix)
    (h : a.time * radix + a.micro = b.time * radix + b.micro) : a = b := by
  have ht : a.time = b.time := by
    rcases Nat.lt_trichotomy a.time b.time with lt | eq | gt
    · have hs := tag_encoding_strict radix a b ha (.inl lt)
      omega
    · exact eq
    · have hs := tag_encoding_strict radix b a hb (.inl gt)
      omega
  have hm : a.micro = b.micro := by rw [ht] at h; omega
  cases a
  cases b
  simp_all

theorem encoded_positive_delay (radix time micro delay : Nat)
    (hm : micro < radix) (hd : 0 < delay) :
    encodedDelay radix ⟨time, micro⟩ ⟨time + delay, 0⟩ =
      some (delay * radix - micro) := by
  have hr : 0 < radix := by omega
  have hmul : radix ≤ delay * radix := by
    have h := Nat.mul_le_mul_right radix (show 1 ≤ delay by omega)
    simpa using h
  simp [encodedDelay, encodeTag, hr, hm, Nat.add_mul]
  omega

theorem encoded_zero_delay (radix time micro : Nat) (h : micro + 1 < radix) :
    encodedDelay radix ⟨time, micro⟩ ⟨time, micro + 1⟩ = some 1 := by
  have hm : micro < radix := by omega
  have hr : radix > 0 := by omega
  simp [encodedDelay, encodeTag, hr, hm, h]
  omega

end Relico.Reverse
