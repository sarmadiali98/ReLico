import Lean

set_option autoImplicit false

namespace Relico.Reverse

abbrev Id := Nat

inductive Ty where
  | int | bool
  deriving Lean.ToJson, Lean.FromJson, Repr, DecidableEq, Inhabited

inductive Val where
  | int (n : Int)
  | bool (b : Bool)
  deriving Lean.ToJson, Lean.FromJson, Repr, DecidableEq, Inhabited

def Val.ty : Val → Ty
  | .int _ => .int
  | .bool _ => .bool

def Val.inRange : Val → Bool
  | .int n => decide (-(2^31 : Int) ≤ n ∧ n < 2^31)
  | .bool _ => true

inductive BinOp where
  | add | sub | mul | lt | le | eq | and | or
  deriving Lean.ToJson, Lean.FromJson, Repr, DecidableEq

inductive Expr where
  | lit (v : Val)
  | state (id : Id)
  | localVar (id : Id)
  | input (id : Id)
  | present (id : Id)
  | actionValue (id : Id)
  | actionPresent (id : Id)
  | neg (e : Expr)
  | bin (op : BinOp) (a b : Expr)
  deriving Lean.ToJson, Lean.FromJson, Repr, DecidableEq

inductive Stmt where
  | skip
  | stateSet (id : Id) (e : Expr)
  | localSet (id : Id) (e : Expr)
  | emit (id : Id) (e : Expr)
  | schedule (id : Id) (offset : Nat) (value : Option Expr)
  | seq (a b : Stmt)
  | ite (cond : Expr) (yes no : Stmt)
  deriving Lean.ToJson, Lean.FromJson, Repr, DecidableEq

structure StateDecl where
  id : Id
  owner : Id
  initial : Val
  deriving Lean.ToJson, Lean.FromJson, Repr, DecidableEq

structure PortDecl where
  id : Id
  owner : Id
  ty : Ty
  deriving Lean.ToJson, Lean.FromJson, Repr, DecidableEq

inductive Trigger where
  | startup
  | input (port : Id)
  | action (id : Id)
  deriving Lean.ToJson, Lean.FromJson, Repr, DecidableEq

structure LogicalAction where
  id : Id
  owner : Id
  minDelay : Nat
  payload : Option Ty
  -- Timers share the trigger transport but cannot be scheduled by reactions.
  timerOffset : Option Nat := none
  timerPeriod : Option Nat := none
  deriving Lean.ToJson, Lean.FromJson, Repr, DecidableEq

structure Reaction where
  id : Id
  owner : Id
  triggers : List Trigger
  reads : List Id
  writes : List Id
  locals : List (Id × Val)
  body : Stmt
  actionReads : List Id := []
  schedules : List Id := []
  deriving Lean.ToJson, Lean.FromJson, Repr, DecidableEq

structure Connection where
  output : Id
  input : Id
  -- none is a direct connection. some 0 is an explicit after 0.
  delay : Option Nat
  deriving Lean.ToJson, Lean.FromJson, Repr, DecidableEq

structure Program where
  owners : List Id
  states : List StateDecl
  inputs : List PortDecl
  outputs : List PortDecl
  reactions : List Reaction
  connections : List Connection
  actions : List LogicalAction := []
  deriving Lean.ToJson, Lean.FromJson, Repr, DecidableEq

structure Tag where
  time : Nat
  micro : Nat
  deriving Lean.ToJson, Lean.FromJson, Repr, DecidableEq, Inhabited

def Tag.before (a b : Tag) : Bool :=
  a.time < b.time || (a.time == b.time && a.micro < b.micro)

def Tag.delayed (tag : Tag) (delay : Nat) : Tag :=
  if delay == 0 then ⟨tag.time, tag.micro + 1⟩ else ⟨tag.time + delay, 0⟩

inductive DeliveryKind where
  | port
  | action
  deriving Lean.ToJson, Lean.FromJson, Repr, DecidableEq, Inhabited

structure Delivery where
  tag : Tag
  port : Id
  value : Val
  kind : DeliveryKind := .port
  deriving Lean.ToJson, Lean.FromJson, Repr, DecidableEq

abbrev Store := List (Id × Val)

def lookup (store : Store) (id : Id) : Option Val :=
  (store.find? (fun entry => entry.1 == id)).map Prod.snd

def put (store : Store) (id : Id) (v : Val) : Store :=
  (id, v) :: store.filter (fun entry => entry.1 != id)

-- Public observations contain the ordered, per-reaction local stores
-- at a single tag. Faults can never be confused with a normal observation.
inductive EventLabel where
  | snapshot (tag : Tag) (commits : List (Id × Store))
  | fault
  deriving Lean.ToJson, Lean.FromJson, Repr, DecidableEq

end Relico.Reverse
