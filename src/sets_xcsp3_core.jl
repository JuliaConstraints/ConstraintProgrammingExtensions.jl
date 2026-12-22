"""A scalar argument referring to a 1-based position in the constrained MOI vector."""
struct XCSP3Position <: AbstractXCSP3Argument
    index::Int
    function XCSP3Position(index::Int)
        index > 0 || throw(ArgumentError("positions start at 1"))
        new(index)
    end
end

"""An array of 1-based positions; its shape is preserved when binding an assignment."""
struct XCSP3Positions{A <: AbstractArray{Int}} <: AbstractXCSP3Argument
    indices::A
    function XCSP3Positions(indices::A) where {A <: AbstractArray{Int}}
        Base.require_one_based_indexing(indices)
        all(>(0), indices) || throw(ArgumentError("positions start at 1"))
        storage = copy(indices)
        new{typeof(storage)}(storage)
    end
end

const XCSP3_OPERATORS = (:neg, :abs, :sqr, :add, :sub, :mul, :div, :mod, :pow,
    :min, :max, :dist, :lt, :le, :ge, :gt, :ne, :eq, :set, :in, :notin,
    :not, :and, :or, :xor, :iff, :imp, :if)

"""Typed XCSP3 expression tree. Leaves are constants or XCSP3Position references; never Julia eval."""
struct XCSP3Expression{A <: Tuple}
    operator::Symbol
    arguments::A
    function XCSP3Expression(operator::Symbol, arguments...)
        operator in XCSP3_OPERATORS || throw(ArgumentError("unsupported XCSP3 expression operator $operator"))
        n = length(arguments)
        valid = operator in (:neg, :abs, :sqr, :not) ? n == 1 :
            operator == :if ? n == 3 : operator == :set ? true :
            operator in (:add, :mul, :min, :max, :eq, :and, :or, :xor, :iff) ? n >= 2 : n == 2
        valid || throw(ArgumentError("invalid arity for $operator"))
        new{typeof(arguments)}(operator, arguments)
    end
end

"""Wildcard in an extension row or an unconstrained position of a posted instantiation."""
struct XCSP3Star end

# Julia infers Vector{Any} for literals such as [1, XCSP3Star()]. Keep
# numeric and wildcard rows distinguishable by type for MOI bridge selection.
const _XCSP3LiteralCell = Union{Real,XCSP3Star}
const _XCSP3LiteralRow = Union{Tuple{Vararg{_XCSP3LiteralCell}},AbstractVector{<:_XCSP3LiteralCell}}
function _literal_row(row)
    row isa AbstractVector || return row
    eltype(row) <: _XCSP3LiteralCell && return row
    _vec_all(x -> x isa Real, row) && return collect(Real, row)
    _vec_all(x -> x isa _XCSP3LiteralCell, row) && return collect(_XCSP3LiteralCell, row)
    return row
end

function _literal_rows(rows)
    rows isa Union{Tuple,AbstractVector} || return rows
    rows isa AbstractVector{<:_XCSP3LiteralRow} && return rows
    normalized = map(_literal_row, rows)
    if normalized isa AbstractVector && !(eltype(normalized) <: _XCSP3LiteralRow) &&
            _vec_all(row -> row isa _XCSP3LiteralRow, normalized)
        return collect(_XCSP3LiteralRow, normalized)
    end
    return normalized
end

Base.:(==)(a::XCSP3Position, b::XCSP3Position) = a.index == b.index
Base.:(==)(a::XCSP3Positions, b::XCSP3Positions) = a.indices == b.indices
Base.:(==)(a::XCSP3Expression, b::XCSP3Expression) = a.operator == b.operator && a.arguments == b.arguments
Base.:(==)(::XCSP3Star, ::XCSP3Star) = true
Base.copy(a::XCSP3Position) = a
Base.copy(a::XCSP3Positions) = XCSP3Positions(a.indices)

