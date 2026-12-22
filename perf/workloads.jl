module BridgeWorkloads

import ConstraintProgrammingExtensions as CP
import MathOptInterface as MOI

function prepare(family, ::Type{T}, n) where T
    constants = [T(mod(i, 3) - 1) for i in 1:n]
    bridge = family == "equal" ? CP.Bridges.AllEqual2EqualTo{T} : CP.Bridges.Decreasing2LP{T}
    set = family == "equal" ? CP.AllEqual(n) : CP.Decreasing(n)
    return (; constants, bridge, set)
end

function build(ctx)
    backend = MOI.Utilities.Model{eltype(ctx.constants)}()
    model = ctx.bridge(backend)
    variables = MOI.add_variables(model, length(ctx.constants))
    f = MOI.VectorAffineFunction{eltype(ctx.constants)}(MOI.VectorOfVariables(variables))
    copyto!(f.constants, ctx.constants)
    index = MOI.add_constraint(model, f, ctx.set)
    return (; backend, model, variables, index)
end

function verify(ctx, result)
    (; backend, model, variables, index) = result
    T = eltype(ctx.constants)
    n = length(variables)
    equality = ctx.set isa CP.AllEqual
    set_type = equality ? MOI.EqualTo{T} : MOI.GreaterThan{T}
    rows = MOI.get(backend, MOI.ListOfConstraintIndices{MOI.ScalarAffineFunction{T},set_type}())
    MOI.is_valid(model, index) && length(rows) == n - 1 || return false
    for target in (zeros(T, n), T.(n:-1:1), T.(1:n))
        lookup(v) = target[v.value] - ctx.constants[v.value]
        accepted = all(rows) do row
            affine = MOI.get(backend, MOI.ConstraintFunction(), row)
            bound = MOI.get(backend, MOI.ConstraintSet(), row)
            value = MOI.Utilities.eval_variables(lookup, affine)
            equality ? value == bound.value : value >= bound.lower
        end
        accepted == (equality ? allequal(target) : issorted(target; rev=true)) || return false
    end
    return true
end

function make_case(params)
    family = params["family"]
    family in ("equal", "decreasing") || throw(ArgumentError("Unknown bridge"))
    T = params["scalar"] == "Int" ? Int : Float64
    return (; prepare=() -> prepare(family, T, 32), operation=build, verify)
end

end
