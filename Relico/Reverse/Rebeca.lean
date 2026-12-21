import Relico.Reverse.PriorityPlan

set_option autoImplicit false

namespace Relico.Reverse

structure SafetyQuery where
  reaction : Id
  state : Id
  expected : Val
  deriving Lean.FromJson, Lean.ToJson, Repr, DecidableEq

structure BackendConfig where
  horizon : Nat
  radix : Nat
  capacity : Nat := 16
  deriving Lean.FromJson, Lean.ToJson, Repr, DecidableEq

private def n (x : Nat) := toString x
private def tyText : Ty → String | .int => "int" | .bool => "boolean"
private def valText : Val → String
  | .int x => toString x
  | .bool x => toString x
private def zeroText : Ty → String | .int => "0" | .bool => "false"
private def field (stem : String) (id : Id) := stem ++ n id
private def localField (r id : Id) := "l" ++ n r ++ "_" ++ n id
private def par (s : String) := "(" ++ s ++ ")"
private def lines (ss : List String) := String.intercalate "\n" ss
private def indent (s : String) := String.intercalate "\n" ((s.splitOn "\n").map ("    " ++ ·))
private def block (s : String) := "{\n" ++ indent s ++ "\n}"
private def cond (test yes : String) := "if " ++ par test ++ " " ++ block yes
private def assign (a b : String) := a ++ " = " ++ b ++ ";"
private def flag (id : Id) := field "p" id
private def outputFlag (id : Id) := field "written" id
private def sharedOutput (p : Program) (id : Id) :=
  decide ((p.reactions.filter (fun r => r.writes.contains id)).length > 1)
private def actionFlag (id : Id) := field "ap" id
private def ownerName (id : Id) := field "a" id
private def stamp (cfg : BackendConfig) := par ("t * " ++ n cfg.radix ++ " + m")

private def opText : BinOp → String
  | .add => "+" | .sub => "-" | .mul => "*" | .lt => "<"
  | .le => "<=" | .eq => "==" | .and => "&&" | .or => "||"

private def exprText (r : Reaction) : Expr → String
  | .lit v => valText v
  | .state id => field "s" id
  | .localVar id => localField r.id id
  | .input id => field "v" id
  | .present id => par (flag id ++ " != 0")
  | .actionValue id => field "av" id
  | .actionPresent id => par (actionFlag id ++ " != 0")
  | .neg e => "!" ++ par (exprText r e)
  | .bin op a b => par (exprText r a ++ " " ++ opText op ++ " " ++ exprText r b)

private def findOwner (p : Program) (port : Id) : Option Id :=
  (p.inputs.find? (fun d => d.id == port)).map (·.owner)

private def destination (src dest : Id) :=
  if src == dest then "self" else ownerName dest

private def send (target method args delay : String) :=
  target ++ "." ++ method ++ "(" ++ args ++ ") after(" ++ delay ++ ");"

private def deliver (p : Program) (cfg : BackendConfig) (r : Reaction)
    (_port : Id) (value : String) (c : Connection) : Except String String := do
  let some dest := findOwner p c.input | throw "unknown destination"
  let target := destination r.owner dest
  let method := field "in" c.input
  match c.delay with
  | none => return send target method (value ++ ", t, m") "0"
  | some 0 =>
    return cond ("m + 1 < " ++ n cfg.radix)
      (send target method (value ++ ", t, m + 1") "1") ++
      " else " ++ block (assign "fault" "1")
  | some d =>
    return cond ("t + " ++ n d ++ " <= " ++ n cfg.horizon)
      (send target method (value ++ ", t + " ++ n d ++ ", 0")
        (n (d * cfg.radix) ++ " - m"))

