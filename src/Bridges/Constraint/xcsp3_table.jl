"""Project a typed XCSP3 positive table with constant cells to MOI.Table."""
struct XCSP3TableBridge{T,F} <: MOIBC.AbstractBridge
    constraint::MOI.ConstraintIndex{F,MOI.Table{T}}
end

const _XCSP3TableRow = Union{Tuple{Vararg{Real}},AbstractVector{<:Real}}

function MOI.supports_constraint(
    ::Type{<:XCSP3TableBridge{T}},
    ::Union{Type{MOI.VectorOfVariables},Type{MOI.VectorAffineFunction{T}}},
    ::Type{CP.XCSP3Core{:extension,A}},
) where {T<:Real,A}
    # Omission of positive is the supports form. An explicit Boolean flag
    # can also denote conflicts, so a type-based bridge cannot select it.
    return length(fieldnames(A)) == 2 && hasfield(A, :list) && hasfield(A, :tuples) &&
        fieldtype(A, :list) <: CP.XCSP3Positions{<:AbstractVector{Int}} &&
        fieldtype(A, :tuples) <: Union{Tuple{Vararg{_XCSP3TableRow}},AbstractVector{<:_XCSP3TableRow}}
end

function MOIBC.concrete_bridge_type(
    ::Type{<:XCSP3TableBridge{T}}, ::Type{F}, ::Type{CP.XCSP3Core{:extension,A}},
) where {T,F<:MOI.AbstractVectorFunction,A}
    return XCSP3TableBridge{T,F}
end

function MOIBC.bridge_constraint(
    ::Type{XCSP3TableBridge{T,F}}, model, f::F, set::CP.XCSP3Extension,
) where {T,F}
    MOI.output_dimension(f) == MOI.dimension(set) ||
        throw(DimensionMismatch("XCSP3 extension function and set dimensions differ"))
    positions = set.arguments.list.indices
    tuples = set.arguments.tuples
    scope = unique(positions)
    columns = Dict(position => column for (column, position) in enumerate(scope))
    projected = MOIU.vectorize(MOIU.scalarize(f)[scope])
    table = Matrix{T}(undef, length(tuples), length(scope))
    accepted = 0
    for tuple in tuples
        length(tuple) == length(positions) ||
            throw(DimensionMismatch("XCSP3 extension tuple arity differs from its list"))
        row = accepted + 1
        assigned = falses(length(scope))
        consistent = true
        for (position, value) in zip(positions, tuple)
            isfinite(value) || throw(ArgumentError("XCSP3 table values must be finite"))
            converted = convert(T, value)
            converted == value ||
                throw(ArgumentError("XCSP3 table value is not exactly representable in $T"))
            column = columns[position]
            if assigned[column]
                consistent &= table[row, column] == converted
            else
                table[row, column] = converted
                assigned[column] = true
            end
        end
        accepted += consistent
    end
    accepted == size(table, 1) || (table = table[1:accepted, :])
    return XCSP3TableBridge{T,F}(MOI.add_constraint(model, projected, MOI.Table(table)))
end

MOIB.added_constrained_variable_types(::Type{<:XCSP3TableBridge}) = Tuple{Type}[]
MOIB.added_constraint_types(::Type{XCSP3TableBridge{T,F}}) where {T,F} = [(F, MOI.Table{T})]

MOI.get(::XCSP3TableBridge{T,F}, ::MOI.NumberOfConstraints{F,MOI.Table{T}}) where {T,F} = 1

function MOI.get(bridge::XCSP3TableBridge{T,F}, ::MOI.ListOfConstraintIndices{F,MOI.Table{T}}) where {T,F}
    return [bridge.constraint]
end

function MOI.delete(model::MOI.ModelLike, bridge::XCSP3TableBridge)
    MOI.delete(model, bridge.constraint)
    return
end

const _XCSP3ShortCell = Union{Real,CP.XCSP3Star}
const _XCSP3ShortRow = Union{Tuple{Vararg{_XCSP3ShortCell}},AbstractVector{<:_XCSP3ShortCell}}
const _XCSP3ShortIndicator{T} = MOI.Indicator{MOI.ACTIVATE_ON_ONE,MOI.EqualTo{T}}

