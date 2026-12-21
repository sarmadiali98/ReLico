import Relico.Reverse.Bounds

set_option autoImplicit false

namespace Relico.Reverse

-- Declarative dependency relation used by the source scheduling specification.
-- Declaration order is the order in Program.reactions for each owner.
def DeclaredBefore (p : Program) (a b : Reaction) : Prop :=
  ∃ pre middle suffix,
    p.reactions = pre ++ a :: middle ++ b :: suffix

def DirectDependency (p : Program) (a b : Reaction) : Prop :=
  ∃ c ∈ p.connections, c.delay = none ∧ c.output ∈ a.writes ∧ c.input ∈ b.reads

def Precedes (p : Program) (a b : Reaction) : Prop :=
  (a.owner = b.owner ∧ DeclaredBefore p a b) ∨ DirectDependency p a b

structure SourceWork where
  remaining : List Reaction
  work : TagWork
  deriving Repr, DecidableEq

-- A source step may choose any reaction whose predecessors have been processed.
-- Disabled reactions are processed without executing their bodies.
-- Local expression evaluation and routing are shared semantic primitives.
inductive SourceStep (p : Program) (tag : Tag) (startup : Bool) :
    SourceWork → SourceWork → Prop where
  | process (s : SourceWork) (r : Reaction) (next : TagWork)
      (member : r ∈ s.remaining)
      (ready : ∀ pred ∈ s.remaining, ¬ Precedes p pred r)
      (effect : runReaction p tag startup s.work r = .ok next) :
      SourceStep p tag startup s
        { remaining := s.remaining.filter (fun x => x.id != r.id), work := next }

inductive SourceSteps (p : Program) (tag : Tag) (startup : Bool) :
    SourceWork → SourceWork → Prop where
  | refl (s : SourceWork) : SourceSteps p tag startup s s
  | cons {a b c : SourceWork} :
      SourceStep p tag startup a b → SourceSteps p tag startup b c →
      SourceSteps p tag startup a c

-- A complete tag is any finite execution that processes every reaction.
-- Equivalence to the executable stable scheduler requires a commutation proof.
def SourceTag (p : Program) (tag : Tag) (startup : Bool)
    (initial final : TagWork) : Prop :=
  ∃ endWork, SourceSteps p tag startup
    { remaining := p.reactions, work := initial } endWork ∧
    endWork.remaining = [] ∧ endWork.work = final

end Relico.Reverse