-- Finite pending bits implement the default no-minimum-spacing collision rule.
-- Requests beyond the horizon are irrelevant to the bounded safety query.
private def scheduleText (p : Program) (cfg : BackendConfig) (r : Reaction)
    (id offset : Id) (value : Option Expr) : Except String String := do
  let some a := p.actions.find? (fun a => a.id == id && a.owner == r.owner)
    | throw "unknown action"
  let d := a.minDelay + offset
  let time := if d == 0 then "t" else "t + " ++ n d
  let micro := if d == 0 then "m + 1" else "0"
  let v := (value.map (exprText r)).getD "true"
  let mut choice := assign "fault" "1"
  -- Build in reverse so the first available tag is selected.
  for k in (List.range ((cfg.horizon + 1) * cfg.radix)).reverse do
    let timeK := k / cfg.radix
    let microK := k % cfg.radix
    let pending := "pa" ++ n id ++ "_" ++ n k
    let test := par (time ++ " == " ++ n timeK) ++ " && " ++
      par (micro ++ " <= " ++ n microK) ++ " && " ++ pending ++ " == 0"
    let body := lines [assign pending "1",
      send "self" (field "act" id) (v ++ ", " ++ n timeK ++ ", " ++ n microK)
        (n k ++ " - " ++ stamp cfg)]
    choice := cond test body ++ " else " ++ block choice
  return cond (time ++ " <= " ++ n cfg.horizon) choice

-- Check presence at the point of evaluation, respecting Boolean short circuit.
private def exprGuards (r : Reaction) : Expr → String
  | .input id => cond (flag id ++ " == 0") (assign "fault" "1")
  | .actionValue id => cond (actionFlag id ++ " == 0") (assign "fault" "1")
  | .neg e => exprGuards r e
  | .bin .and a b => lines [exprGuards r a, cond (exprText r a) (exprGuards r b)]
  | .bin .or a b => lines [exprGuards r a, cond ("!" ++ par (exprText r a)) (exprGuards r b)]
  | .bin _ a b => lines [exprGuards r a, exprGuards r b]
  | _ => ""

private def guarded (r : Reaction) (e : Expr) (code : String) :=
  lines [exprGuards r e, code]

private def stmtText (p : Program) (cfg : BackendConfig) (r : Reaction) :
    Stmt → Except String String
  | .skip => .ok ""
  | .stateSet id e => .ok (guarded r e (assign (field "s" id) (exprText r e)))
  | .localSet id e => .ok (guarded r e (assign (localField r.id id) (exprText r e)))
  | .emit id e => do
    let mut result := ""
    for c in p.connections do
      if c.output == id then
        -- Evaluate at the emission point, even when the destination is delayed.
        result := result ++ "\n" ++ (← deliver p cfg r id (exprText r e) c)
    let code := if sharedOutput p id then
        cond (outputFlag id ++ " != 0") (assign "fault" "1") ++ " else " ++
          block (lines [assign (outputFlag id) "1", result])
      else result
    return guarded r e code
  | .schedule id offset value => do
    let code ← scheduleText p cfg r id offset value
    return match value with
      | none => code
      | some e => guarded r e code
  | .seq a b => do return lines [← stmtText p cfg r a, ← stmtText p cfg r b]
  | .ite c a b => do
    return guarded r c (cond (exprText r c) (← stmtText p cfg r a) ++ " else " ++
      block (← stmtText p cfg r b))

private def resetText (p : Program) (cfg : BackendConfig) (owner : Id) : String :=
  let inputs := p.inputs.filter (fun x => x.owner == owner)
  let actions := p.actions.filter (fun x => x.owner == owner)
  let outputs := p.outputs.filter (fun x => x.owner == owner && sharedOutput p x.id)
  let reactions := p.reactions.filter (fun x => x.owner == owner)
  cond ("active != " ++ stamp cfg) (lines (
    [assign "active" (stamp cfg)] ++
    inputs.map (fun x => assign (flag x.id) "0") ++
    actions.map (fun x => assign (actionFlag x.id) "0") ++
    outputs.map (fun x => assign (outputFlag x.id) "0") ++
    reactions.map (fun x => assign (field "q" x.id) "0")))

private def queueReaction (r : Reaction) : String :=
  cond (field "q" r.id ++ " == 0") (lines [
    assign (field "q" r.id) "1", send "self" (field "react" r.id) "t, m" "0"])

private def ingress (p : Program) (cfg : BackendConfig) (owner : Id)
    (trigger : Trigger) (initialCode : String) : String :=
  let enabled := p.reactions.filter (fun r => r.owner == owner && r.triggers.contains trigger)
  lines ([resetText p cfg owner, initialCode] ++ enabled.map queueReaction)

