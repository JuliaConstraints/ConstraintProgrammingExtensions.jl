"""Project positional XCSP3 comparisons onto the standard comparison sets."""
struct XCSP3ComparisonBridge{T,K,S,F} <: MOIBC.AbstractBridge
    constraints::Vector{MOI.ConstraintIndex{F,S}}
end

const XCSP3AllEqualBridge{T} = XCSP3ComparisonBridge{T,:all_equal,CP.AllEqual}
const XCSP3AllDifferentBridge{T} = XCSP3ComparisonBridge{T,:all_different,MOI.AllDifferent}

function MOI.supports_constraint(
    ::Type{<:XCSP3ComparisonBridge{T,K}},
    ::Union{Type{MOI.VectorOfVariables},Type{MOI.VectorAffineFunction{T}}},
    ::Type{CP.XCSP3Core{K,A}},
) where {T,K,A}
    if fieldnames(A) == (:list,)
        return fieldtype(A, :list) <: CP.XCSP3Positions{<:AbstractVector{Int}}
    end
    return K === :all_different && fieldnames(A) == (:matrix,) &&
        fieldtype(A, :matrix) <: CP.XCSP3Positions{<:AbstractMatrix{Int}}
end

function MOIBC.concrete_bridge_type(
    ::Type{<:XCSP3ComparisonBridge{T,K,S}}, ::Type{F}, ::Type{CP.XCSP3Core{K,A}},
) where {T,K,S,F<:MOI.AbstractVectorFunction,A}
    return XCSP3ComparisonBridge{T,K,S,F}
end

function MOIBC.bridge_constraint(
    ::Type{XCSP3ComparisonBridge{T,K,S,F}}, model, f::F, set::CP.XCSP3Core{K},
) where {T,K,S,F}
    MOI.output_dimension(f) == MOI.dimension(set) ||
        throw(DimensionMismatch("XCSP3 comparison function and set dimensions differ"))
    groups = if haskey(set.arguments, :matrix)
        positions = set.arguments.matrix.indices
        Iterators.flatten((eachrow(positions), eachcol(positions)))
    else
        (set.arguments.list.indices,)
    end
    scalars = MOIU.scalarize(f)
    constraints = MOI.ConstraintIndex{F,S}[
        MOI.add_constraint(model, MOIU.vectorize(scalars[positions]), S(length(positions)))
        for positions in groups if length(positions) > 1
    ]
    return XCSP3ComparisonBridge{T,K,S,F}(constraints)
end

MOIB.added_constrained_variable_types(::Type{<:XCSP3ComparisonBridge}) = Tuple{Type}[]

function MOIB.added_constraint_types(::Type{XCSP3ComparisonBridge{T,K,S,F}}) where {T,K,S,F}
    return [(F, S)]
end

function MOI.get(bridge::XCSP3ComparisonBridge{T,K,S,F},
    ::MOI.NumberOfConstraints{F,S},
) where {T,K,S,F}
    return length(bridge.constraints)
end

function MOI.get(bridge::XCSP3ComparisonBridge{T,K,S,F},
    ::MOI.ListOfConstraintIndices{F,S},
) where {T,K,S,F}
    return copy(bridge.constraints)
end

function MOI.delete(model::MOI.ModelLike, bridge::XCSP3ComparisonBridge)
    MOI.delete(model, bridge.constraints)
    return
end