const _XCSP3ConflictIndicator{T} = MOI.Indicator{MOI.ACTIVATE_ON_ONE,CP.DifferentFrom{T}}

"""Select a matching support, or select a differing cell in each conflict."""
struct XCSP3ShortTableBridge{T,E} <: MOIBC.AbstractBridge
    source::Union{MOI.VectorOfVariables,MOI.VectorAffineFunction{T}}
    selectors::Vector{MOI.VariableIndex}
    binaries::Vector{MOI.ConstraintIndex{MOI.VariableIndex,MOI.ZeroOne}}
    cells::Vector{MOI.ConstraintIndex{MOI.VectorAffineFunction{T},_XCSP3ShortIndicator{T}}}
    differences::Vector{MOI.ConstraintIndex{MOI.VectorAffineFunction{T},_XCSP3ConflictIndicator{T}}}
    coverage::Vector{MOI.ConstraintIndex{MOI.ScalarAffineFunction{T},MOI.EqualTo{T}}}
end

function MOI.supports_constraint(
    ::Type{<:XCSP3ShortTableBridge{T}},
    ::Union{Type{MOI.VectorOfVariables},Type{MOI.VectorAffineFunction{T}}},
    ::Type{CP.XCSP3Core{:extension,A}},
) where {T<:Real,A}
    return hasfield(A, :list) && hasfield(A, :tuples) &&
        (!hasfield(A, :positive) || fieldtype(A, :positive) === Bool) &&
        fieldtype(A, :list) <: CP.XCSP3Positions{<:AbstractVector{Int}} &&
        fieldtype(A, :tuples) <: Union{Tuple{Vararg{_XCSP3ShortRow}},AbstractVector{<:_XCSP3ShortRow}}
end

function MOIBC.concrete_bridge_type(
    ::Type{<:XCSP3ShortTableBridge{T}}, ::Type{F}, ::Type{CP.XCSP3Core{:extension,A}},
) where {T,F<:MOI.AbstractVectorFunction,A}
    return XCSP3ShortTableBridge{T,hasfield(A, :positive)}
end

function MOIBC.bridge_constraint(
    ::Type{XCSP3ShortTableBridge{T,E}}, model,
    f::Union{MOI.VectorOfVariables,MOI.VectorAffineFunction{T}}, set::CP.XCSP3Extension,
) where {T<:Real,E}
    MOI.output_dimension(f) == MOI.dimension(set) ||
        throw(DimensionMismatch("XCSP3 extension function and set dimensions differ"))
    positions = set.arguments.list.indices
    expressions = MOIU.scalarize(convert(MOI.VectorAffineFunction{T}, f))
    checkbounds(expressions, positions)
    rows = Vector{Tuple{Int,T}}[]
    for tuple in set.arguments.tuples
        length(tuple) == length(positions) ||
            throw(DimensionMismatch("XCSP3 extension tuple arity differs from its list"))
        row = Tuple{Int,T}[]
        seen = Dict{Int,T}()
        consistent = true
        for (position, value) in zip(positions, tuple)
            value isa CP.XCSP3Star && continue
            isfinite(value) || throw(ArgumentError("XCSP3 table values must be finite"))
            converted = convert(T, value)
            converted == value ||
                throw(ArgumentError("XCSP3 table value is not exactly representable in $T"))
            if haskey(seen, position)
                consistent &= seen[position] == converted
            else
                seen[position] = converted
                push!(row, (position, converted))
            end
        end
        consistent && push!(rows, row)
    end

    positive = get(set.arguments, :positive, true)
    count = positive ? length(rows) : sum(length, rows; init=0)
    selectors, binaries = MOI.add_constrained_variables(model, fill(MOI.ZeroOne(), count))
    cells = MOI.ConstraintIndex{MOI.VectorAffineFunction{T},_XCSP3ShortIndicator{T}}[]
    differences = MOI.ConstraintIndex{MOI.VectorAffineFunction{T},_XCSP3ConflictIndicator{T}}[]
    coverage = MOI.ConstraintIndex{MOI.ScalarAffineFunction{T},MOI.EqualTo{T}}[]
    if positive
        for (selector, row) in zip(selectors, rows)
            for (column, value) in row
                pair = MOIU.operate(vcat, T, selector, expressions[column])
                push!(cells, MOI.add_constraint(model, pair, MOI.Indicator{MOI.ACTIVATE_ON_ONE}(MOI.EqualTo(value))))
            end
        end
        push!(coverage, _xcsp3_select_one(model, T, selectors))
    else
        offset = 0
        for row in rows
            row_selectors = view(selectors, offset + 1:offset + length(row))
            for (selector, (column, value)) in zip(row_selectors, row)
                pair = MOIU.operate(vcat, T, selector, expressions[column])
                push!(differences, MOI.add_constraint(model, pair,
                    MOI.Indicator{MOI.ACTIVATE_ON_ONE}(CP.DifferentFrom(value))))
            end
            push!(coverage, _xcsp3_select_one(model, T, row_selectors))
            offset += length(row)
        end
    end
    return XCSP3ShortTableBridge{T,E}(copy(f), selectors, binaries, cells, differences, coverage)
