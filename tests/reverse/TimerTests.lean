import Relico.Reverse.TimerProof

open Relico.Reverse

private def timerProgram : Program := {
  owners := [0]
  states := [{ id := 0, owner := 0, initial := .int 0 }]
  inputs := [], outputs := [], connections := []
  actions := [
    { id := 0, owner := 0, minDelay := 0, payload := none, timerOffset := some 0, timerPeriod := some 2 },
    { id := 1, owner := 0, minDelay := 0, payload := none, timerOffset := some 1 }]
  reactions := [
    { id := 0, owner := 0, triggers := [.action 0], reads := [], writes := [],
      actionReads := [0], locals := [],
      body := .stateSet 0 (.bin .add (.state 0) (.lit (.int 1))) },
    { id := 1, owner := 0, triggers := [.action 1], reads := [], writes := [],
      actionReads := [1], locals := [], body := .skip }]
}

private def events := (run timerProgram 4 30).toOption.map fun r =>
  r.snapshots.map fun s => (s.tag.time, s.tag.micro, s.fired)

#guard events == some [(0,0,[0]), (1,0,[1]), (2,0,[0]), (4,0,[0])]
#guard ((run timerProgram 4 30).toOption.bind fun r => r.snapshots.getLast?).map
  (fun s => s.states) == some [(0, Val.int 3)]
#guard (check { timerProgram with actions :=
  [{ id := 0, owner := 0, minDelay := 0, payload := none, timerOffset := some 0, timerPeriod := some 0 }] }).isOk == false
#guard (check { timerProgram with reactions :=
  [{ id := 0, owner := 0, triggers := [.startup], reads := [], writes := [],
     locals := [], schedules := [0], body := .schedule 0 0 none }] }).isOk == false

private def collisionProgram : Program := {
  owners := [0], states := [], inputs := [], outputs := [{ id := 0, owner := 0, ty := .int }],
  connections := [], actions := [], reactions := [
    { id := 0, owner := 0, triggers := [.startup], reads := [], writes := [0], locals := [],
      body := .emit 0 (.lit (.int 1)) },
    { id := 1, owner := 0, triggers := [.startup], reads := [], writes := [0], locals := [],
      body := .emit 0 (.lit (.int 2)) }] }

#guard (check collisionProgram).isOk
#guard !(run collisionProgram 1 10).isOk
