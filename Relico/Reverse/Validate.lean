import Relico.Reverse.Syntax

set_option autoImplicit false

namespace Relico.Reverse

def stateType (p : Program) (r : Reaction) (id : Id) : Option Ty := do
  let s ← p.states.find? (fun s => s.id == id && s.owner == r.owner)
  return s.initial.ty

def inputType (p : Program) (r : Reaction) (id : Id) : Option Ty := do
  let s ← p.inputs.find? (fun s => s.id == id && s.owner == r.owner)
  return s.ty

def outputType (p : Program) (r : Reaction) (id : Id) : Option Ty := do
  let s ← p.outputs.find? (fun s => s.id == id && s.owner == r.owner)
  return s.ty

def actionDecl (p : Program) (r : Reaction) (id : Id) : Option LogicalAction :=
  p.actions.find? (fun a => a.id == id && a.owner == r.owner)

def actionReadType (p : Program) (r : Reaction) (id : Id) : Option Ty := do
  if !r.actionReads.contains id then none else do
    let a ← actionDecl p r id
    a.payload

def localType (r : Reaction) (id : Id) : Option Ty := do
  let s ← r.locals.find? (fun s => s.1 == id)
  return s.2.ty

def binType : BinOp → Ty → Ty → Option Ty
  | .add, .int, .int | .sub, .int, .int | .mul, .int, .int => some .int
  | .lt, .int, .int | .le, .int, .int => some .bool
  | .eq, a, b => if a == b then some .bool else none
  | .and, .bool, .bool | .or, .bool, .bool => some .bool
  | _, _, _ => none

def exprType (p : Program) (r : Reaction) : Expr → Option Ty
  | .lit v => if v.inRange then some v.ty else none
  | .state id => stateType p r id
  | .localVar id => localType r id
  | .input id => if r.reads.contains id then inputType p r id else none
  | .present id => if r.reads.contains id && (inputType p r id).isSome then some .bool else none
  | .actionValue id => actionReadType p r id
  | .actionPresent id => if r.actionReads.contains id && (actionDecl p r id).isSome then some .bool else none
  | .neg e => if exprType p r e == some .bool then some .bool else none
  | .bin op a b => do
    let ta ← exprType p r a
    let tb ← exprType p r b
    binType op ta tb

def stmtValid (p : Program) (r : Reaction) : Stmt → Bool
  | .skip => true
  | .stateSet id e => (stateType p r id).isSome && stateType p r id == exprType p r e
  | .localSet id e => (localType r id).isSome && localType r id == exprType p r e
  | .emit id e => r.writes.contains id && (outputType p r id).isSome &&
      outputType p r id == exprType p r e
  | .schedule id _ value =>
      r.schedules.contains id && (match actionDecl p r id with
        | none => false
        | some a => match a.payload, value with
          | none, none => true
          | some ty, some e => exprType p r e == some ty
          | _, _ => false)
  | .seq a b => stmtValid p r a && stmtValid p r b
  | .ite c a b => exprType p r c == some .bool && stmtValid p r a && stmtValid p r b

def triggerValid (p : Program) (r : Reaction) : Trigger → Bool
  | .startup => true
  | .input id => r.reads.contains id && (inputType p r id).isSome
  | .action id => r.actionReads.contains id && (actionDecl p r id).isSome

-- Reactions are listed in source declaration order within each owner.
def depends (p : Program) (a b : Reaction) : Bool :=
  (a.owner == b.owner && a.id != b.id &&
    ((p.reactions.takeWhile (fun r => r.id != b.id)).any (fun r => r.id == a.id))) ||
  p.connections.any (fun c =>
    c.delay.isNone && a.writes.contains c.output &&
    (b.reads.contains c.input || b.triggers.contains (.input c.input)))

def zeroSchedules : Stmt → Id → Bool
  | .schedule id offset _, a => id == a && offset == 0
  | .seq x y, a | .ite _ x y, a => zeroSchedules x a || zeroSchedules y a
  | _, _ => false

