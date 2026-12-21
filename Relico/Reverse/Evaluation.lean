import Relico.Reverse.Validate

set_option autoImplicit false

namespace Relico.Reverse

def checked (v : Val) : Except String Val :=
  if v.inRange then .ok v else .error "signed 32-bit overflow"

def evalBin : BinOp → Val → Val → Except String Val
  | .add, .int a, .int b => checked (.int (a + b))
  | .sub, .int a, .int b => checked (.int (a - b))
  | .mul, .int a, .int b => checked (.int (a * b))
  | .lt, .int a, .int b => .ok (.bool (a < b))
  | .le, .int a, .int b => .ok (.bool (a ≤ b))
  | .eq, a, b => if a.ty == b.ty then .ok (.bool (a == b)) else .error "equality type mismatch"
  | .and, .bool a, .bool b => .ok (.bool (a && b))
  | .or, .bool a, .bool b => .ok (.bool (a || b))
  | _, _, _ => .error "binary type mismatch"

def readValue (s : Store) (id : Id) : Except String Val :=
  match lookup s id with
  | some v => .ok v
  | none => .error "read of absent or uninitialized value"

structure ScheduledAction where
  id : Id
  offset : Nat
  value : Option Val
  deriving Repr, DecidableEq

structure Frame where
  states : Store
  inputs : Store
  locals : Store
  outputs : Store
  actions : Store := []
  scheduled : List ScheduledAction := []
  deriving Repr, DecidableEq

def eval (f : Frame) : Expr → Except String Val
  | .lit v => checked v
  | .state id => readValue f.states id
  | .localVar id => readValue f.locals id
  | .input id => readValue f.inputs id
  | .present id => .ok (.bool ((lookup f.inputs id).isSome))
  | .actionValue id => readValue f.actions id
  | .actionPresent id => .ok (.bool ((lookup f.actions id).isSome))
  | .neg e => do
    let .bool b ← eval f e | throw "expected boolean"
    return .bool (!b)
  | .bin op a b => do
    let va ← eval f a
    -- Match C short-circuit evaluation.
    if op == .and && va == .bool false then return .bool false
    if op == .or && va == .bool true then return .bool true
    evalBin op va (← eval f b)

def execute (f : Frame) : Stmt → Except String Frame
  | .skip => .ok f
  | .stateSet id e => do
    let v ← eval f e
    return { f with states := put f.states id v }
  | .localSet id e => do
    let v ← eval f e
    return { f with locals := put f.locals id v }
  | .emit id e => do
    if (lookup f.outputs id).isSome then throw "output emitted twice in one reaction"
    let v ← eval f e
    return { f with outputs := put f.outputs id v }
  | .schedule id offset value => do
    let payload : Option Val ← match value with
      | none => pure none
      | some e => (fun v => some v) <$> eval f e
    return { f with scheduled := f.scheduled ++ [{ id, offset, value := payload }] }
  | .seq a b => do
    let next ← execute f a
    execute next b
  | .ite c a b => do
    let .bool value ← eval f c | throw "expected boolean"
    if value then execute f a else execute f b

end Relico.Reverse