# New positional forms also support condition operands; implicit sequential
# XCSP3Variable operands remain available in the earlier dedicated carriers.
const _CORE_LOGICAL_KEYS = (
    and=(:children,), or=(:children,), not=(:children,), xor=(:children,),
    iff=(:children,), if_then=(:children,), if_then_else=(:children,),
)
const _CORE_KEYS = (;
    intension = (:expression,), extension = (:list, :tuples, :positive),
    regular = (:list, :transitions, :start, :final), mdd = (:list, :transitions, :start, :final),
    all_different = (:list, :lists, :matrix, :except), all_equal = (:list, :except),
    sum = (:list, :coefficients, :condition), count = (:list, :values, :condition),
    nvalues = (:list, :except, :condition),
    ordered = (:list, :lengths, :operator), lex = (:lists, :matrix, :operator),
    precedence = (:list, :values, :covered),
    minimum = (:list, :index, :rank, :start_index, :condition),
    maximum = (:list, :index, :rank, :start_index, :condition),
    minimum_arg = (:list, :rank, :start_index, :condition),
    maximum_arg = (:list, :rank, :start_index, :condition),
    element = (:list, :matrix, :index, :row_index, :column_index, :rank, :start_index,
        :row_start, :column_start, :condition, :value),
    channel = (:list, :second, :value, :start_index, :second_start),
    stretch = (:list, :values, :widths, :patterns),
    no_overlap = (:origins, :lengths, :dim, :zero_ignored),
    cumulative = (:origins, :lengths, :heights, :ends, :condition, :machines, :conditions, :start_index),
    bin_packing = (:list, :sizes, :condition, :conditions, :loads, :start_index, :occupied_only),
    knapsack = (:list, :weights, :profits, :weight_condition, :profit_condition),
    flow = (:list, :arcs, :balance, :capacities, :weights, :condition),
    sum_costs = (:list, :costs, :condition, :all_different, :distinct),
    balance = (:list, :values, :condition),
    spread = (:list, :total, :condition),
    deviation = (:list, :total, :condition),
    permutation = (:first_list, :second_list, :mapping, :start_index, :increasing),
    instantiation = (:list, :values),
    circuit = (:list, :size, :start_index),
    slide = (:lists, :offsets, :collects, :circular, :fixed, :template),
    seqbin = (:list, :fixed, :hard, :soft, :number),
    clause = (:list, :positive),
    _CORE_LOGICAL_KEYS...,
)

const _CORE_REQUIRED = (;
    intension = (:expression,), extension = (:list, :tuples),
    regular = (:list, :transitions, :start, :final), mdd = (:list, :transitions),
    all_different = (), all_equal = (:list,), ordered = (:list,), lex = (),
    sum = (:list, :condition), count = (:list, :values, :condition), nvalues = (:list, :condition),
    precedence = (:list,), minimum = (:list,), maximum = (:list,), element = (),
    minimum_arg = (:list, :condition), maximum_arg = (:list, :condition),
    channel = (:list,), stretch = (:list, :values, :widths),
    no_overlap = (:origins, :lengths), cumulative = (:origins, :lengths, :heights),
    bin_packing = (:list, :sizes), knapsack = (:list, :weights, :profits, :weight_condition, :profit_condition),
    flow = (:list, :arcs, :balance),
    sum_costs = (:list, :costs, :condition),
    balance = (:list, :condition), spread = (:list, :condition), deviation = (:list, :condition),
    permutation = (:first_list, :second_list),
    instantiation = (:list, :values), circuit = (:list,), slide = (:lists, :offsets, :collects, :template),
    seqbin = (:list, :hard, :soft, :number),
    clause = (:list, :positive),
    _CORE_LOGICAL_KEYS...,
)

