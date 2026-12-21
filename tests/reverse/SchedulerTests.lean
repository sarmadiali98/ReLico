import Relico.Reverse.PriorityPlan

set_option autoImplicit false

namespace Relico.Reverse.Tests

local instance {α : Type} [DecidableEq α] : DecidableEq (Except String α) := fun a b => by
  cases a <;> cases b
  · rename_i x y
    if h : x = y then exact isTrue (by rw [h])
    else exact isFalse (by intro eq; cases eq; contradiction)
  · exact isFalse (by intro h; cases h)
  · exact isFalse (by intro h; cases h)
  · rename_i x y
    if h : x = y then exact isTrue (by rw [h])
    else exact isFalse (by intro eq; cases eq; contradiction)


def intPort (id owner : Id) : PortDecl := { id, owner, ty := .int }

def controller : Reaction := {
  id := 0
  owner := 0
  triggers := [.startup]
  reads := []
  writes := [10, 11]
  locals := []
  body := .seq (.emit 10 (.lit (.int 1))) (.emit 11 (.lit (.int 2)))
}

def train : Reaction := {
  id := 1
  owner := 1
  triggers := [.input 20]
  reads := [20]
  writes := [21]
  locals := []
  body := .seq (.stateSet 101 (.input 20)) (.emit 21 (.input 20))
}

def door : Reaction := {
  id := 2
  owner := 2
  triggers := [.input 30]
  reads := [30]
  writes := [31]
  locals := []
  body := .seq (.stateSet 102 (.input 30)) (.emit 31 (.input 30))
}

def sink : Reaction := {
  id := 3
  owner := 3
  triggers := [.input 40, .input 41]
  reads := [40, 41]
  writes := []
  locals := []
  body := .stateSet 103 (.bin .add (.input 40) (.input 41))
}

def trainDoor : Program := {
  owners := [0, 1, 2, 3]
  states := [
    { id := 101, owner := 1, initial := .int 0 },
    { id := 102, owner := 2, initial := .int 0 },
    { id := 103, owner := 3, initial := .int 0 }]
  inputs := [intPort 20 1, intPort 30 2, intPort 40 3, intPort 41 3]
  outputs := [intPort 10 0, intPort 11 0, intPort 21 1, intPort 31 2]
  reactions := [controller, train, door, sink]
  connections := [
    { output := 10, input := 20, delay := some 1 },
    { output := 11, input := 30, delay := some 1 },
    { output := 21, input := 40, delay := none },
    { output := 31, input := 41, delay := none }]
}

def summary (p : Program) (h fuel : Nat) : Except String (List Tag × List (List Id) × Option Val × Stop) := do
  let result ← run p h fuel
  let last := result.snapshots.getLast?
  return (result.snapshots.map (·.tag), result.snapshots.map (·.fired),
    last.bind (fun s => lookup s.states 103), result.stop)

example : summary trainDoor 1 10 =
    .ok ([⟨0, 0⟩, ⟨1, 0⟩], [[0], [1, 2, 3]], some (.int 3), .finished) := by decide

-- Independent producer order may change the fired list, while the result is unchanged.
def reversed : Program := { trainDoor with reactions := [controller, door, train, sink] }
example : summary reversed 1 10 =
    .ok ([⟨0, 0⟩, ⟨1, 0⟩], [[0], [2, 1, 3]], some (.int 3), .finished) := by decide

example : summary trainDoor 0 10 =
    .ok ([⟨0, 0⟩], [[0]], some (.int 0), .horizon) := by decide

example : summary trainDoor 1 1 =
    .ok ([⟨0, 0⟩], [[0]], some (.int 0), .fuelExhausted) := by decide

def zeroEdge : Program :=
  let cs := trainDoor.connections.map (fun c =>
    if c.output == 21 then { c with delay := some 0 } else c)
  { trainDoor with connections := cs }

-- Sink first triggers on the door input, while the train input is absent.
example : run zeroEdge 1 10 = .error "read of absent or uninitialized value" := by decide

-- A presence-aware sink makes the distinct microstep observable without an absent read.
def zeroAware : Program :=
  let body := Stmt.ite (.present 40) (.stateSet 103 (.input 40)) (.stateSet 103 (.input 41))
  let awareSink := { sink with body := body }
  { zeroEdge with reactions := [controller, train, door, awareSink] }

