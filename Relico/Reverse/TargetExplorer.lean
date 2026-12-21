import Relico.Reverse.SourceExplorer

set_option autoImplicit false

namespace Relico.Reverse

-- Events read from the complete RMC transition system. The XML adapter
-- supplies actor state after each reaction and distinguishes keeper steps.
structure RawCommit where
  tag : Tag
  reaction : Id
  states : Store
  deriving Lean.FromJson, Lean.ToJson, Repr, DecidableEq

structure RawEdge where
  src : Nat
  dst : Nat
  spin : Bool
  commit : Option RawCommit
  deriving Lean.FromJson, Lean.ToJson, Repr, DecidableEq

inductive TargetState where
  | atNode (node : Nat) (tag : Option Tag) (commits : List (Id × Store))
  | done
  | fault
  deriving Repr, DecidableEq

private def targetNextCore (p : Program) (edges : List RawEdge) :
    TargetState → List (Option EventLabel × TargetState)
  | .fault | .done => []
  | .atNode node tag commits =>
    (edges.filter (fun e => e.src == node)).map fun e =>
      if e.spin then
        (tag.bind (fun t => tagObservation p t commits), .done)
      else match e.commit with
        | none => (none, .atNode e.dst tag commits)
        | some c =>
          match p.reactions.find? (fun r => r.id == c.reaction) with
          | none => (some .fault, .fault)
          | some _ =>
            if tag == some c.tag then
              if commits.any (fun x => x.1 == c.reaction) then (some .fault, .fault)
              else (none, .atNode e.dst tag (commits ++ [(c.reaction, c.states)]))
            else
              match tag with
              | none => (none, .atNode e.dst (some c.tag) [(c.reaction, c.states)])
              | some t =>
                if !t.before c.tag then (some .fault, .fault)
                else (tagObservation p t commits,
                  .atNode e.dst (some c.tag) [(c.reaction, c.states)])

def initialTarget : TargetState := .atNode 0 none []

-- The keeper's terminal self-loop is hidden after the last publication.
def terminalSpins (raw : List RawEdge) : Bool :=
  raw.all fun e => !e.spin ||
    (e.src == e.dst && raw.all (fun f => f.src != e.src || f.spin))

def targetNext (p : Program) (raw : List RawEdge) (state : TargetState) :
    List (Option EventLabel × TargetState) :=
  if terminalSpins raw then targetNextCore p raw state
  else [(some .fault, .fault)]

end Relico.Reverse
