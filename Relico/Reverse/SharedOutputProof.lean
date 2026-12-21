import Relico.Reverse.Scheduler

set_option autoImplicit false

namespace Relico.Reverse

theorem route_rejects_duplicate (p : Program) (tag : Tag) (work : TagWork)
    (output : Id) (value : Val) (already : (lookup work.outputs output).isSome = true) :
    route p tag work output value = .error "multiple writes to output at a tag" := by
  simp [route, already]

end Relico.Reverse
