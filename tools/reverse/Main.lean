import Relico.Reverse.Rebeca

open Lean Relico.Reverse

private def readJson (α : Type) [FromJson α] (path : System.FilePath) : IO α := do
  let text ← IO.FS.readFile path
  let json ← IO.ofExcept (Json.parse text)
  IO.ofExcept (fromJson? json)

def main (args : List String) : IO UInt32 := do
  let [programPath, configPath, queryPath, out] := args
    | IO.eprintln "usage: Main.lean program.json config.json query.json output-dir"; return 2
  try
    let p ← readJson Program programPath
    let cfg ← readJson BackendConfig configPath
    let query ← readJson SafetyQuery queryPath
    let (model, property) ← IO.ofExcept (compileRebeca p cfg query)
    let reference ← IO.ofExcept (run p cfg.horizon ((cfg.horizon + 1) * cfg.radix + 1))
    IO.FS.createDirAll out
    IO.FS.writeFile (out ++ "/model.rebeca") model
    IO.FS.writeFile (out ++ "/model.property") property
    IO.FS.writeFile (out ++ "/reference.json") (toJson reference).pretty
    return 0
  catch e =>
    IO.eprintln s!"translation failed: {e}"
    return 1
