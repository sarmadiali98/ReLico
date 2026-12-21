import Relico.Reverse.Scheduler

set_option autoImplicit false

namespace Relico.Reverse

theorem repeatTimer_time (p : Program) (tag : Tag) (d next : Delivery)
    (h : repeatTimer p tag d = some next) :
    ∃ a ∈ p.actions, a.id = d.port ∧ a.timerOffset.isSome ∧
      ∃ period, a.timerPeriod = some period ∧ next = timerDelivery a.id (tag.time + period) := by
  unfold repeatTimer at h
  split at h
  · contradiction
  · cases ha : p.actions.find? (fun a => a.id == d.port && a.timerOffset.isSome) with
    | none => simp [ha] at h
    | some a =>
      cases hp : a.timerPeriod with
      | none => simp [ha, hp] at h
      | some period =>
        simp [ha, hp] at h
        have hm := List.find?_some ha
        have hmem := List.mem_of_find?_eq_some ha
        simp only [Bool.and_eq_true, beq_iff_eq] at hm
        exact ⟨a, hmem, hm.1, hm.2, period, hp, h.symm⟩

theorem repeatTimer_advances (p : Program) (tag : Tag) (d next : Delivery)
    (positive : ∀ a ∈ p.actions, ∀ n, a.timerPeriod = some n → 0 < n)
    (h : repeatTimer p tag d = some next) :
    tag.before next.tag = true ∧ next.tag.micro = 0 := by
  obtain ⟨a, ha, _, _, period, hp, hn⟩ := repeatTimer_time p tag d next h
  have hpos := positive a ha period hp
  subst next
  simp [Tag.before, timerDelivery]
  omega

theorem timer_period_encoding (radix time period : Nat) :
    (time + period) * radix = time * radix + period * radix := by
  exact Nat.add_mul time period radix

end Relico.Reverse
