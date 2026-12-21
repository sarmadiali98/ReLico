import Relico.Reverse.Rebeca

open Lean Relico.Reverse

structure AuditInput where
  name : String
  program : Program
  deriving FromJson

def audit (item : AuditInput) : Json := Id.run do
  let base := [("name", toJson item.name)]
  match priorityPlan item.program with
  | .error e => return Json.mkObj (base ++ [("stage", toJson "plan-rejected"), ("detail", toJson e)])
  | .ok _ =>
    match run item.program 10 89 with
    | .error e => return Json.mkObj (base ++ [("stage", toJson "source-error"), ("detail", toJson e)])
    | .ok result =>
      let firings := (result.snapshots.map (fun s => s.fired.length)).sum
      return Json.mkObj (base ++ [("stage", toJson "source-ran"), ("stop", toJson (toString (repr result.stop))),
        ("tags", toJson result.snapshots.length), ("firings", toJson firings)])

def main (args : List String) : IO UInt32 := do
  let [input, output] := args | return 2
  try
    let json ← IO.ofExcept (Json.parse (← IO.FS.readFile input))
    let items : List AuditInput ← IO.ofExcept (fromJson? json)
    IO.FS.writeFile output (toJson (items.map audit)).pretty
    return 0
  catch e =>
    IO.eprintln s!"audit failed: {e}"
    return 1
