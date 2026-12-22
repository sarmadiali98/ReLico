import Relico.Reverse.SourceExplorer
import Relico.Reverse.FiniteExplorer
import Relico.Reverse.Rebeca
import Relico.Reverse.TargetExplorer
import Relico.Reverse.ValidatedCompiler
import Relico.Reverse.ReachableAudit

open Lean Relico.Reverse Relico.Reverse.FiniteBisim Relico.Reverse.FiniteExplorer

structure Certificate where
  source : Graph
  target : Graph
  relation : Relation
  fuel : Nat
  sourceRanks : List Nat
  targetRanks : List Nat
  deriving FromJson

private def readJson (α : Type) [FromJson α] (path : System.FilePath) : IO α := do
  let text ← IO.FS.readFile path
  let json ← IO.ofExcept (Json.parse text)
  IO.ofExcept (fromJson? json)

def main (args : List String) : IO UInt32 := do
  let [programPath, configPath, queryPath, modelPath, propertyPath, rawPath, certPath] := args
    | IO.eprintln "usage: CheckBisim.lean program config query model property raw certificate"; return 2
  try
    let p ← readJson Program programPath
    let cfg ← readJson BackendConfig configPath
    let query ← readJson SafetyQuery queryPath
    let raw ← readJson (List RawEdge) rawPath
    let cert ← readJson Certificate certPath
    let (model, property) ← IO.ofExcept (compileValidated p cfg query raw cert.relation cert.fuel
      cert.sourceRanks cert.targetRanks)
    if !researchVerdictCheck p cfg query raw cert.relation cert.fuel cert.sourceRanks cert.targetRanks then
      throw (IO.userError "research acceptance checks failed")
    let emitted ← IO.FS.readFile modelPath
    let emittedProperty ← IO.FS.readFile propertyPath
    let _ ← if emitted == model && emittedProperty == property then pure () else
      throw (IO.userError "emitted model or property differs from the validated compiler output")
    let next := sourceNext p cfg.horizon
    let states := explore next 5000 0 [initialSource p]
    let tn := targetNext p raw
    let targets := explore tn 5000 0 [initialTarget]
    let _ ← if graph next states = cert.source then pure () else
      throw (IO.userError "source graph differs from the Lean reconstruction")
    let _ ← if graph tn targets = cert.target then pure () else
      throw (IO.userError "target graph differs from the Lean reconstruction")
    IO.println "Weak bisimulation certificate accepted."
    IO.println s!"query-safe: {safetyCheck tn targets query}"
    return 0
  catch e =>
    IO.eprintln s!"Certificate check failed: {e}"
    return 1
