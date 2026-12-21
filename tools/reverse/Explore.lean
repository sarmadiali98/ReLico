import Relico.Reverse.SourceExplorer
import Relico.Reverse.FiniteExplorer
import Relico.Reverse.Rebeca

open Lean Relico.Reverse Relico.Reverse.FiniteExplorer

private def readJson (α : Type) [FromJson α] (path : System.FilePath) : IO α := do
  let text ← IO.FS.readFile path
  let json ← IO.ofExcept (Json.parse text)
  IO.ofExcept (fromJson? json)

def main (args : List String) : IO UInt32 := do
  let [programPath, configPath, out] := args
    | IO.eprintln "usage: Explore.lean program.json config.json output.json"; return 2
  try
    let p ← readJson Program programPath
    let cfg ← readJson BackendConfig configPath
    let _ ← IO.ofExcept (check p)
    let next := sourceNext p cfg.horizon
    let states := explore next 5000 0 [initialSource p]
    let _ ← if closedCheck next states then pure () else
      throw (IO.userError "source exploration exceeded its limit")
    let _ ← if ExplorerState.fault ∈ states then
      throw (IO.userError "source exploration reached a fault") else pure ()
    let stuck := states.any (fun s => match s with
      | .work _ _ _ => (next s).isEmpty
      | _ => false)
    let _ ← if stuck then throw (IO.userError "source exploration reached a stuck state") else pure ()
    let g := graph next states
    IO.FS.writeFile out (toJson g).pretty
    return 0
  catch e =>
    IO.eprintln s!"source exploration failed: {e}"
    return 1
