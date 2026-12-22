"""Repack the all-variable XCSP3 cardinality form and enforce distinct values."""
struct XCSP3DistributeBridge{T} <: MOIBC.AbstractBridge
    counts::MOI.ConstraintIndex{MOI.VectorOfVariables,
        CP.GlobalCardinality{CP.VARIABLE_COUNTED_VALUES,CP.OPEN_COUNTED_VALUES,T}}
    distinct::MOI.ConstraintIndex{MOI.VectorOfVariables,MOI.AllDifferent}
    closure::Union{Nothing,MOI.ConstraintIndex{MOI.ScalarAffineFunction{T},MOI.EqualTo{T}}}
end

function MOI.supports_constraint(
    ::Type{XCSP3DistributeBridge{T}}, ::Type{MOI.VectorOfVariables},
    ::Type{CP.XCSP3Cardinality{CP.XCSP3Variables,CP.XCSP3Variables}},
) where {T<:Real}
    return true
end

function MOIBC.bridge_constraint(
    ::Type{XCSP3DistributeBridge{T}}, model, f::MOI.VectorOfVariables,
    set::CP.XCSP3Cardinality{CP.XCSP3Variables,CP.XCSP3Variables},
) where {T}
    length(f.variables) == MOI.dimension(set) ||
        throw(DimensionMismatch("XCSP3 distribute function and set dimensions differ"))
    n, m = set.list_length, set.values.length
    list = f.variables[1:n]
    counted = f.variables[(n + 1):(n + m)]
    occurrences = f.variables[(n + m + 1):end]
    total = set.closed ? _exact_cardinality_occurrence(T, n) : nothing
    counts = MOI.add_constraint(model, MOI.VectorOfVariables([list; occurrences; counted]),
        CP.GlobalCardinality{CP.VARIABLE_COUNTED_VALUES,CP.OPEN_COUNTED_VALUES,T}(n, m))
    distinct = MOI.add_constraint(model, MOI.VectorOfVariables(counted), MOI.AllDifferent(m))
    # Distinct counted values ensure each source entry contributes at most
    # one to the total occurrence count; a total of n enforces closure.
    closure = if set.closed
        terms = [MOI.ScalarAffineTerm(one(T), occurrence) for occurrence in occurrences]
        MOI.add_constraint(model, MOI.ScalarAffineFunction(terms, zero(T)), MOI.EqualTo(total))
    else
        nothing
    end
    return XCSP3DistributeBridge{T}(counts, distinct, closure)
end

MOIB.added_constrained_variable_types(::Type{<:XCSP3DistributeBridge}) = Tuple{Type}[]

function MOIB.added_constraint_types(::Type{XCSP3DistributeBridge{T}}) where {T}
    return [
        (MOI.VectorOfVariables, CP.GlobalCardinality{CP.VARIABLE_COUNTED_VALUES,CP.OPEN_COUNTED_VALUES,T}),
        (MOI.VectorOfVariables, MOI.AllDifferent),
        (MOI.ScalarAffineFunction{T}, MOI.EqualTo{T}),
    ]
end

function MOI.get(bridge::XCSP3DistributeBridge{T},
    ::MOI.ListOfConstraintIndices{MOI.VectorOfVariables,
        CP.GlobalCardinality{CP.VARIABLE_COUNTED_VALUES,CP.OPEN_COUNTED_VALUES,T}},
) where {T}
    return [bridge.counts]
end

function MOI.get(bridge::XCSP3DistributeBridge,
    ::MOI.ListOfConstraintIndices{MOI.VectorOfVariables,MOI.AllDifferent},
)
    return [bridge.distinct]
end

function MOI.get(bridge::XCSP3DistributeBridge{T},
    ::MOI.ListOfConstraintIndices{MOI.ScalarAffineFunction{T},MOI.EqualTo{T}},
) where {T}
    F, S = MOI.ScalarAffineFunction{T}, MOI.EqualTo{T}
    return isnothing(bridge.closure) ? MOI.ConstraintIndex{F,S}[] : [bridge.closure]
end

function MOI.get(::XCSP3DistributeBridge{T},
    ::MOI.NumberOfConstraints{MOI.VectorOfVariables,
        CP.GlobalCardinality{CP.VARIABLE_COUNTED_VALUES,CP.OPEN_COUNTED_VALUES,T}},
) where {T}
    return 1
end

MOI.get(::XCSP3DistributeBridge, ::MOI.NumberOfConstraints{MOI.VectorOfVariables,MOI.AllDifferent}) = 1

function MOI.get(bridge::XCSP3DistributeBridge{T},
    ::MOI.NumberOfConstraints{MOI.ScalarAffineFunction{T},MOI.EqualTo{T}},
) where {T}
    return Int(!isnothing(bridge.closure))
end

function MOI.delete(model::MOI.ModelLike, bridge::XCSP3DistributeBridge)
    MOI.delete(model, bridge.counts)
    MOI.delete(model, bridge.distinct)
    isnothing(bridge.closure) || MOI.delete(model, bridge.closure)
    return
end
