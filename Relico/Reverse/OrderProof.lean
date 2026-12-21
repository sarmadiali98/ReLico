import Relico.Reverse.PriorityPlan

set_option autoImplicit false

namespace Relico.Reverse

theorem ownerTopo_mem (edge : Id → Id → Bool) (fuel : Nat)
    (remaining result : List Id) (h : ownerTopo edge fuel remaining = some result) :
    ∀ r ∈ result, r ∈ remaining := by
  induction fuel generalizing remaining result with
  | zero =>
    cases remaining with
    | nil => simp [ownerTopo] at h; subst result; simp
    | cons a rest => simp [ownerTopo] at h
  | succ fuel ih =>
    cases remaining with
    | nil => simp [ownerTopo] at h; subst result; simp
    | cons a rest =>
      let all := a :: rest
      let pick := fun r => !(all.any (fun pred => edge pred r))
      change ((all.find? pick).bind (fun x =>
        (ownerTopo edge fuel (all.filter (· != x))).bind
          (fun xs => some (x :: xs)))) = some result at h
      cases hp : all.find? pick with
      | none => simp [hp] at h
      | some x =>
        cases ht : ownerTopo edge fuel (all.filter (· != x)) with
        | none => simp [hp, ht] at h
        | some xs =>
          have he : result = x :: xs := by simpa [hp, ht] using h.symm
          subst result
          intro r hr
          rcases List.mem_cons.mp hr with hr | hr
          · subst r; exact List.mem_of_find?_eq_some hp
          · exact (List.mem_filter.mp (ih _ _ ht r hr)).1

