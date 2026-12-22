"""Expand a positional XCSP3 slide into one template constraint per window."""
struct XCSP3SlideBridge{T,F,S} <: MOIBC.AbstractBridge
    constraints::Vector{MOI.ConstraintIndex{F,S}}
end

const _SlideScope = CP.XCSP3Positions{<:AbstractVector{Int}}

function MOI.supports_constraint(
    ::Type{<:XCSP3SlideBridge{T}},
    ::Union{Type{MOI.VectorOfVariables},Type{MOI.VectorAffineFunction{T}}},
    ::Type{CP.XCSP3Core{:slide,A}},
) where {T,A}
    return hasfield(A, :lists) &&
        fieldtype(A, :lists) <: Union{Tuple{Vararg{_SlideScope}},AbstractVector{<:_SlideScope}} &&
        hasfield(A, :template) && isconcretetype(fieldtype(A, :template))
end

function MOIBC.concrete_bridge_type(
    ::Type{<:XCSP3SlideBridge{T}}, ::Type{F}, ::Type{CP.XCSP3Core{:slide,A}},
) where {T,F<:MOI.AbstractVectorFunction,A}
    return XCSP3SlideBridge{T,F,fieldtype(A, :template)}
end

function MOIBC.bridge_constraint(
    ::Type{XCSP3SlideBridge{T,F,S}}, model, f::F, set::CP.XCSP3Slide,
) where {T,F,S}
    MOI.output_dimension(f) == MOI.dimension(set) ||
        throw(DimensionMismatch("XCSP3 slide function and set dimensions differ"))
    (; lists, offsets, collects, template) = set.arguments
    circular = get(set.arguments, :circular, false)
    circular isa Bool || throw(ArgumentError("XCSP3 slide circular must be Boolean"))
    !isempty(lists) && length(lists) == length(offsets) == length(collects) ||
        throw(DimensionMismatch("XCSP3 slide requires equal nonzero numbers of lists, offsets and collects"))
    all(scope -> !isempty(scope.indices), lists) || throw(ArgumentError("XCSP3 slide lists must be nonempty"))
    all(n -> n isa Int && n > 0, offsets) && all(n -> n isa Int && n > 0, collects) ||
        throw(ArgumentError("XCSP3 slide offsets and collects must be positive Ints"))
    fixed = haskey(set.arguments, :fixed) ? set.arguments.fixed.indices : ()
    sum(widen, collects) + length(fixed) == MOI.dimension(template) ||
        throw(DimensionMismatch("XCSP3 slide window and template dimensions differ"))

    last_start = length(first(lists).indices) - (circular ? 1 : first(collects))
    count = last_start < 0 ? 0 : div(last_start, first(offsets)) + 1
    if !circular && count > 0
        all(widemul(count - 1, offset) + n <= length(scope.indices)
            for (scope, offset, n) in zip(lists, offsets, collects)) ||
            throw(DimensionMismatch("a secondary list is too short for the linear XCSP3 slide"))
    end
    scalars = MOIU.scalarize(f)
    constraints = MOI.ConstraintIndex{F,S}[]
    sizehint!(constraints, count)
    positions = Int[]
    sizehint!(positions, MOI.dimension(template))
    for window in 0:(count - 1)
        empty!(positions)
        for (scope, offset, n) in zip(lists, offsets, collects)
            width = length(scope.indices)
            start = widemul(window, offset)
            for column in 0:(n - 1)
                index = circular ? mod(start + column, width) : start + column
                push!(positions, scope.indices[Int(index) + 1])
            end
        end
        append!(positions, fixed)
        push!(constraints, MOI.add_constraint(model, MOIU.vectorize(scalars[positions]), copy(template)))
    end
    return XCSP3SlideBridge{T,F,S}(constraints)
end

MOIB.added_constrained_variable_types(::Type{<:XCSP3SlideBridge}) = Tuple{Type}[]
MOIB.added_constraint_types(::Type{XCSP3SlideBridge{T,F,S}}) where {T,F,S} = [(F, S)]

function MOI.get(bridge::XCSP3SlideBridge{T,F,S}, ::MOI.NumberOfConstraints{F,S}) where {T,F,S}
    return length(bridge.constraints)
end

function MOI.get(bridge::XCSP3SlideBridge{T,F,S}, ::MOI.ListOfConstraintIndices{F,S}) where {T,F,S}
    return copy(bridge.constraints)
end

function MOI.delete(model::MOI.ModelLike, bridge::XCSP3SlideBridge)
    MOI.delete(model, bridge.constraints)
    return
end
