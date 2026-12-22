```@meta
CurrentModule = ConstraintProgrammingExtensions
```

# XCSP3-core modelling contracts

Maintainer-facing rationale, scope and review questions are recorded in
`docs/xcsp3_proposal.md` in the repository. The proposal is local and does not
change MathOptInterface itself.

This page records the design target for carrying the 25 XCSP3-core constraint
families through MathOptInterface (MOI). It is a compatibility plan, not a claim
that every row is implemented by every solver.

The CPE contracts may intentionally be semantic supersets of the XCSP3 grammar.
For example, a concept that remains meaningful in arity one is not rejected by
CPE merely because an XCSP3 production requires two entries; the XCSP3 parser
enforces serialization rules at its own boundary.

## Ownership and data flow

```text
XCSP3.jl / JuMP
       │ builds a scalar or vector MOI function and a CPE set
       ▼
ConstraintProgrammingExtensions.jl
       │ owns solver-independent semantic carriers and bridges
       ▼
CBLS.jl
       │ unpacks the vector and selects a Constraints.jl evaluator
       ▼
Constraints.jl → LocalSearchSolvers.jl
```

The boundary follows five rules:

1. A CPE set may contain constants and layout metadata, but never an
   `MOI.VariableIndex`. Every variable argument is flattened into the MOI
   function.
2. The set defines one documented, 1-based packing order. XCSP3 `startIndex`
   values are normalized by the frontend.
3. CPE owns neither a Boolean implementation nor a penalty. Those remain in
   `Constraints.jl`; CBLS only binds them to variables.
4. `MOI.supports_constraint` is declared per function/set pair. Supporting a
   `VectorOfVariables` does not imply support for a `VectorAffineFunction`.
5. An `XCSP3…` carrier is kept until equivalence with an existing CPE/MOI set is
   proved for all XCSP3 variants. Only then is it merged or replaced by a bridge.

## Core coverage matrix

The “existing basis” column identifies reusable CPE/MOI vocabulary. “Exact
carrier” means that XCSP3 has variants or argument layouts not represented by
that vocabulary yet.

| XCSP3-core family | Existing CPE/MOI basis | Required action |
|---|---|---|
| `intension` | scalar/vector affine and nonlinear MOI functions | Add a typed XCSP3 expression IR, then bridge supported subexpressions. |
| `extension` | `VectorDomain`, `VectorAntiDomain` | Reuse for ordinary full tuples; add an exact carrier for starred, short, and hybrid tuples. |
| `regular` | none | Add a language descriptor with constant transitions and variable list packed in the function. |
| `mdd` | none | Add a constant MDD descriptor; keep the accepted word variables in the function. |
| `allDifferent` | `MOI.AllDifferent`, `AllDifferentExceptConstants` | `XCSP3AllDifferent` is the provisional exact carrier; bridge list forms to the existing sets and expand matrix forms structurally. |
| `allEqual` | `AllEqual` | Reuse directly for the list form. |
| `ordered` | `Increasing`, `Decreasing`, `Strictly` | Reuse simple orders; add offsets/lengths as static or packed variable arguments. |
| `lex` | the four lexicographic sets | Reuse the order sets; retain row boundaries as layout metadata for multiple lists/matrices. |
| `precedence` | `ValuePrecedence` | Bridge a two-value case; add a carrier for a value sequence and covered flag. |
| `sum` | scalar affine constraints | `XCSP3Sum` carries constant/variable coefficients and constant/variable/interval/set conditions. |
| `count` | `Count` | `XCSP3Count` carries constant/variable values and the final condition. |
| `nValues` | `MOI.CountDistinct` | `XCSP3NValues` carries constant exceptions and the final condition. |
| `cardinality` | `GlobalCardinality` | `XCSP3Cardinality` carries constant/variable values, constant/variable/interval occurrences, and closed/open semantics. |
| `minimum` | `MinimumAmong` | Reuse the extremum kernel; add index and condition variants. |
| `maximum` | `MaximumAmong` | Reuse the extremum kernel; add index and condition variants. |
| `element` | `Element`, `ElementVariableArray` | Reuse both array kinds; add rank/start-index normalization and condition variants. |
| `channel` | `Inverse` | Reuse equal-sized inverse lists; add one-list, unequal-list, and value-channel forms. |
| `stretch` | none | Add value/width/pattern descriptors and a packed list layout. |
| `noOverlap` | `NonOverlappingOrthotopes` | Add an exact carrier: XCSP3 has constant or variable lengths, arbitrary dimension, and `zeroIgnored`, but no mandatory end-variable block. |
| `cumulative` | `CumulativeResource` | Add an exact carrier for constant/variable lengths and heights, optional ends, and a general condition operand. |
| `binPacking` | `BinPacking` | Reuse the load kernel; add XCSP3 condition/load variants and constant/variable capacities. |
| `knapsack` | `Knapsack` | Reuse weight/profit kernels; add both XCSP3 conditions and constant/variable argument layouts. |
| `instantiation` | `MOI.EqualTo` | Expand to scalar equalities; no global solver set is needed. |
| `slide` | reification/composition sets | Treat as frontend structure: instantiate its template over windows, retaining circular/offset metadata for round-trip support. |
| `circuit` | no exact CPE set | Add a successor-layout carrier with size/start-index semantics; bridge decomposable forms later. |