def zeroDepends (p : Program) (a b : Reaction) : Bool :=
  depends p a b || p.actions.any (fun action =>
    action.minDelay == 0 && zeroSchedules a.body action.id &&
    b.triggers.contains (.action action.id))

-- Stable Kahn sort. Failure identifies a cycle, including self-dependencies.
def topoAux (edge : Reaction → Reaction → Bool) : Nat → List Reaction → Option (List Reaction)
  | _, [] => some []
  | 0, _ :: _ => none
  | fuel + 1, remaining@(_ :: _) => do
    let next ← remaining.find? (fun r => !(remaining.any (fun pred => edge pred r)))
    let rest := remaining.filter (fun r => r.id != next.id)
    let tail ← topoAux edge fuel rest
    return next :: tail

def topologicalOrder (p : Program) : Option (List Reaction) :=
  topoAux (depends p) p.reactions.length p.reactions

def unique (ids : List Id) : Bool := ids.eraseDups.length == ids.length

def check (p : Program) : Except String (List Reaction) := do
  if !unique p.owners then throw "duplicate reactor instance"
  if !unique (p.states.map (·.id)) then throw "duplicate state id"
  if !unique ((p.inputs ++ p.outputs).map (·.id)) then throw "duplicate port id"
  if !unique (p.actions.map (·.id)) then throw "duplicate logical action id"
  if !(p.actions.all (fun a => p.owners.contains a.owner)) then throw "invalid action owner"
  if !(p.actions.all (fun a =>
      (a.timerOffset.isNone && a.timerPeriod.isNone) ||
      (a.timerOffset.isSome && a.payload.isNone && a.minDelay == 0 &&
        (a.timerPeriod.map (fun n => decide (n > 0))).getD true))) then throw "invalid timer declaration"
  if !unique (p.reactions.map (·.id)) then throw "duplicate reaction id"
  if !(p.states.all (fun s => p.owners.contains s.owner && s.initial.inRange)) then
    throw "invalid state declaration"
  if !((p.inputs ++ p.outputs).all (fun s => p.owners.contains s.owner)) then
    throw "invalid port owner"
  for r in p.reactions do
    if !p.owners.contains r.owner then throw "invalid reaction owner"
    if r.triggers.isEmpty || !r.triggers.all (triggerValid p r) then throw "invalid trigger"
    if !unique (r.locals.map Prod.fst) || !(r.locals.all (fun x => x.2.inRange)) then
      throw "invalid local declaration"
    if !(r.reads.all (fun id => (inputType p r id).isSome)) ||
        !(r.writes.all (fun id => (outputType p r id).isSome)) then
      throw "invalid reaction interface"
    if !(r.actionReads.all (fun id => (actionDecl p r id).isSome)) ||
        !(r.schedules.all (fun id => (actionDecl p r id).isSome)) then
      throw "invalid logical action interface"
    if !(r.schedules.all (fun id =>
        ((actionDecl p r id).bind (·.timerOffset)).isNone)) then
      throw "timers cannot be scheduled by reactions"
    if !(stmtValid p r r.body) then throw "invalid or ill-typed reaction body"
  for c in p.connections do
    let some src := p.outputs.find? (fun x => x.id == c.output) | throw "unknown output"
    let some dst := p.inputs.find? (fun x => x.id == c.input) | throw "unknown input"
    if src.ty != dst.ty then throw "connection type mismatch"
  if !unique (p.connections.map (·.input)) then throw "multiple writers to input"
  -- Multiple potential writers are permitted. The scheduler and generated
  -- model reject two actual emissions of the same output at one tag.
  -- Conservatively reject feedback through direct and explicit zero-delay edges.
  -- This bounds the number of microsteps at a logical time.
  let zeroEdges := p.connections.filter (fun c => c.delay.isNone || c.delay == some 0)
  let zeroGraph := { p with connections := zeroEdges.map (fun c => { c with delay := none }) }
  if (topoAux (zeroDepends zeroGraph) p.reactions.length p.reactions).isNone then throw "zero-time dependency cycle"
  let some order := topologicalOrder p | throw "same-tag dependency cycle"
  return order

end Relico.Reverse
