import Relico.Reverse.ReachableAudit

open Relico.Reverse

#print axioms publicationSearch_sound
#print axioms publicationAll_step
#print axioms publicationAll_sound
#print axioms reachableCommit_safe
#print axioms researchVerdictCheck_positive
#print axioms researchVerdictCheck_negative

-- Missing values and backend faults cannot establish a negative verdict.
example (q : SafetyQuery) : badObservationB q .fault = false := rfl
example (q : SafetyQuery) (tag : Tag) :
    badObservationB q (.snapshot tag [(q.reaction, [])]) = false := by
  simp [badObservationB, lookup]