Domains and objectives are orthogonal to this table. Integer enumerations use
`Domain`; intervals use the standard MOI interval/bound sets. Reification and
softening must also place their Boolean/cost variables in the constrained
function rather than inside the semantic set.

## Implemented proof of concept

The implemented vertical slices currently cover:

- `Domain` from CPE to CBLS;
- `XCSP3AllDifferent`, including `except`;
- `XCSP3Sum`, including constant or variable coefficients;
- `XCSP3Count`, including constant or variable counted values;
- `XCSP3NValues`, including constant exceptions;
- `XCSP3Cardinality`, including constant/variable values, constant/variable/interval
  occurrences, and the all-variable `distribute` distinctness requirement.

Sum, count, and distinct-count conditions accept all eight XCSP3 operators, with
constant/variable scalar targets or interval/value-set membership targets.
The next slice is selection and extrema (`minimum`, `maximum`, `element`), before
scheduling and language constraints add more dimensions.

### Counting with decision-variable parameters in JuMP

```julia
using JuMP
import CBLS
import ConstraintProgrammingExtensions as CPE

model = Model(CBLS.Optimizer)
@variable(model, x[1:3])
@variable(model, v[1:2])
@variable(model, k)
@variable(model, occurrences[1:2])
@constraint(model, [x; v; k] in CPE.XCSP3Count(3;
    values = CPE.XCSP3Variables(2),
    condition = CPE.XCSP3Condition(:eq, CPE.XCSP3Variable())))
@constraint(model, [x; k] in CPE.XCSP3NValues(3;
    except = [0], condition = CPE.XCSP3Condition(:ge, CPE.XCSP3Variable())))
@constraint(model, [x; v; occurrences] in CPE.XCSP3Cardinality(3;
    values = CPE.XCSP3Variables(2), occurs = CPE.XCSP3Variables(2)))
```

Add suitable domains before solving. The vector order is part of the contract:
list, variable values (when present), then variable target or occurrences. The
same decision variable may appear in more than one role. Constants need no vector
entries: for example, `occurs = CPE.XCSP3Constants([0:1, 1:3])`.