function _core_signature(family, args)
    all(key -> haskey(args, key), getproperty(_CORE_REQUIRED, family)) ||
        throw(ArgumentError("missing required argument for $family"))
    if family in (:all_different, :lex)
        forms = family == :all_different ? (:list, :lists, :matrix) : (:lists, :matrix)
        count(key -> haskey(args, key), forms) == 1 ||
            throw(ArgumentError("provide lists or matrix, not both"))
    elseif family in (:minimum, :maximum)
        haskey(args, :index) || haskey(args, :condition) || throw(ArgumentError("extremum requires index or condition"))
    elseif family in (:minimum_arg, :maximum_arg)
        list = args.list
        variable_list = list isa XCSP3Positions{<:AbstractVector{Int}} && length(list.indices) >= 2
        operand_list = list isa AbstractVector && length(list) >= 2 && _vec_all(operand ->
            _core_exact_integer(operand) || operand isa Union{XCSP3Position,XCSP3Expression}, list)
        (variable_list || operand_list) && _core_exact_integer(get(args, :start_index, 0)) ||
            throw(ArgumentError("indexed extremum requires at least two scalar operands and an integer offset"))
        _core_integer_condition(args.condition) ||
            throw(ArgumentError("indexed extremum requires an integer index condition"))
    elseif family == :element
        count(key -> haskey(args, key), (:list, :matrix)) == 1 || throw(ArgumentError("element requires list or matrix"))
        count(key -> haskey(args, key), (:value, :condition)) == 1 || throw(ArgumentError("element requires value or condition"))
        if haskey(args, :matrix)
            haskey(args, :row_index) && haskey(args, :column_index) || throw(ArgumentError("matrix element indices"))
            haskey(args, :index) && throw(ArgumentError("matrix element uses row/column indices"))
        end
    elseif family == :channel
        haskey(args, :second) && haskey(args, :value) && throw(ArgumentError("channel forms cannot be combined"))
    elseif family == :bin_packing
        count(key -> haskey(args, key), (:loads, :condition, :conditions)) == 1 || throw(ArgumentError("bin packing requires one condition form"))
        get(args, :occupied_only, false) isa Bool ||
            throw(ArgumentError("bin packing occupied_only must be Boolean"))
    elseif family == :flow
        _core_flow_signature(args)
    elseif family == :permutation
        left, right = args.first_list, args.second_list
        left isa XCSP3Positions{<:AbstractVector{Int}} && right isa XCSP3Positions{<:AbstractVector{Int}} &&
            length(left.indices) == length(right.indices) >= 2 ||
            throw(ArgumentError("permutation requires two equally sized position lists"))
        start = get(args, :start_index, 0)
        _core_exact_integer(start) && get(args, :increasing, false) isa Bool ||
            throw(ArgumentError("invalid permutation offset or order"))
        if haskey(args, :mapping)
            mapping = args.mapping
            mapping isa XCSP3Positions{<:AbstractVector{Int}} && length(mapping.indices) == length(left.indices) ||
                throw(ArgumentError("permutation requires one mapping position per left position"))
        else
            iszero(start) || throw(ArgumentError("a permutation offset requires a mapping"))
        end
    elseif family in (:balance, :spread, :deviation)
        args.list isa XCSP3Positions{<:AbstractVector{Int}} && length(args.list.indices) >= 2 &&
            _core_integer_condition(args.condition) ||
            throw(ArgumentError("dispersion requires at least two positions and an integer condition"))
        if haskey(args, :values)
            allowed = args.values
            allowed isa AbstractVector && !isempty(allowed) && _vec_all(_core_exact_integer, allowed) ||
                throw(ArgumentError("balance values must be nonempty integer constants"))
        end
        if haskey(args, :total)
            args.total isa XCSP3Position ||
                throw(ArgumentError("dispersion total requires a variable position"))
        end
    elseif family == :sum_costs
        list, costs = args.list, args.costs
        list isa XCSP3Positions{<:AbstractVector{Int}} && length(list.indices) >= 2 &&
            costs isa AbstractVector && length(costs) == length(list.indices) &&
            _vec_all(row -> row isa AbstractDict && !isempty(row) && all(pair ->
                _core_exact_integer(first(pair)) && _core_exact_integer(last(pair)), row), costs) ||
            throw(ArgumentError("sumCosts requires an integer value-to-cost row for every position"))
        _core_integer_condition(args.condition) || throw(ArgumentError("sumCosts requires an integer cost condition"))
        restricted = get(args, :all_different, false)
        distinct = get(args, :distinct, false)
        restricted isa Bool && distinct isa Bool && !(restricted && distinct) ||
            throw(ArgumentError("sumCosts permits at most one Boolean list restriction or distinct-cost flag"))
        if distinct
            shared = Dict{Integer,Integer}()
            for row in costs, (value, cost) in row
                get!(shared, value, cost) == cost ||
                    throw(ArgumentError("distinct sumCosts requires the same cost for each value in every row"))
            end
        end
    elseif family == :cumulative
        if haskey(args, :condition)
            any(key -> haskey(args, key), (:machines, :conditions, :start_index)) &&
                throw(ArgumentError("cumulative requires exactly one resource form"))
        else
            haskey(args, :machines) && haskey(args, :conditions) &&
                args.conditions isa AbstractVector && !isempty(args.conditions) &&
                all(condition -> condition isa XCSP3Condition, args.conditions) ||
                throw(ArgumentError("indexed cumulative requires machines and machine conditions"))
            get(args, :start_index, 0) isa Integer ||
                throw(ArgumentError("cumulative machine start index must be an integer"))
        end
    elseif family == :slide
        args.template isa MOI.AbstractVectorSet || throw(ArgumentError("slide template must be an MOI vector set"))
        all(>(0), args.offsets) && all(>(0), args.collects) || throw(ArgumentError("positive offsets and collects required"))
        if haskey(args, :fixed) && !(args.fixed isa XCSP3Positions{<:AbstractVector{Int}})
            throw(ArgumentError("slide fixed operands must be an ordered vector of positions"))
        end
    elseif haskey(_CORE_LOGICAL_KEYS, family)
        children = args.children
        children isa AbstractVector || throw(ArgumentError("logical operands must be an ordered vector"))
        child_count = length(children)
        minimum = family === :not ? 1 : family === :if_then_else ? 3 : 2
        (family in (:not, :if_then, :if_then_else) ? child_count == minimum : child_count >= minimum) ||
            throw(ArgumentError("invalid number of XCSP3 logical operands"))
        all(children) do child
            child isa NamedTuple && keys(child) == (:list, :template) &&
                child.list isa XCSP3Positions{<:AbstractVector{Int}} &&
                child.template isa MOI.AbstractVectorSet &&
                MOI.dimension(child.template) == length(child.list.indices)
        end || throw(ArgumentError("logical operands require a positional list and matching child set"))
    elseif family == :clause
        args.list isa XCSP3Positions{<:AbstractVector{Int}} && !isempty(args.list.indices) ||
            throw(ArgumentError("clause requires a nonempty ordered list of literal positions"))
        args.positive isa AbstractVector && length(args.positive) == length(args.list.indices) &&
            all(value -> value isa Bool, args.positive) ||
            throw(ArgumentError("clause requires one Boolean polarity per literal"))
    elseif family == :seqbin
        args.list isa XCSP3Positions{<:AbstractVector{Int}} && length(args.list.indices) >= 2 ||
            throw(ArgumentError("seqbin requires an ordered list of at least two positions"))
        fixed = get(args, :fixed, XCSP3Positions(Int[]))
        fixed isa XCSP3Positions{<:AbstractVector{Int}} ||
            throw(ArgumentError("seqbin fixed operands must be an ordered vector of positions"))
        width = 2 + length(fixed.indices)
        all(template -> template isa MOI.AbstractVectorSet && MOI.dimension(template) == width,
            (args.hard, args.soft)) || throw(DimensionMismatch("seqbin template and window dimensions differ"))
        (args.number isa XCSP3Position || (args.number isa Integer && !(args.number isa Bool))) ||
            throw(ArgumentError("seqbin number must be an integer or position"))
    end
    return nothing
