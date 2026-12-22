_REIF_EQTO_FLOAT_EPSILON = 1.0e-5

"""
Bridges `CP.Reification{MOI.EqualTo}` to MILP constraints.
"""
struct ReificationEqualTo2MILPBridge{T <: Real} <: MOIBC.AbstractBridge
    var_abs::MOI.VariableIndex
    var_abs_int::Union{Nothing, MOI.ConstraintIndex{MOI.VariableIndex, MOI.Integer}}
    con_abs::MOI.ConstraintIndex{MOI.VectorAffineFunction{T}, CP.AbsoluteValue}
    con_bigm::MOI.ConstraintIndex{MOI.ScalarAffineFunction{T}, MOI.LessThan{T}}
    con_smallm::MOI.ConstraintIndex{MOI.ScalarAffineFunction{T}, MOI.LessThan{T}}
end

function MOIBC.bridge_constraint(
    ::Type{ReificationEqualTo2MILPBridge{T}},
    model,
    f::MOI.VectorOfVariables,
    s::CP.Reification{MOI.EqualTo{T}},
) where {T}
    return MOIBC.bridge_constraint(
        ReificationEqualTo2MILPBridge{T},
        model,
        MOI.VectorAffineFunction{T}(f),
        s,
    )
end

function MOIBC.bridge_constraint(
    ::Type{ReificationEqualTo2MILPBridge{T}},
    model,
    f::MOI.VectorAffineFunction{T},
    s::CP.Reification{MOI.EqualTo{T}},
) where {T <: Real}
    f_scalars = MOIU.scalarize(f)

    # For this formulation work, both lower and upper bounds are required on
    # the constrained expression (but obviously not on the binary reified 
    # variable).
    @assert CP.is_binary(model, f_scalars[1])
    exact_offset = Rational{BigInt}(f_scalars[2].constant) - Rational{BigInt}(s.set.value)
    offset = convert(T, exact_offset)
    offset == exact_offset ||
        throw(ArgumentError("reified equality residual is not exactly representable in $T"))
    residual = MOI.ScalarAffineFunction(f_scalars[2].terms, offset)
    bigm = _bounded_affine_magnitude(model, residual)

    # A true indicator forces a zero residual.
    if T <: Integer
        var_abs, var_abs_int = MOI.add_constrained_variable(model, MOI.Integer())
    else
        var_abs = MOI.add_variable(model)
        var_abs_int = nothing
    end

    con_abs = MOI.add_constraint(
        model, 
        MOIU.vectorize(
            MOI.ScalarAffineFunction{T}[
                one(T) * var_abs,
                residual
            ]
        ), 
        CP.AbsoluteValue()
    )

    con_bigm = MOIU.normalize_and_add_constraint(
        model, 
        var_abs - bigm * (one(T) - f_scalars[1]), 
        MOI.LessThan(zero(T))
    )

    # A false indicator requires a nonzero residual.
    con_smallm = MOIU.normalize_and_add_constraint(
        model, 
        if T <: Integer
            one(T) - f_scalars[1] - var_abs
        else
            one(T) - f_scalars[1] - var_abs / T(_REIF_EQTO_FLOAT_EPSILON)
        end,
        MOI.LessThan(zero(T)),
    )

    return ReificationEqualTo2MILPBridge{T}(var_abs, var_abs_int, con_abs, con_bigm, con_smallm)
end

function MOI.supports_constraint(
    ::Type{ReificationEqualTo2MILPBridge{T}},
    ::Union{Type{MOI.VectorOfVariables}, Type{MOI.VectorAffineFunction{T}}},
    ::Type{CP.Reification{MOI.EqualTo{T}}},
) where {T <: Real}
    return true
end

function MOI.delete(model::MOI.ModelLike, bridge::ReificationEqualTo2MILPBridge)
    MOI.delete(model, bridge.con_abs)
    MOI.delete(model, bridge.con_bigm)
    MOI.delete(model, bridge.con_smallm)
    MOI.delete(model, bridge.var_abs)
    return
end

function MOIB.added_constrained_variable_types(::Type{ReificationEqualTo2MILPBridge{T}}) where {T <: Real}
    return Tuple{Type}[]
end

function MOIB.added_constrained_variable_types(::Type{ReificationEqualTo2MILPBridge{T}}) where {T <: Integer}
    return [(MOI.Integer,)]
end

function MOIB.added_constraint_types(::Type{ReificationEqualTo2MILPBridge{T}}) where {T <: Real}
    return [
        (MOI.VectorAffineFunction{T}, CP.AbsoluteValue),
        (MOI.ScalarAffineFunction{T}, MOI.LessThan{T}),
    ]
end

function MOI.get(::ReificationEqualTo2MILPBridge{T}, ::MOI.NumberOfVariables) where {T <: Real}
    return 1
end

function MOI.get(
    ::ReificationEqualTo2MILPBridge{T},
    ::MOI.NumberOfConstraints{
        MOI.VariableIndex, MOI.Integer,
    },
) where {T <: Real}
    return 0
end

function MOI.get(
    ::ReificationEqualTo2MILPBridge{T},
    ::MOI.NumberOfConstraints{
        MOI.VariableIndex, MOI.Integer,
    },
) where {T <: Integer}
    return 1
end

function MOI.get(
    ::ReificationEqualTo2MILPBridge{T},
    ::MOI.NumberOfConstraints{
        MOI.VectorAffineFunction{T}, CP.AbsoluteValue,
    },
) where {T <: Real}
    return 1
end

function MOI.get(
    ::ReificationEqualTo2MILPBridge{T},
    ::MOI.NumberOfConstraints{
        MOI.ScalarAffineFunction{T}, MOI.LessThan{T},
    },
) where {T <: Real}
    return 2
end

function MOI.get(
    b::ReificationEqualTo2MILPBridge{T},
    ::MOI.ListOfVariableIndices,
) where {T <: Real}
    return [b.var_abs]
end

function MOI.get(
    b::ReificationEqualTo2MILPBridge{T},
    ::MOI.ListOfConstraintIndices{
        MOI.VariableIndex, MOI.Integer,
    },
) where {T <: Integer}
    return [b.var_abs_int]
end

function MOI.get(
    b::ReificationEqualTo2MILPBridge{T},
    ::MOI.ListOfConstraintIndices{
        MOI.VectorAffineFunction{T}, CP.AbsoluteValue,
    },
) where {T <: Real}
    return [b.con_abs]
end

function MOI.get(
    b::ReificationEqualTo2MILPBridge{T},
    ::MOI.ListOfConstraintIndices{
        MOI.ScalarAffineFunction{T}, MOI.LessThan{T},
    },
) where {T <: Real}
    return [b.con_bigm, b.con_smallm]
end
