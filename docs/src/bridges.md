# Bridge tutorial

A constraint bridge translates a function and a set into constraints the
underlying MathOptInterface model accepts. You can inspect the resulting
model without installing a solver.

## Reformulate a vector equality

Here three affine expressions must all have the same value. The bridge
introduces two scalar equalities. Pass the original expressions, including
their constant terms, to the bridge wrapper.

```@example bridge
import ConstraintProgrammingExtensions as CP
import MathOptInterface as MOI

backend = MOI.Utilities.Model{Float64}()
model = CP.Bridges.AllEqual2EqualTo{Float64}(backend)
variables = MOI.add_variables(model, 3)
source = MOI.VectorAffineFunction{Float64}(MOI.VectorOfVariables(variables))
source.constants .= [-1.0, 0.0, 1.0]
index = MOI.add_constraint(model, source, CP.AllEqual(3))
@assert MOI.is_valid(model, index)
rows = MOI.get(backend, MOI.ListOfConstraintIndices{
    MOI.ScalarAffineFunction{Float64}, MOI.EqualTo{Float64}}())
@assert length(rows) == 2
length(rows)
```

## Verify a witness

The assignment `[2, 1, 0]` maps to three ones. Assigning one to every
variable instead gives three different values. Check both cases against
the scalar rows, including the normalized right-hand sides.

```@example bridge
function accepts(point)
    return all(rows) do row
        affine = MOI.get(backend, MOI.ConstraintFunction(), row)
        bound = MOI.get(backend, MOI.ConstraintSet(), row)
        value = MOI.Utilities.eval_variables(v -> point[v.value], affine)
        value == bound.value
    end
end
@assert accepts([2.0, 1.0, 0.0])
@assert !accepts([1.0, 1.0, 1.0])
```

For nonincreasing expressions use `CP.Bridges.Decreasing2LP{Float64}`
and `CP.Decreasing(3)`. The resulting inequalities compare adjacent
expressions. Ties are allowed.

## Memory and performance

Creating a bridge materializes rows owned by the backend. Construct the
model once if you need to inspect multiple assignments. Keep indices with
their owning model and check validity after structural changes.

The [bridge reference](reference/bridges_sets.md) describes the available
reformulations. To measure construction costs independently of a solver,
run the isolated performance project from the package root.

```sh
julia --project=perf -e 'using Pkg; Pkg.instantiate()'
julia --project=perf --threads=1 perf/run.jl
```

The workloads construct 32 shifted expressions with integer or floating
point coefficients. Correctness checks inspect all generated rows on three
witnesses. Measurements include a new backend and the returned model.

## Keep set data stable

Some sets retain the arrays passed to their constructors. For example,
`XCSP3AllDifferent` keeps its exception vector. Copy the vector before
construction if the caller will reuse it for another constraint.

```@example exceptions
import ConstraintProgrammingExtensions as CP
values_to_ignore = [0]
shared = CP.XCSP3AllDifferent(3; except=values_to_ignore)
independent = copy(shared)
@assert shared.except === values_to_ignore
push!(values_to_ignore, -1)
@assert shared.except == [0, -1]
@assert independent.except == [0]
independent.except
```

Here `copy(shared)` duplicates the outer vector. For nested mutable inputs,
use `deepcopy` on the input data when you need independent elements. Treat
posted data as read-only. Use the model's supported modification operations
to change a constraint. The bridge constructs model rows once at insertion.
Any storage for repeated assignment checks belongs to the evaluator.
