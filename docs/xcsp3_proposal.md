# Maintainer proposal: provisional XCSP3-core modelling carriers

Status: local prototype and review material, not an accepted upstream API.
This note can accompany a dedicated CPE branch and pull request. It does not
request a structural change to MathOptInterface.

## Problem and motivation

XCSP3 uses decision variables in more roles than a primary constrained list:
coefficients, comparison targets, counted values, occurrence bounds, selected
indices, task durations, resource heights and bin loads can themselves vary.
Some existing CPE sets express related concepts but have different argument
layouts or omit XCSP3 variants such as rank, exceptions or zero-length rules.

Our immediate objective is a faithful CPE → MOI → CBLS proof of concept.
Introducing a variable reference hidden inside a set would undermine MOI
copying and index remapping. Requiring a new MOI index mechanism is unnecessary:
the existing vector function can carry every variable role.

## Proposed representation

- Sets contain constants and layout descriptors only. All decision-variable
  references remain in the constrained MOI function.
- Compact carriers (`XCSP3Sum`, `XCSP3Count`, `XCSP3NValues`,
  `XCSP3Cardinality`) use a documented sequential packing order.
- The general `XCSP3Core{family}` carrier uses `XCSP3Position` and
  `XCSP3Positions` to select scalar/vector/matrix entries of that function.
  These are local positions, not `MOI.VariableIndex` values.
- A typed `XCSP3Expression` tree supports intension and expression-valued
  lists. It never evaluates arbitrary Julia source. This expression vocabulary
  is **not** a change to the ICN learning grammar.
- Named `XCSP3…` aliases make the provisional family visible to users and
  dispatch. Their names intentionally do not overwrite existing CPE types.
- Semantic identifiers record the family and XCSP3 variant without introducing
  a dependency on a solver, a parser, Constraints.jl or CompositionalNetworks.

Julia layout is 1-based and column-major. XCSP3 indexing origins are explicit
metadata, separate from Julia storage positions. A variable may appear in
multiple roles. Copies of stored mutable data are independent at the MOI
boundary. Unary semantic forms remain usable even when an XML production
imposes a larger minimum arity.

## What this PR should not claim

### Reference semantics and compatibility

XCSP3-specific carriers follow the versioned XCSP3-core specification where it
defines the semantics. Otherwise, preserve established CPE conventions rather
than changing upstream types. Incompatible variants should remain explicit until
a separate compatibility review agrees on a bridge or merger.

`XCSP3Cardinality` now defaults to `closed=false`, as specified by XCSP3-core 3.2
(Syntax 33) and already used by CPE's `GlobalCardinality`. Only our provisional
carrier's former `true` default was corrected. Explicit `closed=true` still selects
the closed form; existing `GlobalCardinality` types and bridges are not modified.
No change to the ICN grammar or explicit open/closed learning parameters is needed.

### Non-goals

- No modification of MathOptInterface.jl, its constraint indices or its
  lifecycle protocol is needed. Wrapper conformance changes belong to CBLS.
- The proposal is not a new solver or a complete XCSP3 XML importer.
- CPE does not implement Boolean concepts or penalties. Their implementation
  belongs to Constraints.jl and binding belongs to CBLS.
- Family-level coverage does not mean every serialization extension is
  implemented. In particular, the current extension carrier handles ordinary
  and starred tuples, **not** arbitrary short/hybrid tables.
- This does not establish support by other solvers. They must implement the
  corresponding function/set pairs or receive an appropriate bridge.
- Several decorated CBLS forms use exact Boolean fallback costs. Neither
  learning success nor equivalent search guidance is claimed.
- Legacy pre-populated LocalSearchSolvers models are not imported as MOI
  models by these carriers; build through MOI for transferable metadata.

## Compatibility and alternatives to discuss

Existing CPE types remain intact. Before stabilizing names, review the mapping
in `docs/src/reference/xcsp3_core.md` and classify each overlap:

1. Exact equivalence: reuse an existing CPE/MOI set, directly or by a bridge.
2. Equivalent after explicit decomposition: retain the required layout and
   prove the decomposition's semantics before adding a bridge.
3. Missing semantics: propose a genuinely new CPE set with a documented
   signature, rather than silently widening an existing type's contract.

For example, ordinary allDifferent overlaps MOI.AllDifferent, whereas matrix
and exception forms require explicit treatment. Static affine sums can reuse
MOI affine constraints; variable coefficients are not static affine data.
The noOverlap carrier must preserve dimensions, variable lengths and
zeroIgnored without requiring an end-variable block that the source model
does not contain.

Maintainers should decide whether the general carrier belongs in core CPE,
an extension, or an intermediate compatibility module; whether dedicated
concrete sets are preferable to aliases; and which bridges should accompany
the first public release. The current naming is deliberately provisional.

## Validation evidence — 5 September 2026

- CPE full suite: **68,931 passed**, including new argument/layout/copy and
  invalid-index tests. Existing bridge and FlatZinc tests still run.
- CPE strict HTML documentation build: passed.
- Downstream CBLS full suite: **43,454 passed** before the final language
  indexing refinement; subsequent four-thread targeted suite: **43,439 passed**.
  Includes independent exhaustive oracles, copied fixed-domain solves across
  structural families, indexed primal results and concurrent language calls.
- Constraints full suite: **105,930 passed** before the final compiled-language
  refinement, subsequently exercised by the CBLS language regressions.
- Six isolated PerfChecker structural workloads: passed; fixed 192-call
  samples at sizes 3/12/48, satisfying and violating inputs, 30 samples.
  These are downstream measurements, not performance promises for CPE itself.

The downstream tests require matching local development versions. The CPE PR
should include its own source, tests and reference documentation; downstream
solver changes and measurements should be linked as supporting evidence, not
introduced as CPE runtime dependencies. Public CI against a coordinated branch
or release must be verified before merge.

## Suggested review sequence

1. Review the semantic boundary and the variable-role representation.
2. Review constructor validation, copying, index origins and matrix layout.
3. Compare each carrier with existing CPE/MOI sets; agree on provisional scope.
4. Review standalone CPE tests and downstream integration evidence separately.
5. Agree on bridges, final names and compatibility/versioning before release.

Publication, acceptance of the API and release remain separate decisions.