theorem ownerTopo_ordered (edge : Id → Id → Bool) (fuel : Nat)
    (remaining result : List Id) (h : ownerTopo edge fuel remaining = some result) :
    result.Pairwise (fun a b => edge b a = false) := by
  induction fuel generalizing remaining result with
  | zero =>
    cases remaining with
    | nil => simp [ownerTopo] at h; subst result; simp
    | cons a rest => simp [ownerTopo] at h
  | succ fuel ih =>
    cases remaining with
    | nil => simp [ownerTopo] at h; subst result; simp
    | cons a rest =>
      let all := a :: rest
      let pick := fun r => !(all.any (fun pred => edge pred r))
      change ((all.find? pick).bind (fun x =>
        (ownerTopo edge fuel (all.filter (· != x))).bind
          (fun xs => some (x :: xs)))) = some result at h
      cases hp : all.find? pick with
      | none => simp [hp] at h
      | some x =>
        cases ht : ownerTopo edge fuel (all.filter (· != x)) with
        | none => simp [hp, ht] at h
        | some xs =>
          have he : result = x :: xs := by simpa [hp, ht] using h.symm
          subst result
          apply List.pairwise_cons.mpr
          refine ⟨?_, ih _ _ ht⟩
          intro y hy
          have hy' := ownerTopo_mem edge fuel _ _ ht y hy
          have hy'' : y ∈ all := (List.mem_filter.mp hy').1
          have hx : pick x = true := List.find?_some hp
          have ha : all.any (fun pred => edge pred x) = false := by
            simpa [pick] using hx
          have hn := List.any_eq_false.mp ha y hy''
          cases hv : edge y x <;> simp_all

theorem ownerTopo_covers (edge : Id → Id → Bool) (fuel : Nat)
    (remaining result : List Id) (h : ownerTopo edge fuel remaining = some result) :
    ∀ r ∈ remaining, r ∈ result := by
  induction fuel generalizing remaining result with
  | zero =>
    cases remaining with
    | nil => simp
    | cons a rest => simp [ownerTopo] at h
  | succ fuel ih =>
    cases remaining with
    | nil => simp
    | cons a rest =>
      let all := a :: rest
      let pick := fun r => !(all.any (fun pred => edge pred r))
      change ((all.find? pick).bind (fun x =>
        (ownerTopo edge fuel (all.filter (· != x))).bind
          (fun xs => some (x :: xs)))) = some result at h
      cases hp : all.find? pick with
      | none => simp [hp] at h
      | some x =>
        cases ht : ownerTopo edge fuel (all.filter (· != x)) with
        | none => simp [hp, ht] at h
        | some xs =>
          have he : result = x :: xs := by simpa [hp, ht] using h.symm
          subst result
          intro r hr
          by_cases eq : r = x
          · subst r; simp
          · have hf : r ∈ all.filter (· != x) := List.mem_filter.mpr ⟨hr, by simpa using eq⟩
            exact List.mem_cons_of_mem _ (ih _ _ ht r hf)

-- Translate the pairwise order into the numeric priority used by the backend.
theorem pairwise_priority (edge : Id → Id → Bool) (order : List Id)
    (h : order.Pairwise (fun a b => edge b a = false))
    {a b : Id} (ha : a ∈ order) (hb : b ∈ order)
    (hne : a ≠ b) (he : edge a b = true) :
    order.idxOf a < order.idxOf b := by
  induction order with
  | nil => simp at ha
  | cons x xs ih =>
    obtain ⟨hh, ht⟩ := List.pairwise_cons.mp h
    by_cases ax : a = x
    · subst a
      have bx : b ≠ x := Ne.symm hne
      simp [List.idxOf_cons, cond_eq_ite, beq_iff_eq, Ne.symm bx]
    · have am : a ∈ xs := (List.mem_cons.mp ha).resolve_left ax
      by_cases bx : b = x
      · subst b
        have bad := hh a am
        simp [he] at bad
      · have bm : b ∈ xs := (List.mem_cons.mp hb).resolve_left bx
        have hlt := ih ht am bm
        simpa [List.idxOf_cons, cond_eq_ite, beq_iff_eq, ax, bx, Ne.symm ax, Ne.symm bx] using hlt

theorem planned_actor_priority (p : Program) (plan : PriorityPlan)
    (h : priorityPlan p = .ok plan) {a b : Id}
    (ha : a ∈ p.owners) (hb : b ∈ p.owners) (hne : a ≠ b)
    (he : ownerEdge p a b = true) :
    ∃ pa pb, plan.actorPriority a = some pa ∧ plan.actorPriority b = some pb ∧ pa < pb := by
  cases hc : check p with
  | error e =>
    simp [priorityPlan, hc, bind, Except.bind] at h
  | ok rs =>
    cases ht : ownerTopo (ownerEdge p) p.owners.length p.owners with
    | none =>
      simp [priorityPlan, hc, ht, bind, Except.bind, throw] at h
    | some owners =>
      have hp : plan = { owners := owners, reactions := rs.map (fun r : Reaction => r.id) } := by
        simpa [priorityPlan, hc, ht, bind, Except.instMonad, Except.bind, pure, Except.pure] using h.symm
      subst plan
      have am := ownerTopo_covers _ _ _ _ ht a ha
      have bm := ownerTopo_covers _ _ _ _ ht b hb
      have lt := pairwise_priority _ _ (ownerTopo_ordered _ _ _ _ ht) am bm hne he
      exact ⟨owners.idxOf a + 1, owners.idxOf b + 1,
        by simp [PriorityPlan.actorPriority, am],
        by simp [PriorityPlan.actorPriority, bm], by omega⟩

-- The stable Kahn sorter never invents a reaction.
theorem topoAux_mem (edge : Reaction → Reaction → Bool) (fuel : Nat)
    (remaining result : List Reaction) (h : topoAux edge fuel remaining = some result) :
    ∀ r ∈ result, r ∈ remaining := by
  induction fuel generalizing remaining result with
  | zero =>
    cases remaining with
    | nil => simp [topoAux] at h; subst result; simp
    | cons a rest => simp [topoAux] at h
  | succ fuel ih =>
    cases remaining with
    | nil => simp [topoAux] at h; subst result; simp
    | cons a rest =>
      let all := a :: rest
      let pick := fun r => !(all.any (fun pred => edge pred r))
      change ((all.find? pick).bind (fun x =>
        (topoAux edge fuel (all.filter (fun r => r.id != x.id))).bind
          (fun xs => some (x :: xs)))) = some result at h
      cases hp : all.find? pick with
      | none => simp [hp] at h
      | some x =>
        cases ht : topoAux edge fuel (all.filter (fun r => r.id != x.id)) with
        | none => simp [hp, ht] at h
        | some xs =>
          have hx : x ∈ all := List.mem_of_find?_eq_some hp
          have he : result = x :: xs := by
            simpa [hp, ht] using h.symm
          subst result
          intro r hr
          rcases List.mem_cons.mp hr with hr | hr
          · subst r; exact hx
          · have hm := ih _ _ ht r hr
            exact (List.mem_filter.mp hm).1

-- Every later result has no edge into an earlier result.
theorem topoAux_ordered (edge : Reaction → Reaction → Bool) (fuel : Nat)
    (remaining result : List Reaction) (h : topoAux edge fuel remaining = some result) :
    result.Pairwise (fun a b => edge b a = false) := by
  induction fuel generalizing remaining result with
  | zero =>
    cases remaining with
    | nil => simp [topoAux] at h; subst result; simp
    | cons a rest => simp [topoAux] at h
  | succ fuel ih =>
    cases remaining with
    | nil => simp [topoAux] at h; subst result; simp
    | cons a rest =>
      let all := a :: rest
      let pick := fun r => !(all.any (fun pred => edge pred r))
      change ((all.find? pick).bind (fun x =>
        (topoAux edge fuel (all.filter (fun r => r.id != x.id))).bind
          (fun xs => some (x :: xs)))) = some result at h
      cases hp : all.find? pick with
      | none => simp [hp] at h
      | some x =>
        cases ht : topoAux edge fuel (all.filter (fun r => r.id != x.id)) with
        | none => simp [hp, ht] at h
        | some xs =>
          have he : result = x :: xs := by simpa [hp, ht] using h.symm
          subst result
          apply List.pairwise_cons.mpr
          refine ⟨?_, ih _ _ ht⟩
          intro y hy
          have hy' := topoAux_mem edge fuel _ _ ht y hy
          have hy'' : y ∈ all := (List.mem_filter.mp hy').1
          have hx : pick x = true := List.find?_some hp
          have ha : all.any (fun pred => edge pred x) = false := by
            simpa [pick] using hx
          have hn := List.any_eq_false.mp ha y hy''
          cases hv : edge y x <;> simp_all

-- A successful sort covers every input identifier, even before assuming
-- identifier uniqueness.
theorem topoAux_covers (edge : Reaction → Reaction → Bool) (fuel : Nat)
    (remaining result : List Reaction) (h : topoAux edge fuel remaining = some result) :
    ∀ r ∈ remaining, ∃ x ∈ result, x.id = r.id := by
  induction fuel generalizing remaining result with
  | zero =>
    cases remaining with
    | nil => simp
    | cons a rest => simp [topoAux] at h
  | succ fuel ih =>
    cases remaining with
    | nil => simp
    | cons a rest =>
      let all := a :: rest
      let pick := fun r => !(all.any (fun pred => edge pred r))
      change ((all.find? pick).bind (fun x =>
        (topoAux edge fuel (all.filter (fun r => r.id != x.id))).bind
          (fun xs => some (x :: xs)))) = some result at h
      cases hp : all.find? pick with
      | none => simp [hp] at h
      | some x =>
        cases ht : topoAux edge fuel (all.filter (fun r => r.id != x.id)) with
        | none => simp [hp, ht] at h
        | some xs =>
          have he : result = x :: xs := by simpa [hp, ht] using h.symm
          subst result
          intro r hr
          by_cases eq : r.id = x.id
          · exact ⟨x, by simp, eq.symm⟩
          · have hf : r ∈ all.filter (fun r => r.id != x.id) :=
              List.mem_filter.mpr ⟨hr, by simpa using eq⟩
            obtain ⟨y, hy, heq⟩ := ih _ _ ht r hf
            exact ⟨y, List.mem_cons_of_mem _ hy, heq⟩

end Relico.Reverse
