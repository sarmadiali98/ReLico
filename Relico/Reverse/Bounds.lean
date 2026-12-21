import Relico.Reverse.Scheduler

set_option autoImplicit false

namespace Relico.Reverse

theorem delayed_advances (tag : Tag) (delay : Nat) :
    tag.before (tag.delayed delay) = true := by
  by_cases h : delay = 0
  · simp [Tag.before, Tag.delayed, h]
  · simp [Tag.before, Tag.delayed, h]
    omega

theorem zero_delay_same_time (tag : Tag) :
    (tag.delayed 0).time = tag.time := rfl

theorem positive_delay_resets_micro (tag : Tag) (delay : Nat) (h : delay ≠ 0) :
    (tag.delayed delay).micro = 0 := by
  simp [Tag.delayed, h]

end Relico.Reverse
