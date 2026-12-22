struct AffineOperand{T<:Real}
    index::Int
end

const AffineRelation{T} = Union{MOI.EqualTo{T},MOI.LessThan{T},MOI.GreaterThan{T}}

struct AffineAtom{T<:Real}
    left::AffineOperand{T}
    right::AffineOperand{T}
    relation::AffineRelation{T}
end

abstract type AbstractAffineComposition{T<:Real} end

struct AffineComposition{T<:Real} <: AbstractAffineComposition{T}
    dimension::Int
    atoms::Vector{AffineAtom{T}}
end

@enum AffinePairing AdjacentPairs AnchoredPairs AllPairs

struct AffinePatternClause{T<:Real}
    pairing::AffinePairing
    relation::AffineRelation{T}
end

struct AffinePatternComposition{T<:Real} <: AbstractAffineComposition{T}
    clauses::Vector{AffinePatternClause{T}}
end

@enum AffineScalarSlot ScalarFirst ScalarLast
@enum AffineBlock FirstBlock SecondBlock
@enum AffineShift AddScalar SubtractScalar

struct AffineAlignedClause{T<:Real}
    scalar_slot::AffineScalarSlot
    shifted_block::AffineBlock
    operation::AffineShift
    relation::AffineRelation{T}
end

struct AffineAlignedComposition{T<:Real} <: AbstractAffineComposition{T}
    clauses::Vector{AffineAlignedClause{T}}
end

struct AffineAlignedAtom{T<:Real}
    left::AffineOperand{T}
    scalar::AffineOperand{T}
    right::AffineOperand{T}
    operation::AffineShift
    relation::AffineRelation{T}
end

_affine_relations(::Type{T}) where {T} =
    (MOI.EqualTo(zero(T)), MOI.LessThan(zero(T)), MOI.GreaterThan(zero(T)))

"""
    affine_compositions(MOI.VectorAffineFunction{T}, dimension; max_atoms = 2,
                        max_candidates = 100_000)

Enumerate conjunctions of scalar affine comparisons between distinct components
of a vector affine source function. The grammar uses only its coefficient type
and output dimension. Each unordered pair supplies equality and both orders of
weak inequality. The empty conjunction accepts every input. Candidates are
ordered by row count, with each subset of rows enumerated once.

Throws an `ArgumentError` if enumeration would exceed `max_candidates`.
"""
function affine_compositions(
    ::Type{MOI.VectorAffineFunction{T}}, dimension::Int;
    max_atoms::Int = 2, max_candidates::Int = 100_000,
) where {T<:Real}
    dimension >= 0 || throw(ArgumentError("dimension must be nonnegative"))
    max_atoms >= 0 || throw(ArgumentError("max_atoms must be nonnegative"))
    max_candidates >= 1 || throw(ArgumentError("max_candidates must be positive"))

    build(atoms) = AffineComposition(dimension, atoms)
    max_atoms == 0 && return [build(AffineAtom{T}[])]
    relations = _affine_relations(T)
    row_count = 3binomial(big(dimension), 2)
    row_count < max_candidates ||
        throw(ArgumentError("affine composition grammar exceeds max_candidates"))
    atoms = AffineAtom{T}[
        AffineAtom(AffineOperand{T}(left), AffineOperand{T}(right), relation)
        for left in 1:dimension for right in (left + 1):dimension for relation in relations
    ]
    return _affine_subsets(build, atoms, max_atoms, max_candidates)
end

"""
    affine_pattern_compositions(MOI.VectorAffineFunction{T}; max_clauses = 2,
                                max_candidates = 100_000)

Enumerate conjunctions whose clauses apply a scalar affine comparison to adjacent
pairs, pairs anchored at the first component, or all unordered pairs. Each pair
is ordered by increasing index. Pair indices are resolved from the source output
dimension at application, so a candidate can be reused at another arity.

Throws an `ArgumentError` if enumeration would exceed `max_candidates`.
"""
function affine_pattern_compositions(
    ::Type{MOI.VectorAffineFunction{T}}; max_clauses::Int = 2,
    max_candidates::Int = 100_000,
) where {T<:Real}
    max_clauses >= 0 || throw(ArgumentError("max_clauses must be nonnegative"))
    max_candidates >= 1 || throw(ArgumentError("max_candidates must be positive"))
    relations = _affine_relations(T)
    clauses = AffinePatternClause{T}[
        AffinePatternClause{T}(pairing, relation)
        for pairing in instances(AffinePairing) for relation in relations
    ]
    return _affine_subsets(AffinePatternComposition, clauses, max_clauses, max_candidates)
end