end

_core_exact_integer(x) = x isa Integer && !(x isa Bool)

function _core_integer_condition(condition)
    condition isa XCSP3Condition || return false
    operand = condition.operand
    return operand isa XCSP3Position ||
        (operand isa XCSP3Constant && _core_exact_integer(operand.value)) ||
        (operand isa XCSP3ValueSet && all(_core_exact_integer, operand.values)) ||
        (operand isa XCSP3Interval && _core_exact_integer(operand.lower) && _core_exact_integer(operand.upper))
end

function _core_flow_interval(bounds)
    bounds isa Tuple && length(bounds) == 2 || return false
    lower, upper = bounds
    return all(x -> isnothing(x) || _core_exact_integer(x), bounds) &&
        (isnothing(lower) || isnothing(upper) || lower <= upper)
end

function _core_flow_signature(args)
    list, arcs, balance = args.list, args.arcs, args.balance
    list isa XCSP3Positions{<:AbstractVector{Int}} && length(list.indices) >= 2 &&
        arcs isa AbstractVector && length(arcs) == length(list.indices) &&
        all(arc -> arc isa Tuple && length(arc) == 2 && all(_core_exact_integer, arc), arcs) ||
        throw(ArgumentError("flow requires an arc for each ordered position"))
    nodes = Set(node for arc in arcs for node in arc)
    length(nodes) >= 2 && balance isa AbstractVector && length(balance) == length(nodes) &&
        (_vec_all(_core_exact_integer, balance) || _vec_all(x -> x isa XCSP3Position, balance)) ||
        throw(ArgumentError("flow requires integer balances or positions for sorted node labels"))
    if haskey(args, :capacities)
        capacities = args.capacities
        capacities isa AbstractVector && length(capacities) == length(arcs) &&
            all(_core_flow_interval, capacities) || throw(ArgumentError("invalid flow capacities"))
    end
    haskey(args, :weights) == haskey(args, :condition) ||
        throw(ArgumentError("flow weights and cost condition must be supplied together"))
    if haskey(args, :weights)
        weights = args.weights
        weights isa AbstractVector && length(weights) == length(arcs) &&
            (_vec_all(_core_exact_integer, weights) || _vec_all(x -> x isa XCSP3Position, weights)) ||
            throw(ArgumentError("flow requires integer weights or positions for every arc"))
        condition = args.condition
        condition isa NamedTuple && keys(condition) == (:operator, :operand) &&
            condition.operator in _XCSP3_CONDITION_OPERATORS ||
            throw(ArgumentError("invalid flow cost condition"))
        operand = condition.operand
        valid = condition.operator in (:in, :notin) ?
            (_core_flow_interval(operand) || operand isa XCSP3ValueSet && all(_core_exact_integer, operand.values)) :
            (_core_exact_integer(operand) || operand isa XCSP3Position)
        valid || throw(ArgumentError("invalid flow cost operand"))
    end
    return nothing
