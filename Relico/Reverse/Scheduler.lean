import Relico.Reverse.Evaluation

set_option autoImplicit false

namespace Relico.Reverse

structure Boundary where
  states : Store
  pending : List Delivery
  deriving Lean.ToJson, Lean.FromJson, Repr, DecidableEq

structure Snapshot where
  tag : Tag
  fired : List Id
  inputs : Store
  outputs : Store
  states : Store
  actions : Store := []
  commits : List (Id × Store) := []
  deriving Lean.ToJson, Lean.FromJson, Repr, DecidableEq

structure TagWork where
  boundary : Boundary
  inputs : Store
  outputs : Store
  fired : List Id
  actions : Store := []
  commits : List (Id × Store) := []
  deriving Lean.ToJson, Lean.FromJson, Repr, DecidableEq

def isTriggered (startup : Bool) (inputs actions : Store) : Trigger → Bool
  | .startup => startup
  | .input id => (lookup inputs id).isSome
  | .action id => (lookup actions id).isSome

def insertInput (inputs : Store) (port : Id) (value : Val) : Except String Store := do
  if (lookup inputs port).isSome then throw "multiple deliveries to one input at a tag"
  return put inputs port value

def insertDelivery (pending : List Delivery) (d : Delivery) : Except String (List Delivery) := do
  if pending.any (fun x => x.tag == d.tag && x.port == d.port && x.kind == d.kind) then
    throw "multiple future deliveries to one input at a tag"
  return d :: pending

-- Default policy without declared minimum spacing. Colliding pending
-- events for one action move to the next available microstep.
def enqueueAction : Nat → List Delivery → Delivery → Except String (List Delivery)
  | 0, _, _ => .error "action collision search exhausted"
  | fuel + 1, pending, d => do
    if pending.any (fun x => x.kind == .action && x.port == d.port && x.tag == d.tag) then
      enqueueAction fuel pending { d with tag := d.tag.delayed 0 }
    else
      insertDelivery pending d

def routeAction (p : Program) (tag : Tag) (work : TagWork) (owner : Id)
    (request : ScheduledAction) : Except String TagWork := do
  let some action := p.actions.find? (fun a => a.id == request.id && a.owner == owner)
    | throw "unknown logical action"
  let value := request.value.getD (.bool true)
  let d : Delivery := {
    tag := tag.delayed (action.minDelay + request.offset)
    port := action.id
    value := value
    kind := .action
  }
  let pending ← enqueueAction (work.boundary.pending.length + 1) work.boundary.pending d
  return { work with boundary := { work.boundary with pending } }

def route (p : Program) (tag : Tag) (work : TagWork) (output : Id) (value : Val) :
    Except String TagWork :=
  if (lookup work.outputs output).isSome then .error "multiple writes to output at a tag"
  else do
    let mut result := { work with outputs := put work.outputs output value }
    for c in p.connections do
      if c.output == output then
        match c.delay with
        | none =>
          let inputs ← insertInput result.inputs c.input value
          result := { result with inputs := inputs }
        | some delay =>
          let delivery : Delivery := { tag := tag.delayed delay, port := c.input, value }
          let pending ← insertDelivery result.boundary.pending delivery
          result := { result with boundary := { result.boundary with pending } }
    return result

def runReaction (p : Program) (tag : Tag) (startup : Bool) (work : TagWork)
    (r : Reaction) : Except String TagWork := do
  if !(r.triggers.any (isTriggered startup work.inputs work.actions)) then return work
  let frame : Frame := {
    states := work.boundary.states, inputs := work.inputs, locals := r.locals, outputs := [], actions := work.actions }
  let result ← execute frame r.body
  let mut next := { work with
    boundary := { work.boundary with states := result.states }
    fired := work.fired ++ [r.id]
    commits := work.commits ++ [(r.id, result.states)] }
  for (port, value) in result.outputs do
    next ← route p tag next port value
  for request in result.scheduled do
    next ← routeAction p tag next r.owner request
  return next