"""
    affine_aligned_compositions(MOI.VectorAffineFunction{T}; max_clauses = 1,
                                max_candidates = 100_000)

Enumerate conjunctions on an output of length `2n + 1` for `n ≥ 1`. Each
clause chooses the first or last component as a scalar and treats the
remaining components as two consecutive blocks of length `n`. The clause
adds or subtracts the scalar from a chosen block and compares the resulting
coordinates to their counterparts in the other block.

The same clauses apply to any supported output length. Throws an
`ArgumentError` if enumeration would exceed `max_candidates`.
"""
function affine_aligned_compositions(
    ::Type{MOI.VectorAffineFunction{T}}; max_clauses::Int = 1,
    max_candidates::Int = 100_000,
) where {T<:Real}
    max_clauses >= 0 || throw(ArgumentError("max_clauses must be nonnegative"))
    max_candidates >= 1 || throw(ArgumentError("max_candidates must be positive"))
    relations = _affine_relations(T)
    clauses = AffineAlignedClause{T}[
        AffineAlignedClause{T}(scalar_slot, shifted_block, operation, relation)
        for scalar_slot in instances(AffineScalarSlot)
        for shifted_block in instances(AffineBlock)
        for operation in instances(AffineShift)
        for relation in relations
    ]
    return _affine_subsets(AffineAlignedComposition, clauses, max_clauses, max_candidates)
end

function _affine_subsets(build, items::Vector{I}, max_size, max_candidates) where {I}
    candidates = [build(I[])]
    for size in 1:min(max_size, length(items))
        length(candidates) + binomial(big(length(items)), size) <= max_candidates ||
            throw(ArgumentError("affine composition grammar exceeds max_candidates"))
        indices = collect(1:size)
        while true
            push!(candidates, build(items[indices]))
            pivot = findlast(i -> indices[i] < length(items) - size + i, 1:size)
            isnothing(pivot) && break
            indices[pivot] += 1
            for i in (pivot + 1):size
                indices[i] = indices[i - 1] + 1
            end
        end
    end
    return candidates
end

_affine_accepts(left, right, ::MOI.EqualTo) = left == right
_affine_accepts(left, right, ::MOI.LessThan) = left <= right
_affine_accepts(left, right, ::MOI.GreaterThan) = left >= right

function _affine_atoms(candidate::AffineComposition, dimension)
    dimension == candidate.dimension ||
        throw(DimensionMismatch("source output dimension does not match the candidate"))
    return candidate.atoms
end

function _affine_atoms(candidate::AffinePatternComposition, dimension)
    return Iterators.flatten(_affine_atoms(clause, dimension) for clause in candidate.clauses)
end

function _affine_atoms(clause::AffinePatternClause{T}, dimension) where {T}
    pairs = if clause.pairing === AdjacentPairs
        ((left, left + 1) for left in 1:(dimension - 1))
    elseif clause.pairing === AnchoredPairs
        ((1, right) for right in 2:dimension)
    else
        ((left, right) for left in 1:(dimension - 1) for right in (left + 1):dimension)
    end
    return (
        AffineAtom(AffineOperand{T}(left), AffineOperand{T}(right), clause.relation)
        for (left, right) in pairs
    )
end

function _affine_atoms(candidate::AffineAlignedComposition, dimension)
    dimension >= 3 && isodd(dimension) ||
        throw(DimensionMismatch("aligned blocks require an odd output dimension of at least three"))
    return Iterators.flatten(_affine_atoms(clause, dimension) for clause in candidate.clauses)
end

function _affine_atoms(clause::AffineAlignedClause{T}, dimension) where {T}
    width = (dimension - 1) ÷ 2
    scalar_index, first_offset = clause.scalar_slot === ScalarFirst ? (1, 1) : (dimension, 0)
    second_offset = first_offset + width
    left_offset, right_offset = clause.shifted_block === FirstBlock ?
        (first_offset, second_offset) : (second_offset, first_offset)
    scalar = AffineOperand{T}(scalar_index)
    return (
        AffineAlignedAtom(
            AffineOperand{T}(left_offset + i), scalar, AffineOperand{T}(right_offset + i),
            clause.operation, clause.relation,
        )
        for i in 1:width
    )
end

_affine_sides(atom::AffineAtom, output) = (output[atom.left.index], output[atom.right.index])

function _affine_sides(atom::AffineAlignedAtom, output)
    left, scalar, right = output[atom.left.index], output[atom.scalar.index], output[atom.right.index]
    shifted = atom.operation === AddScalar ? left + scalar : left - scalar
    return shifted, right
end

"""
    accepts_composition(candidate, witness::AbstractVector)

Evaluate the conjunction at a witness giving the source function's output.
"""
function accepts_composition(candidate::AbstractAffineComposition, witness::AbstractVector)
    Base.require_one_based_indexing(witness)
    return all(_affine_atoms(candidate, length(witness))) do atom
        left, right = _affine_sides(atom, witness)
        return _affine_accepts(left, right, atom.relation)
    end
end

"""
    composition_constraints(candidate, source)

Return the normalized MOI scalar affine function and set pairs for a candidate
conjunction applied to a vector affine function or a vector of variables.
"""
function composition_constraints(candidate::AbstractAffineComposition{T},
    source::MOI.VectorAffineFunction{T},
) where {T}
    atoms = _affine_atoms(candidate, MOI.output_dimension(source))
    scalars = MOIU.scalarize(source)
    constraints = Tuple{MOI.ScalarAffineFunction{T},AffineRelation{T}}[]
    for atom in atoms
        left, right = _affine_sides(atom, scalars)
        push!(constraints, MOIU.normalize_constant(left - right, atom.relation))
    end
    return constraints
end

function composition_constraints(candidate::AbstractAffineComposition{T}, source::MOI.VectorOfVariables) where {T}
    return composition_constraints(candidate, MOI.VectorAffineFunction{T}(source))
end
