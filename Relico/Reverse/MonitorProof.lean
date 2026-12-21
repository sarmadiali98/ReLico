import Relico.Reverse.Rebeca

set_option autoImplicit false

namespace Relico.Reverse

-- A query samples the state immediately after the named reaction commits.
def violates (q : SafetyQuery) (commit : Id × Store) : Bool :=
  commit.1 == q.reaction && lookup commit.2 q.state != some q.expected

def updateBad (q : SafetyQuery) (bad : Bool) (commit : Id × Store) : Bool :=
  bad || violates q commit

def monitor (q : SafetyQuery) (commits : List (Id × Store)) : Bool :=
  commits.foldl (updateBad q) false

theorem monitor_fold (q : SafetyQuery) (commits : List (Id × Store)) (initial : Bool) :
    commits.foldl (updateBad q) initial = (initial || commits.any (violates q)) := by
  induction commits generalizing initial with
  | nil => simp
  | cons c cs ih =>
    simp only [List.foldl_cons, ih, updateBad, List.any_cons]
    cases initial <;> cases violates q c <;> simp

theorem monitor_exact (q : SafetyQuery) (commits : List (Id × Store)) :
    monitor q commits = true ↔ ∃ c ∈ commits, violates q c = true := by
  simp [monitor, monitor_fold, List.any_eq_true]

theorem monitor_safe (q : SafetyQuery) (commits : List (Id × Store)) :
    monitor q commits = false ↔ ∀ c ∈ commits, violates q c = false := by
  rw [← Bool.not_eq_true, monitor_exact]
  simp

end Relico.Reverse