def runTag (p : Program) (order : List Reaction) (tag : Tag) (startup : Bool)
    (boundary : Boundary) (inputs : Store) (actions : Store) : Except String (Boundary × Snapshot) := do
  let mut work : TagWork := { boundary, inputs, outputs := [], fired := [], actions }
  for r in order do
    work ← runReaction p tag startup work r
  let snapshot : Snapshot := {
    tag := tag
    fired := work.fired
    inputs := work.inputs
    outputs := work.outputs
    states := work.boundary.states
    actions := work.actions
    commits := work.commits
  }
  return (work.boundary, snapshot)

def minimumTag (pending : List Delivery) : Option Tag :=
  pending.foldl (fun best d =>
    match best with
    | none => some d.tag
    | some t => if d.tag.before t then some d.tag else best) none

def timerDelivery (id time : Nat) : Delivery :=
  { tag := ⟨time, 0⟩, port := id, value := .bool true, kind := .action }

def initialTimerValues (p : Program) : Store :=
  p.actions.filterMap fun a =>
    if a.timerOffset == some 0 then some (a.id, .bool true) else none

def initialPending (p : Program) : List Delivery :=
  p.actions.filterMap fun a => do
    let offset ← a.timerOffset
    if offset == 0 then
      let period ← a.timerPeriod
      return timerDelivery a.id period
    else return timerDelivery a.id offset

-- Timer recurrence uses logical time and always resets the microstep.
def repeatTimer (p : Program) (tag : Tag) (d : Delivery) : Option Delivery := do
  if d.kind != .action then none else
    let a ← p.actions.find? (fun a => a.id == d.port && a.timerOffset.isSome)
    let period ← a.timerPeriod
    return timerDelivery a.id (tag.time + period)

def takeTag (p : Program) (boundary : Boundary) (tag : Tag) : Except String (Boundary × Store × Store) := do
  let (due, rest) := boundary.pending.partition (fun d => d.tag == tag)
  let mut inputs : Store := []
  let mut actions : Store := []
  for d in due do
    match d.kind with
    | .port => inputs ← insertInput inputs d.port d.value
    | .action => actions ← insertInput actions d.port d.value
  let repeats := due.filterMap (repeatTimer p tag)
  return ({ boundary with pending := repeats ++ rest }, inputs, actions)

inductive Stop where
  | finished
  | horizon
  | fuelExhausted
  deriving Lean.ToJson, Lean.FromJson, Repr, DecidableEq

structure Run where
  snapshots : List Snapshot
  stop : Stop
  deriving Lean.ToJson, Lean.FromJson, Repr, DecidableEq

def runLoop (p : Program) (order : List Reaction) (horizon : Nat) :
    Nat → Tag → Bool → Boundary → Store → Store → Except String Run
  | 0, _, _, _, _, _ => .ok { snapshots := [], stop := .fuelExhausted }
  | fuel + 1, tag, startup, boundary, inputs, actions => do
    let (next, snapshot) ← runTag p order tag startup boundary inputs actions
    match minimumTag next.pending with
    | none => return { snapshots := [snapshot], stop := .finished }
    | some t =>
      if t.time > horizon then return { snapshots := [snapshot], stop := .horizon }
      if !tag.before t then throw "calendar failed to advance"
      let (rest, due, actionsDue) ← takeTag p next t
      let tail ← runLoop p order horizon fuel t false rest due actionsDue
      return { tail with snapshots := snapshot :: tail.snapshots }

def run (p : Program) (horizon fuel : Nat) : Except String Run := do
  let order ← check p
  let initial : Boundary := { states := p.states.map (fun s => (s.id, s.initial)), pending := initialPending p }
  runLoop p order horizon fuel ⟨0, 0⟩ true initial [] (initialTimerValues p)

end Relico.Reverse
