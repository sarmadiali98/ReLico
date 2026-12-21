import Relico.Reverse.TargetExplorer
import Relico.Reverse.FiniteExplorer

open Lean Relico.Reverse Relico.Reverse.FiniteExplorer

private def readJson (α : Type) [FromJson α] (path : System.FilePath) : IO α := do
  let text ← IO.FS.readFile path
  let json ← IO.ofExcept (Json.parse text)
  IO.ofExcept (fromJson? json)

def main (args : List String) : IO UInt32 := do
  let [programPath, rawPath, out] := args
    | IO.eprintln "usage: ExploreTarget.lean program.json raw-target.json output.json"; return 2
  try
    let p ← readJson Program programPath
    let raw ← readJson (List RawEdge) rawPath
    let next := targetNext p raw
    let states := explore next 5000 0 [initialTarget]
    let _ ← if closedCheck next states then pure () else
      throw (IO.userError "target exploration exceeded its limit")
    let _ ← if TargetState.fault ∉ states then pure () else
      throw (IO.userError "target projection reached a fault")
    let _ ← if !states.any (fun s => match s with
      | .atNode _ _ _ => (next s).isEmpty
      | _ => false) then pure () else throw (IO.userError "RMC graph has a dead end")
    IO.FS.writeFile out (toJson (graph next states)).pretty
    return 0
  catch e =>
    IO.eprintln s!"target exploration failed: {e}"
    return 1