end

function _validate_core_argument(value, dimension)
    _is_moi_index(value) && throw(ArgumentError("MOI indices belong in the constrained function"))
    if value isa XCSP3Position
        value.index <= dimension || throw(DimensionMismatch("position exceeds function dimension"))
    elseif value isa XCSP3Positions
        all(<=(dimension), value.indices) || throw(DimensionMismatch("position exceeds function dimension"))
    elseif value isa XCSP3Expression
        foreach(x -> _validate_core_argument(x, dimension), value.arguments)
    elseif value isa XCSP3Condition
        _validate_core_argument(value.operand, dimension)
    elseif value isa Union{XCSP3Constant, XCSP3Constants, XCSP3ValueSet}
        _validate_core_argument(value isa XCSP3Constant ? value.value : value.values, dimension)
    elseif value isa Union{XCSP3Variable, XCSP3Variables}
        throw(ArgumentError("use XCSP3Position(s) in general core carriers; sequential arguments are ambiguous here"))
    elseif value isa Union{AbstractArray, Tuple, NamedTuple, AbstractSet}
        foreach(x -> _validate_core_argument(x, dimension), value)
    elseif value isa Pair
        _validate_core_argument(first(value), dimension)
        _validate_core_argument(last(value), dimension)
    elseif value isa AbstractDict
        foreach(x -> _validate_core_argument(x, dimension), pairs(value))
    elseif value isa Function
        throw(ArgumentError("use typed XCSP3Expression trees, not opaque functions"))
    end
    return nothing