`count` uses membership: duplicate entries in its `values` do not double the
count. `nValues` may return zero when every list value is excluded. Following
[XCSP3-core 3.2, Syntax 33](https://arxiv.org/abs/2009.00514v4),
`closed` defaults to `false` (open), matching XCSP3-core 3.2 and the existing
CPE `GlobalCardinality` default. Specify `closed=true` for a closed cardinality.
This corrects the provisional XCSP3 carrier only; existing CPE types are unchanged.
When both values and occurrences are variable, the counted values must also be
distinct (`distribute`). No distinctness condition is added to `count`.

CBLS routes these sets through `Constraints.make_error`, preserving its choice
of learned, reference, or Boolean-fallback evaluator. No cost kernel or
constraint-specific branch is added to `LocalSearchSolvers`. The cardinality
adapter presents values and occurrence bounds as a read-only matrix backed by
the assignment; it does not materialize a new column matrix per candidate.

The regression tests compare installed CBLS evaluators with independent Boolean
oracles over unary and ternary assignments, and force JuMP's cached model to
attach to CBLS. They do not replace the complete MOI lifecycle gate below.

## Post-core CBLS MOI conformance gate

The local CBLS wrapper now implements a dedicated MOI lifecycle boundary.
Its tests cover the following contracts; deletion and modification are
explicitly rejected, with rebuilding as the supported alternative:

- registries for variables and every supported function/set constraint pair;
- consistent `ConstraintIndex` creation and identity;
- `MOI.is_valid`, `ListOfConstraintIndices`, and constraint/variable counts;
- `MOI.get` for functions, sets, names, and supported attributes;
- deletion and modification only where the backend can preserve its internal
  variable-to-constraint incidence structures;
- `empty!`, copy, and rebuild behavior;
- negative tests ensuring unsupported operations fail explicitly;
- the applicable official MOI conformance tests, with a documented exclusion
  for every deliberately unsupported feature.

## Remaining core families and positional arguments

`XCSP3Core{family}(dimension; arguments...)` describes the other structural
forms. `XCSP3Position(i)` reads one entry of the MOI function and
`XCSP3Positions(indices)` reads a vector or matrix of entries. Indices are
1-based positions, **not** `MOI.VariableIndex` values. Constants remain static.
The adapter evaluates expression leaves against the current candidate.

Named aliases cover intension, extension, regular, MDD, allDifferent lists and
matrix, allEqual, ordered, lex, precedence, minimum, maximum, element, channel,
stretch, noOverlap, cumulative, binPacking, knapsack, instantiation, circuit,
and slide. Explicit `XCSP3Core{:sum}`, `{:count}`, `{:nvalues}` and
`{:all_different}` forms support expression-valued lists alongside the compact
sequential carriers above.

```julia
P = ConstraintProgrammingExtensions.XCSP3Position
V = ConstraintProgrammingExtensions.XCSP3Positions
C = ConstraintProgrammingExtensions.XCSP3Condition
set = ConstraintProgrammingExtensions.XCSP3Maximum(5;
    list=V(1:3), index=P(4), rank=:first, condition=C(:eq,P(5)))
```

Optional indexing offsets default to 1 for Julia. Pass 0 explicitly when
translating an XCSP3 document with its default `startIndex`. Matrix storage is
column-major: in noOverlap, rows are dimensions and columns are boxes.
`XCSP3Slide` uses a vector-set template with local window positions, and its
first list controls window termination, following the
[reference XCSP3 parser](https://github.com/xcsp3team/XCSP3-Java-Tools/blob/master/src/main/java/org/xcsp/parser/entries/XConstraints.java).

This layer declares semantics, not a cost implementation. CBLS uses
Constraints.jl for evaluation; some decorated forms currently have Boolean
fallback penalties. XML parsing, bridges to other solvers and penalty-quality
qualification are separate contracts.

## Provisional API

```@docs
XCSP3Constant
XCSP3Variable
XCSP3Constants
XCSP3Variables
XCSP3Interval
XCSP3ValueSet
XCSP3Condition
XCSP3AllDifferent
XCSP3Sum
XCSP3Count
XCSP3NValues
XCSP3Cardinality
XCSP3Position
XCSP3Positions
XCSP3Expression
XCSP3Star
XCSP3Core
```

```@docs
semantic_id
semantic_variant
semantic_version
```
