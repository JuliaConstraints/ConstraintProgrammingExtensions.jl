"""Split an active integer disequality into its two closed half-lines."""
struct IndicatorIntegerDifferentFromSplitBridge{T<:Signed,A} <: MOIBC.AbstractBridge
    selectors::Vector{MOI.VariableIndex}
    binaries::Vector{MOI.ConstraintIndex{MOI.VariableIndex,MOI.ZeroOne}}
    lower::MOI.ConstraintIndex{MOI.VectorAffineFunction{T},MOI.Indicator{MOI.ACTIVATE_ON_ONE,MOI.LessThan{T}}}
    upper::MOI.ConstraintIndex{MOI.VectorAffineFunction{T},MOI.Indicator{MOI.ACTIVATE_ON_ONE,MOI.GreaterThan{T}}}
    activation::MOI.ConstraintIndex{MOI.ScalarAffineFunction{T},MOI.EqualTo{T}}
end

function MOI.supports_constraint(
    ::Type{IndicatorIntegerDifferentFromSplitBridge{T,A}},
    ::Union{Type{MOI.VectorOfVariables},Type{MOI.VectorAffineFunction{T}}},
    ::Type{MOI.Indicator{A,CP.DifferentFrom{T}}},
) where {T<:Signed,A}
    return true
end

function MOIBC.bridge_constraint(
    ::Type{IndicatorIntegerDifferentFromSplitBridge{T,A}}, model,
    f::Union{MOI.VectorOfVariables,MOI.VectorAffineFunction{T}},
    set::MOI.Indicator{A,CP.DifferentFrom{T}},
) where {T<:Signed,A}
    MOI.output_dimension(f) == 2 || throw(DimensionMismatch("a disequality indicator needs two entries"))
    flag, expression = MOIU.scalarize(convert(MOI.VectorAffineFunction{T}, f))
    flag = MOIU.canonical(flag)
    length(flag.terms) == 1 ||
        throw(ArgumentError("the activation expression must be a binary variable or its complement"))
    term = only(flag.terms)
    CP.is_binary(model, term.variable) &&
        ((term.coefficient == one(T) && iszero(flag.constant)) ||
         (term.coefficient == -one(T) && isone(flag.constant))) ||
        throw(ArgumentError("the activation expression must be a binary variable or its complement"))
    all(term -> iszero(term.coefficient) || _indicator_integer_variable(model, term.variable), expression.terms) ||
        throw(ArgumentError("the integer disequality bridge needs an integer-valued affine expression"))
    difference = _indicator_difference(expression, set.set.value)

    selectors, binaries = MOI.add_constrained_variables(model, fill(MOI.ZeroOne(), 2))
    # Keep both indicators on the source expression: MOI can recompute their
    # bounds after a model edit, without a frozen bound on an auxiliary value.
    lower = MOI.add_constraint(model, MOIU.operate(vcat, T, selectors[1], difference),
        MOI.Indicator{MOI.ACTIVATE_ON_ONE}(MOI.LessThan(-one(T))))
    upper = MOI.add_constraint(model, MOIU.operate(vcat, T, selectors[2], difference),
        MOI.Indicator{MOI.ACTIVATE_ON_ONE}(MOI.GreaterThan(one(T))))
    selector_sum = MOI.ScalarAffineFunction([MOI.ScalarAffineTerm(one(T), v) for v in selectors], zero(T))
    activation = if A === MOI.ACTIVATE_ON_ONE
        MOIU.normalize_and_add_constraint(model, selector_sum - flag, MOI.EqualTo(zero(T)))
    else
        MOIU.normalize_and_add_constraint(model, selector_sum + flag, MOI.EqualTo(one(T)))
    end
    return IndicatorIntegerDifferentFromSplitBridge{T,A}(selectors, binaries, lower, upper, activation)
end

MOIB.added_constrained_variable_types(::Type{<:IndicatorIntegerDifferentFromSplitBridge}) = [(MOI.ZeroOne,)]

function MOIB.added_constraint_types(::Type{IndicatorIntegerDifferentFromSplitBridge{T,A}}) where {T,A}
    F = MOI.VectorAffineFunction{T}
    return [(F, MOI.Indicator{MOI.ACTIVATE_ON_ONE,MOI.LessThan{T}}),
        (F, MOI.Indicator{MOI.ACTIVATE_ON_ONE,MOI.GreaterThan{T}}),
        (MOI.ScalarAffineFunction{T}, MOI.EqualTo{T})]
end

MOI.get(b::IndicatorIntegerDifferentFromSplitBridge, ::MOI.NumberOfVariables) = length(b.selectors)
MOI.get(b::IndicatorIntegerDifferentFromSplitBridge, ::MOI.ListOfVariableIndices) = copy(b.selectors)
MOI.get(b::IndicatorIntegerDifferentFromSplitBridge, ::MOI.ListOfConstraintIndices{MOI.VariableIndex,MOI.ZeroOne}) = copy(b.binaries)
MOI.get(b::IndicatorIntegerDifferentFromSplitBridge{T}, ::MOI.ListOfConstraintIndices{MOI.VectorAffineFunction{T},MOI.Indicator{MOI.ACTIVATE_ON_ONE,MOI.LessThan{T}}}) where {T} = [b.lower]
MOI.get(b::IndicatorIntegerDifferentFromSplitBridge{T}, ::MOI.ListOfConstraintIndices{MOI.VectorAffineFunction{T},MOI.Indicator{MOI.ACTIVATE_ON_ONE,MOI.GreaterThan{T}}}) where {T} = [b.upper]
MOI.get(b::IndicatorIntegerDifferentFromSplitBridge{T}, ::MOI.ListOfConstraintIndices{MOI.ScalarAffineFunction{T},MOI.EqualTo{T}}) where {T} = [b.activation]

function MOI.get(b::IndicatorIntegerDifferentFromSplitBridge, ::MOI.NumberOfConstraints{F,S}) where {F,S}
    return length(MOI.get(b, MOI.ListOfConstraintIndices{F,S}()))
end

function MOI.delete(model::MOI.ModelLike, b::IndicatorIntegerDifferentFromSplitBridge)
    MOI.delete(model, b.activation)
    MOI.delete(model, b.lower)
    MOI.delete(model, b.upper)
    MOI.delete(model, b.selectors)
    return
end