end

function _xcsp3_select_one(model, ::Type{T}, selectors) where {T}
    terms = [MOI.ScalarAffineTerm(one(T), selector) for selector in selectors]
    return MOI.add_constraint(model, MOI.ScalarAffineFunction(terms, zero(T)), MOI.EqualTo(one(T)))
end

MOIB.added_constrained_variable_types(::Type{<:XCSP3ShortTableBridge}) = [(MOI.ZeroOne,)]
function MOIB.added_constraint_types(::Type{XCSP3ShortTableBridge{T,E}}) where {T,E}
    constraints = Tuple{Type,Type}[(MOI.VectorAffineFunction{T}, _XCSP3ShortIndicator{T}),
        (MOI.ScalarAffineFunction{T}, MOI.EqualTo{T})]
    E && push!(constraints, (MOI.VectorAffineFunction{T}, _XCSP3ConflictIndicator{T}))
    return constraints
end

MOI.get(b::XCSP3ShortTableBridge, ::MOI.NumberOfVariables) = length(b.selectors)
MOI.get(b::XCSP3ShortTableBridge, ::MOI.ListOfVariableIndices) = copy(b.selectors)
MOI.get(::MOI.ModelLike, ::MOI.ConstraintFunction, b::XCSP3ShortTableBridge) = copy(b.source)

function MOI.get(b::XCSP3ShortTableBridge, ::MOI.ListOfConstraintIndices{MOI.VariableIndex,MOI.ZeroOne})
    return copy(b.binaries)
end
function MOI.get(b::XCSP3ShortTableBridge{T}, ::MOI.ListOfConstraintIndices{MOI.VectorAffineFunction{T},_XCSP3ShortIndicator{T}}) where {T}
    return copy(b.cells)
end
function MOI.get(b::XCSP3ShortTableBridge{T}, ::MOI.ListOfConstraintIndices{MOI.ScalarAffineFunction{T},MOI.EqualTo{T}}) where {T}
    return copy(b.coverage)
end
function MOI.get(b::XCSP3ShortTableBridge{T}, ::MOI.ListOfConstraintIndices{MOI.VectorAffineFunction{T},_XCSP3ConflictIndicator{T}}) where {T}
    return copy(b.differences)
end
function MOI.get(b::XCSP3ShortTableBridge, attr::MOI.NumberOfConstraints{F,S}) where {F,S}
    return length(MOI.get(b, MOI.ListOfConstraintIndices{F,S}()))
end
function MOI.delete(model::MOI.ModelLike, b::XCSP3ShortTableBridge)
    for constraint in b.coverage
        MOI.delete(model, constraint)
    end
    for cell in b.cells
        MOI.delete(model, cell)
    end
    for difference in b.differences
        MOI.delete(model, difference)
    end
    MOI.delete(model, b.selectors)
    return
end