example : summary zeroAware 1 10 =
    .ok ([⟨0, 0⟩, ⟨1, 0⟩, ⟨1, 1⟩], [[0], [1, 2, 3], [3]], some (.int 1), .finished) := by
  decide

def cycle (delay : Option Nat) : Program := { trainDoor with
  connections := [
    { output := 21, input := 20, delay },
    { output := 11, input := 30, delay := some 1 }] }

example : check (cycle none) = .error "zero-time dependency cycle" := by decide
example : check (cycle (some 0)) = .error "zero-time dependency cycle" := by decide

def overflow : Program := { trainDoor with reactions := [
  { controller with body := .emit 10 (.bin .add (.lit (.int 2147483647)) (.lit (.int 1))) },
  train, door, sink] }

example : run overflow 1 10 = .error "signed 32-bit overflow" := by decide

example : (Tag.delayed ⟨7, 3⟩ 0) = ⟨7, 4⟩ := rfl
example : (Tag.delayed ⟨7, 3⟩ 2) = ⟨9, 0⟩ := rfl

def actionStart : Reaction := {
  id := 4
  owner := 0
  triggers := [.startup]
  reads := []
  writes := []
  locals := []
  schedules := [50]
  body := .seq (.schedule 50 0 (some (.lit (.int 1))))
    (.schedule 50 0 (some (.lit (.int 2))))
}

def actionHandler : Reaction := {
  id := 5
  owner := 0
  triggers := [.action 50]
  reads := []
  writes := []
  locals := []
  actionReads := [50]
  body := .stateSet 104 (.bin .add (.state 104) (.actionValue 50))
}

def actionProgram (delay : Nat) : Program := {
  owners := [0]
  states := [{ id := 104, owner := 0, initial := .int 0 }]
  inputs := []
  outputs := []
  reactions := [actionStart, actionHandler]
  connections := []
  actions := [{ id := 50, owner := 0, minDelay := delay, payload := some .int }]
}

def actionSummary (p : Program) : Except String (List Tag × Option Val) := do
  let result ← run p 10 10
  return (result.snapshots.map (·.tag), result.snapshots.getLast?.bind (fun s => lookup s.states 104))

example : actionSummary (actionProgram 0) =
    .ok ([⟨0, 0⟩, ⟨0, 1⟩, ⟨0, 2⟩], some (.int 3)) := by decide

example : actionSummary (actionProgram 2) =
    .ok ([⟨0, 0⟩, ⟨2, 0⟩, ⟨2, 1⟩], some (.int 3)) := by decide

example : (priorityPlan trainDoor).map (·.owners) = .ok [0, 1, 2, 3] := by decide
example : encodedDelay 10 ⟨3, 4⟩ ⟨4, 0⟩ = some 6 := by decide
example : encodeTag 10 ⟨3, 10⟩ = none := rfl

-- A zero-time action loop is rejected by the finite-microstep fragment.
def zeroActionLoop : Program :=
  let handler := { actionHandler with schedules := [50], body := .schedule 50 0 (some (.lit (.int 1))) }
  { actionProgram 0 with reactions := [actionStart, handler] }

example : check zeroActionLoop = .error "zero-time dependency cycle" := by decide

def reaction (id owner : Id) (triggers : List Trigger) (reads writes : List Id)
    (body : Stmt) : Reaction := {
  id, owner, triggers, reads, writes, locals := [], body }

-- A reaction DAG can still contain a cycle after collapsing nodes to owners.
def ownerCycle : Program := {
  owners := [0, 1]
  states := []
  inputs := [intPort 20 1, intPort 40 0]
  outputs := [intPort 10 0, intPort 21 1]
  reactions := [
    reaction 0 0 [.startup] [] [10] (.emit 10 (.lit (.int 1))),
    reaction 1 1 [.input 20] [20] [] .skip,
    reaction 2 1 [.startup] [] [21] (.emit 21 (.lit (.int 2))),
    reaction 3 0 [.input 40] [40] [] .skip]
  connections := [
    { output := 10, input := 20, delay := none },
    { output := 21, input := 40, delay := none }]
}

example : (check ownerCycle).isOk = true := by decide
example : priorityPlan ownerCycle =
    .error "instantaneous reactor dependency cycle for priority backend" := by decide

end Relico.Reverse.Tests
