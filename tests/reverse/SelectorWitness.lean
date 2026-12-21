import Relico.DTR.GeneralActorSelection
import Relico.LF.GeneralSemantics

set_option autoImplicit false

namespace Relico.ReverseAudit

def fast : DTR.GeneralActorInstance where
  name := ⟨"fast"⟩
  className := ⟨"C"⟩
  bindings := []
  arguments := []
  priority := some 1

def plain : DTR.GeneralActorInstance where
  name := ⟨"plain"⟩
  className := ⟨"C"⟩
  bindings := []
  arguments := []
  priority := none

def model : DTR.GeneralModel where
  classes := []
  instances := [plain, fast]

def actorAt (_name : ActorName) : DTR.GeneralActorState where
  valuation := []
  bag := [{ sender := ⟨"sender"⟩, messageName := ⟨"msg"⟩,
            payload := [], arrival := 4 }]

def config : DTR.GeneralConfiguration where
  now := 4
  actors := [(plain.name, actorAt plain.name), (fast.name, actorAt fast.name)]

def event (name : ActorName) : LF.GeneralPendingEvent where
  target := name
  kind := .logicalAction ⟨"msg"⟩
  tag := { time := 4, microstep := 0 }

def runtime (events : LF.GeneralEventQueue) : LF.GeneralRuntimeState where
  currentTag := { time := 4, microstep := 0 }
  reactors := []
  pending := events

-- This is a selector witness on synthetic states, not a reachable
-- correspondence counterexample for a well-formed translated program.
example : (DTR.GeneralActorSelection.selectedActor model config).map
    (·.actorName) = some fast.name := by decide

example : (LF.GeneralRuntimeState.earliestPendingEvent?
    (runtime [event plain.name, event fast.name])).map
    (·.target) = some plain.name := by decide

example : (LF.GeneralRuntimeState.earliestPendingEvent?
    (runtime [event fast.name, event plain.name])).map
    (·.target) = some fast.name := by decide

end Relico.ReverseAudit