private def reactionServer (p : Program) (cfg : BackendConfig) (plan : PriorityPlan)
    (query : SafetyQuery) (r : Reaction) : Except String String := do
  let body ← stmtText p cfg r r.body
  let priority := (plan.reactionPriority r.id).getD 0
  let init := r.locals.map (fun (id, v) => assign (localField r.id id) (valText v))
  let monitor := if r.id == query.reaction then
      [cond (field "s" query.state ++ " != " ++ valText query.expected) (assign "bad" "1")]
    else []
  let code := lines ([cond ("active != " ++ stamp cfg) (assign "fault" "1")] ++
    init ++ [body, assign "lastT" "t", assign "lastM" "m", assign "lastR" (n r.id)] ++ monitor)
  return "@priority(" ++ n priority ++ ") msgsrv " ++ field "react" r.id ++
    "(int t, int m) " ++ block code

private def ownerClass (p : Program) (cfg : BackendConfig) (plan : PriorityPlan)
    (query : SafetyQuery) (owner : Id) : Except String String := do
  let inputs := p.inputs.filter (fun x => x.owner == owner)
  let actions := p.actions.filter (fun x => x.owner == owner)
  let states := p.states.filter (fun x => x.owner == owner)
  let reactions := p.reactions.filter (fun x => x.owner == owner)
  let other := p.owners.filter (· != owner)
  let known := other.map (fun id => "R" ++ n id ++ " " ++ ownerName id ++ ";")
  let stateDecls := states.map (fun s => tyText s.initial.ty ++ " " ++ field "s" s.id ++ ";")
  let portDecls := inputs.map (fun x => "int " ++ flag x.id ++ "; " ++ tyText x.ty ++ " " ++ field "v" x.id ++ ";")
  let actionDecls := actions.map (fun a =>
    "int " ++ actionFlag a.id ++ "; " ++ tyText (a.payload.getD .bool) ++ " " ++ field "av" a.id ++ ";")
  let pendingDecls := (actions.filter (fun a => a.timerOffset.isNone)).flatMap (fun a =>
    (List.range ((cfg.horizon + 1) * cfg.radix)).map (fun k => "int pa" ++ n a.id ++ "_" ++ n k ++ ";"))
  let locals := reactions.flatMap (fun r => r.locals.map (fun (id, v) =>
    tyText v.ty ++ " " ++ localField r.id id ++ ";"))
  let flags := reactions.map (fun r => "int " ++ field "q" r.id ++ ";")
  let shared := (p.outputs.filter (fun x => x.owner == owner && sharedOutput p x.id))
  let flags := flags ++ shared.map (fun x => "int " ++ outputFlag x.id ++ ";")
  let common := ["int active;", "int fault;", "int bad;", "int lastT;", "int lastM;", "int lastR;"]
  let vars := common ++ stateDecls ++ portDecls ++ actionDecls ++ pendingDecls ++ locals ++ flags
  let startup := reactions.any (fun r => r.triggers.contains .startup)
  let init := lines (["active = -1;", "fault = 0;", "bad = 0;", "lastT = -1;", "lastM = -1;", "lastR = -1;"] ++
    states.map (fun s => assign (field "s" s.id) (valText s.initial)) ++
    inputs.flatMap (fun x => [assign (flag x.id) "0", assign (field "v" x.id) (zeroText x.ty)]) ++
    actions.flatMap (fun a => [assign (actionFlag a.id) "0",
      assign (field "av" a.id) (zeroText (a.payload.getD .bool))]) ++
    reactions.map (fun r => assign (field "q" r.id) "0") ++
    shared.map (fun x => assign (outputFlag x.id) "0") ++
    (actions.filter (fun a => a.timerOffset.isNone)).flatMap (fun a => (List.range ((cfg.horizon + 1) * cfg.radix)).map
      (fun k => assign ("pa" ++ n a.id ++ "_" ++ n k) "0")) ++
    (if startup then [send "self" "boot" "0, 0" "0"] else []) ++
    actions.filterMap (fun a => do
      let offset ← a.timerOffset
      if offset > cfg.horizon then none else
        some (send "self" (field "act" a.id) ("true, " ++ n offset ++ ", 0")
          (n (offset * cfg.radix)))))
  let mut servers := []
  if startup then
    servers := servers ++ ["@priority(1) msgsrv boot(int t, int m) " ++
      block (ingress p cfg owner .startup "")]
  for x in inputs do
    let body := ingress p cfg owner (.input x.id)
      (lines [assign (field "v" x.id) "v", assign (flag x.id) "1"])
    servers := servers ++ ["@priority(1) msgsrv " ++ field "in" x.id ++
      "(" ++ tyText x.ty ++ " v, int t, int m) " ++ block body]
  for a in actions do
    let clear := if a.timerOffset.isSome then [] else
      (List.range ((cfg.horizon + 1) * cfg.radix)).map (fun k =>
        cond (stamp cfg ++ " == " ++ n k) (assign ("pa" ++ n a.id ++ "_" ++ n k) "0"))
    let repeatCode := match a.timerOffset, a.timerPeriod with
      | some _, some period =>
        if period > cfg.horizon then "" else
          cond ("t + " ++ n period ++ " <= " ++ n cfg.horizon)
            (send "self" (field "act" a.id) ("true, t + " ++ n period ++ ", 0")
              (n (period * cfg.radix)))
      | _, _ => ""
    let body := ingress p cfg owner (.action a.id)
      (lines (clear ++ [assign (field "av" a.id) "v", assign (actionFlag a.id) "1", repeatCode]))
    servers := servers ++ ["@priority(1) msgsrv " ++ field "act" a.id ++
      "(" ++ tyText (a.payload.getD .bool) ++ " v, int t, int m) " ++ block body]
  for r in reactions do
    servers := servers ++ [← reactionServer p cfg plan query r]
  let knownBlock := if known.isEmpty then "" else "knownrebecs " ++ block (lines known)
  return "reactiveclass R" ++ n owner ++ "(" ++ n cfg.capacity ++ ") " ++ block (lines [
    knownBlock, "statevars " ++ block (lines vars),
    "R" ++ n owner ++ "() " ++ block init, lines servers])

