"""Lower a positional XCSP3 instantiation to scalar affine equalities, skipping stars."""
struct XCSP3InstantiationBridge{T} <: MOIBC.AbstractBridge
    constraints::Vector{MOI.ConstraintIndex{MOI.ScalarAffineFunction{T},MOI.EqualTo{T}}}
end

function MOI.supports_constraint(
    ::Type{XCSP3InstantiationBridge{T}},
    ::Union{Type{MOI.VectorOfVariables},Type{MOI.VectorAffineFunction{T}}},
    ::Type{CP.XCSP3Core{:instantiation,A}},
) where {T<:Union{Integer,AbstractFloat,Rational},A}
    return hasfield(A, :list) && hasfield(A, :values) &&
        fieldtype(A, :list) <: CP.XCSP3Positions{<:AbstractVector{Int}} &&
        fieldtype(A, :values) <: CP._XCSP3LiteralRow
end

function MOIBC.bridge_constraint(
    ::Type{XCSP3InstantiationBridge{T}}, model,
    f::MOI.VectorOfVariables, set::CP.XCSP3Instantiation,
) where {T}
    return MOIBC.bridge_constraint(XCSP3InstantiationBridge{T}, model,
        MOI.VectorAffineFunction{T}(f), set)
end

function MOIBC.bridge_constraint(
    ::Type{XCSP3InstantiationBridge{T}}, model,
    f::MOI.VectorAffineFunction{T}, set::CP.XCSP3Instantiation,
) where {T}
    positions = set.arguments.list.indices
    values = set.arguments.values
    length(positions) == length(values) ||
        throw(DimensionMismatch("XCSP3 instantiation needs one value per position"))
    MOI.output_dimension(f) == MOI.dimension(set) ||
        throw(DimensionMismatch("XCSP3 instantiation function and set dimensions differ"))
    scalars = MOIU.scalarize(f)
    equalities = map(positions, collect(values)) do position, value
        value isa CP.XCSP3Star && return nothing
        isfinite(value) || throw(ArgumentError("XCSP3 instantiation values must be finite"))
        target = convert(T, value)
        target == value ||
            throw(ArgumentError("XCSP3 instantiation value is not exactly representable in $T"))
        scalar = scalars[position]
        iszero(scalar.constant) && return (scalar, MOI.EqualTo(target))
        isfinite(scalar.constant) || throw(ArgumentError("XCSP3 instantiation needs a finite affine constant"))
        exact = Rational{BigInt}(target) - Rational{BigInt}(scalar.constant)
        shifted = convert(T, exact)
        shifted == exact ||
            throw(ArgumentError("normalized XCSP3 instantiation value is not exactly representable in $T"))
        return (MOI.ScalarAffineFunction(scalar.terms, zero(T)), MOI.EqualTo(shifted))
    end
    constraints = MOI.ConstraintIndex{MOI.ScalarAffineFunction{T},MOI.EqualTo{T}}[
        MOI.add_constraint(model, scalar, equality)
        for (scalar, equality) in Iterators.filter(!isnothing, equalities)
    ]
    return XCSP3InstantiationBridge{T}(constraints)
end

MOIB.added_constrained_variable_types(::Type{<:XCSP3InstantiationBridge}) = Tuple{Type}[]

function MOIB.added_constraint_types(::Type{XCSP3InstantiationBridge{T}}) where {T}
    return [(MOI.ScalarAffineFunction{T}, MOI.EqualTo{T})]
end

function MOI.get(bridge::XCSP3InstantiationBridge{T},
    ::MOI.NumberOfConstraints{MOI.ScalarAffineFunction{T},MOI.EqualTo{T}},
) where {T}
    return length(bridge.constraints)
end

function MOI.get(bridge::XCSP3InstantiationBridge{T},
    ::MOI.ListOfConstraintIndices{MOI.ScalarAffineFunction{T},MOI.EqualTo{T}},
) where {T}
    return copy(bridge.constraints)
end

function MOI.delete(model::MOI.ModelLike, bridge::XCSP3InstantiationBridge)
    MOI.delete(model, bridge.constraints)
    return
end
