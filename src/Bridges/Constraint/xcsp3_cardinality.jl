"""Lower cardinality with fixed counted values to counts and bounded occurrences."""
struct XCSP3CardinalityBridge{T,O} <: MOIBC.AbstractBridge
    counts::Vector{MOI.ConstraintIndex{MOI.VectorAffineFunction{T},CP.Count{MOI.EqualTo{T}}}}
    domains::Vector{MOI.ConstraintIndex{MOI.ScalarAffineFunction{T},CP.Domain{T}}}
    variables::Vector{MOI.VariableIndex}
    bounds::Vector{MOI.ConstraintIndex{MOI.VariableIndex,MOI.Interval{T}}}
end

function MOI.supports_constraint(
    ::Type{<:XCSP3CardinalityBridge{T}},
    ::Union{Type{MOI.VectorOfVariables},Type{MOI.VectorAffineFunction{T}}},
    ::Type{CP.XCSP3Cardinality{V,O}},
) where {T<:Real,V<:CP.XCSP3Constants{<:Real},O<:Union{CP.XCSP3Constants,CP.XCSP3Variables}}
    return true
end

function MOIBC.concrete_bridge_type(
    ::Type{<:XCSP3CardinalityBridge{T}}, ::Type{F}, ::Type{CP.XCSP3Cardinality{V,O}},
) where {T,F<:MOI.AbstractVectorFunction,V,O}
    return XCSP3CardinalityBridge{T,O}
end

function _exact_cardinality_occurrence(::Type{T}, value) where {T}
    converted = convert(T, value)
    isfinite(converted) && converted == value ||
        throw(ArgumentError("XCSP3 cardinality occurrence is not exactly representable in $T"))
    return converted
end

function MOIBC.bridge_constraint(
    ::Type{XCSP3CardinalityBridge{T,O}}, model,
    f::MOI.VectorOfVariables, set::CP.XCSP3Cardinality,
) where {T,O}
    return MOIBC.bridge_constraint(XCSP3CardinalityBridge{T,O}, model,
        MOI.VectorAffineFunction{T}(f), set)
end

function MOIBC.bridge_constraint(
    ::Type{XCSP3CardinalityBridge{T,O}}, model,
    f::MOI.VectorAffineFunction{T}, set::CP.XCSP3Cardinality,
) where {T,O}
    MOI.output_dimension(f) == MOI.dimension(set) ||
        throw(DimensionMismatch("XCSP3 cardinality function and set dimensions differ"))
    n = set.list_length
    values = map(set.values.values) do value
        isfinite(value) || throw(ArgumentError("XCSP3 cardinality values must be finite"))
        converted = convert(T, value)
        converted == value ||
            throw(ArgumentError("XCSP3 cardinality value is not exactly representable in $T"))
        return converted
    end
    scalars = MOIU.scalarize(f)
    counted = scalars[1:n]
    variables = MOI.VariableIndex[]
    bounds = MOI.ConstraintIndex{MOI.VariableIndex,MOI.Interval{T}}[]
    occurrences = if set.occurs isa CP.XCSP3Constants
        # Check every bound before adding variables. The Count equality makes
        # an interval-bounded auxiliary integral through its counting semantics.
        specifications = map(set.occurs.values) do value
            value isa Integer && return _exact_cardinality_occurrence(T, value)
            lower = _exact_cardinality_occurrence(T, first(value))
            upper = _exact_cardinality_occurrence(T, last(value))
            return lower == upper ? lower : MOI.Interval(lower, upper)
        end
        map(specifications) do specification
            if specification isa MOI.Interval{T}
                variable, bound = MOI.add_constrained_variable(model, specification)
                push!(variables, variable)
                push!(bounds, bound)
                return MOI.ScalarAffineFunction([MOI.ScalarAffineTerm(one(T), variable)], zero(T))
            end
            return MOI.ScalarAffineFunction(MOI.ScalarAffineTerm{T}[], specification)
        end
    else
        scalars[(n + 1):end]
    end
    counts = MOI.ConstraintIndex{MOI.VectorAffineFunction{T},CP.Count{MOI.EqualTo{T}}}[
        MOI.add_constraint(model, MOIU.vectorize([occurrence; counted]), CP.Count(n, MOI.EqualTo(value)))
        for (value, occurrence) in zip(values, occurrences)
    ]
    domains = MOI.ConstraintIndex{MOI.ScalarAffineFunction{T},CP.Domain{T}}[]
    if set.closed
        domain = CP.Domain(Set{T}(values))
        for scalar in counted
            push!(domains, MOI.add_constraint(model, scalar, copy(domain)))
        end
    end
    return XCSP3CardinalityBridge{T,O}(counts, domains, variables, bounds)
end

function MOIB.added_constrained_variable_types(::Type{XCSP3CardinalityBridge{T,O}}) where {T,O}
    return O <: Union{CP.XCSP3Constants{<:Integer},CP.XCSP3Variables} ?
        Tuple{Type}[] : [(MOI.Interval{T},)]
end

function MOIB.added_constraint_types(::Type{<:XCSP3CardinalityBridge{T}}) where {T}
    return [(MOI.VectorAffineFunction{T}, CP.Count{MOI.EqualTo{T}}),
        (MOI.ScalarAffineFunction{T}, CP.Domain{T})]
end

function MOI.get(bridge::XCSP3CardinalityBridge{T},
    ::MOI.NumberOfConstraints{MOI.VectorAffineFunction{T},CP.Count{MOI.EqualTo{T}}},
) where {T}
    return length(bridge.counts)
end

function MOI.get(bridge::XCSP3CardinalityBridge{T},
    ::MOI.ListOfConstraintIndices{MOI.VectorAffineFunction{T},CP.Count{MOI.EqualTo{T}}},
) where {T}
    return copy(bridge.counts)
end

function MOI.get(bridge::XCSP3CardinalityBridge{T},
    ::MOI.NumberOfConstraints{MOI.ScalarAffineFunction{T},CP.Domain{T}},
) where {T}
    return length(bridge.domains)
end

function MOI.get(bridge::XCSP3CardinalityBridge{T},
    ::MOI.ListOfConstraintIndices{MOI.ScalarAffineFunction{T},CP.Domain{T}},
) where {T}
    return copy(bridge.domains)
end

MOI.get(bridge::XCSP3CardinalityBridge, ::MOI.NumberOfVariables) = length(bridge.variables)
MOI.get(bridge::XCSP3CardinalityBridge, ::MOI.ListOfVariableIndices) = copy(bridge.variables)

function MOI.get(bridge::XCSP3CardinalityBridge{T},
    ::MOI.NumberOfConstraints{MOI.VariableIndex,MOI.Interval{T}},
) where {T}
    return length(bridge.bounds)
end

function MOI.get(bridge::XCSP3CardinalityBridge{T},
    ::MOI.ListOfConstraintIndices{MOI.VariableIndex,MOI.Interval{T}},
) where {T}
    return copy(bridge.bounds)
end

function MOI.delete(model::MOI.ModelLike, bridge::XCSP3CardinalityBridge)
    MOI.delete(model, bridge.counts)
    MOI.delete(model, bridge.domains)
    MOI.delete(model, bridge.variables)
    return
end