def compileRebeca (p : Program) (cfg : BackendConfig) (query : SafetyQuery) :
    Except String (String × String) := do
  if cfg.radix == 0 || cfg.capacity == 0 then throw "radix and capacity must be positive"
  -- Keep generated arithmetic representable in the RMC integer domain.
  if (cfg.horizon + 1) * cfg.radix >= 2^30 then throw "encoded horizon too large"
  if p.actions.any (fun a => a.timerOffset.isNone) && (cfg.horizon + 1) * cfg.radix > 256 then
    throw "action calendar exceeds 256 slots"
  let plan ← priorityPlan p
  let some r := p.reactions.find? (fun r => r.id == query.reaction) | throw "unknown query reaction"
  let some s := p.states.find? (fun s => s.id == query.state) | throw "unknown query state"
  if s.owner != r.owner || s.initial.ty != query.expected.ty then throw "invalid query state or type"
  let classes ← p.owners.mapM (ownerClass p cfg plan query)
  let instances := p.owners.map (fun id =>
    let priority := (plan.actorPriority id).getD 0
    let known := (p.owners.filter (· != id)).map ownerName
    "@priority(" ++ n priority ++ ") R" ++ n id ++ " " ++ ownerName id ++
      par (String.intercalate ", " known) ++ ":();")
  -- RMC stops on deadlock. Keep a stable self-message beyond the horizon
  -- so it explores all reachable states while checking the assertion.
  let keeper := "reactiveclass HorizonKeeper(2) " ++ block (lines [
    "HorizonKeeper() " ++ block (send "self" "spin" "" (n ((cfg.horizon + 1) * cfg.radix))),
    "@priority(1) msgsrv spin() " ++ block (send "self" "spin" "" "0")])
  let keeperInstance := "@priority(" ++ n (p.owners.length + 1) ++ ") HorizonKeeper keeper():();"
  let model := lines (classes ++ [keeper, "main " ++ block (lines (instances ++ [keeperInstance]))]) ++ "\n"
  let checks := p.owners.map (fun id => ownerName id ++ ".fault == 0") ++
    [ownerName r.owner ++ ".bad == 0"]
  let property := "property {\n    Assertion {\n        Safety: " ++
    String.intercalate " && " checks ++ ";\n    }\n}\n"
  return (model, property)

end Relico.Reverse
