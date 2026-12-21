# M3 coverage expansion

## Scope

M3 extends the bounded, per-artifact validation workflow described in the [M2 report](m2-report.md). The expansion covers logical timers, explicit reaction source lists, common state initialization and conditional syntax, and multiple potential writers of an output. The supported values and C statements remain restricted. Physical actions, hierarchy, arbitrary C, target timeouts and original temporal-property translation remain unsupported.

## Rules and checks

- A timer with offset zero is present at the initial tag. A positive offset is delivered at `(offset,0)`. A periodic timer schedules its next delivery at `(time + period,0)`. Zero periods are rejected. Timers cannot be scheduled by reaction code.
- The [timer rules](../../Relico/Reverse/Scheduler.lean) and [generated handlers](../../Relico/Reverse/Rebeca.lean) use the same bounded time convention. [TimerProof](../../Relico/Reverse/TimerProof.lean) proves recurrence provenance, positive-period progress and the encoded time increment.
- Explicit source lists contribute to the dependency graph without enabling a reaction. Reads outside the trigger and declared source lists are rejected.
- Multiple potential output writers are allowed. The source rejects duplicate emissions at a tag. The generated model tracks writes per tag for shared outputs and raises a fault on a duplicate. [SharedOutputProof](../../Relico/Reverse/SharedOutputProof.lean) proves the source rejection rule.
- Successful verification still requires the M2 closed-graph weak-bisimulation and progress certificate. The RMC export and adapter remain trusted. These checks establish correspondence for the supplied bounded artifact.

## Corpus audit

The [24-file audit](m3-audit.json) checks the pinned revision and source hashes. At a 1 ns tick and 10 ns horizon, 20 files parse, 13 pass priority planning and stable source execution, 7 fail planning and 4 fail parsing. Nine source runs stop at the horizon and four finish. This is a frontend and source-execution audit. It does not certify those 13 translations or establish agreement with the original LF properties.

| Remaining barrier | Inputs |
|---|---|
| Target timeout configuration | Factorial, Fibonacci |
| Preamble | ADASModel |
| Time-typed state | RoadsideUnit |
| Invalid or ill-typed body | Alarm |
| Instantaneous owner cycle in the priority backend | Election, Elevator, PingPong, Railroad, Subway, Thermostat |

The owner-cycle diagnostic is conservative. A reaction-level order can exist even when a single fixed priority per owner cannot realize it. Future work can split actor dispatch or use a different scheduling construction.

## Certified examples

The [M3 result summary](m3-results.json) and [individual reports](m3-results/) record custom snapshot queries, including unmodified ProcessSync and TrafficLight. Local fixtures exercise periodic and one-shot timers and shared outputs. The original LF annotations are retained as metadata and were not translated.

CoopSchedule completes stable source execution but its full nondeterministic source exploration exceeds the 5,000-state certificate limit in the attempted 1-usec run. It is not counted as certified. Independent reaction interleavings make this limit important for larger fan-out examples.

## Reproduce

~~~sh
python3 tests/reverse/audit_m3.py --bench-root /path/to/lf-verifier-benchmarks \
  --out /tmp/m3-audit.json
python3 tests/reverse/run_m3.py --bench-root /path/to/lf-verifier-benchmarks \
  --rmc-jar /path/to/rmc-2.14.jar --out /tmp/relico-m3
lake build Relico.Reverse.TimerProof Relico.Reverse.SharedOutputProof
lake env lean tests/reverse/TimerTests.lean
python3 -m unittest discover -s tests/reverse -p 'test_*.py' -v
~~~

The RMC jar hash and benchmark revision are checked by the runner. Verification now uses native executables built from the same Lean explorer and certificate checker sources to reduce interpreter overhead. The state limit remains unchanged.
