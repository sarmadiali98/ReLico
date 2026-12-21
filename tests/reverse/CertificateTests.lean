import Relico.Reverse.ValidatedCompiler

open Relico.Reverse Relico.Reverse.FiniteBisim Relico.Reverse.FiniteExplorer

private def labelOne : EventLabel := .snapshot ⟨0,0⟩ [(0, [(0, .int 1)])]
private def labelTwo : EventLabel := .snapshot ⟨0,0⟩ [(0, [(0, .int 2)])]
private def source : Graph := [{ src := 0, label := some labelOne, dst := 1 }]
private def target : Graph := [
  { src := 0, label := none, dst := 1 },
  { src := 1, label := some labelOne, dst := 2 }]
private def rel : Relation := [(0,0), (0,1), (1,2)]

example : check source target rel 3 = true := by decide
example : rankCheck source [0,0] = true := by decide
example : rankCheck target [1,0,0] = true := by decide
example : rankCheck target [0,0,0] = false := by decide

private def mutated : Graph := [
  { src := 0, label := none, dst := 1 },
  { src := 1, label := some labelTwo, dst := 2 }]
example : check source mutated rel 3 = false := by decide
example : labelSafeB { reaction := 0, state := 0, expected := .int 1 } labelOne = true := by decide
example : labelSafeB { reaction := 0, state := 0, expected := .int 1 } labelTwo = false := by decide

example : terminalSpins [{src := 0, dst := 0, spin := true, commit := none}] = true := by decide
example : terminalSpins [{src := 0, dst := 1, spin := true, commit := none}] = false := by decide