end

"""
    XCSP3Core{family}(dimension; arguments...)

Provisional core modelling carrier. Arguments use XCSP3Position(s) for decision
values, constants otherwise. Explicit positions permit repeated variable roles,
mixed constant/variable arrays and expression-valued lists. Arrays use Julia
column-major ordering. Index-valued variables use explicit `start_index` metadata
(default 1); an XML frontend must pass 0 when using XCSP3's default.

Named aliases include XCSP3Minimum, XCSP3Maximum, XCSP3Element, XCSP3NoOverlap,
XCSP3Cumulative, XCSP3Regular, XCSP3MDD, and the other remaining core families.
Constraint semantics and error functions do not belong to this carrier.
"""
struct XCSP3Core{K, A <: NamedTuple} <: MOI.AbstractVectorSet
    dimension::Int
    arguments::A
    function XCSP3Core{K}(dimension::Int; arguments...) where {K}
        haskey(_CORE_KEYS, K) || throw(ArgumentError("unknown core family $K"))
        dimension >= 0 || throw(ArgumentError("negative dimension"))
        all(key -> key in getproperty(_CORE_KEYS, K), keys(arguments)) ||
            throw(ArgumentError("unknown argument for $K"))
        args = (; arguments...)
        _core_signature(K, args)
        _validate_core_argument(args, dimension)
        if K === :extension
            get(args, :positive, true) isa Bool || throw(ArgumentError("extension polarity must be Boolean"))
            args = merge(args, (; tuples = _literal_rows(args.tuples)))
        elseif K === :instantiation
            args = merge(args, (; values = _literal_row(args.values)))
        end
        get(args, :rank, :any) in (:any, :first, :last) || throw(ArgumentError("invalid index rank"))
        get(args, :operator, :le) in (:lt, :le, :ge, :gt) || throw(ArgumentError("invalid ordering operator"))
        return new{K, typeof(args)}(dimension, deepcopy(args))
    end
end
MOI.dimension(set::XCSP3Core) = set.dimension
Base.copy(set::XCSP3Core{K}) where {K} = XCSP3Core{K}(set.dimension; deepcopy(set.arguments)...)
Base.:(==)(a::XCSP3Core{K}, b::XCSP3Core{K}) where {K} = a.dimension == b.dimension && a.arguments == b.arguments
Base.:(==)(::XCSP3Core, ::XCSP3Core) = false

for (name, family) in ((:XCSP3Intension, :intension), (:XCSP3Extension, :extension),
        (:XCSP3Regular, :regular), (:XCSP3MDD, :mdd), (:XCSP3AllDifferentLists, :all_different),
        (:XCSP3AllEqual, :all_equal), (:XCSP3Ordered, :ordered), (:XCSP3Lex, :lex),
        (:XCSP3Precedence, :precedence), (:XCSP3Minimum, :minimum), (:XCSP3Maximum, :maximum),
        (:XCSP3Element, :element), (:XCSP3Channel, :channel), (:XCSP3Stretch, :stretch),
        (:XCSP3NoOverlap, :no_overlap), (:XCSP3Cumulative, :cumulative),
        (:XCSP3BinPacking, :bin_packing), (:XCSP3Knapsack, :knapsack),
        (:XCSP3Instantiation, :instantiation), (:XCSP3Circuit, :circuit), (:XCSP3Slide, :slide),
        (:XCSP3Seqbin, :seqbin), (:XCSP3Clause, :clause))
    @eval const $name = XCSP3Core{$(QuoteNode(family))}
end
