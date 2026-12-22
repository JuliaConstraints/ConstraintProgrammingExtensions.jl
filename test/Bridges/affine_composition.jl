@testset "Affine comparison compositions" begin
    dimension = 3
    signature = MOI.VectorAffineFunction{Int}
    candidates = COIB.affine_compositions(signature, dimension)
    @test length(candidates) == 1 + 9 + binomial(9, 2)
    @test isempty(first(candidates).atoms)
    @test_throws ArgumentError COIB.affine_compositions(signature, dimension; max_candidates = 45)
    @test_throws DimensionMismatch COIB.accepts_composition(first(candidates), [0, 0])

    witnesses = [collect(row) for row in Iterators.product(-2:2, -2:2, -2:2)]
    concept(row) = row[3] == row[1] && row[2] >= row[3]
    equivalent(candidate) = all(row -> COIB.accepts_composition(candidate, row) == concept(row), witnesses)
    candidate = first(filter(equivalent, candidates))
    @test length(candidate.atoms) == 2
    @test any(atom -> atom.relation isa MOI.EqualTo{Int}, candidate.atoms)

    model = MOIU.Model{Int}()
    variables = MOI.add_variables(model, dimension)
    source = signature(MOI.VectorOfVariables(variables))
    source.constants .= [1, -2, 0]
    lowered = COIB.composition_constraints(candidate, source)
    @test length(lowered) == 2
    @test all(iszero(func.constant) for (func, _) in lowered)
    for (func, set) in lowered
        MOI.add_constraint(model, func, set)
    end
    for witness in witnesses
        lookup(variable) = witness[variable.value] - source.constants[variable.value]
        lowered_accepts = all(lowered) do (func, set)
            value = MOIU.eval_variables(lookup, func)
            if set isa MOI.EqualTo{Int}
                return value == set.value
            elseif set isa MOI.LessThan{Int}
                return value <= set.upper
            end
            return value >= set.lower
        end
        @test lowered_accepts == concept(witness)
    end
end

@testset "Affine comparison patterns at a held-out arity" begin
    signature = MOI.VectorAffineFunction{Int}
    candidates = COIB.affine_pattern_compositions(signature)
    @test length(candidates) == 1 + 9 + binomial(9, 2)
    @test_throws ArgumentError COIB.affine_pattern_compositions(signature; max_candidates = 45)

    concept(row) = all(value -> value <= first(row), Iterators.drop(row, 1))
    training = [collect(row) for row in Iterators.product(-1:1, -1:1, -1:1)]
    candidate = first(filter(candidates) do rule
        all(row -> COIB.accepts_composition(rule, row) == concept(row), training)
    end)
    clause = only(candidate.clauses)
    @test clause.pairing === COIB.AnchoredPairs
    @test clause.relation isa MOI.GreaterThan{Int}

    dimension = 5
    model = MOIU.Model{Int}()
    variables = MOI.add_variables(model, dimension)
    source = signature(MOI.VectorOfVariables(variables))
    source.constants .= [1, -2, 0, 3, -1]
    lowered = COIB.composition_constraints(candidate, source)
    @test length(lowered) == dimension - 1
    @test all(iszero(func.constant) for (func, _) in lowered)
    for (func, set) in lowered
        MOI.add_constraint(model, func, set)
    end
    heldout = Iterators.product(ntuple(_ -> -1:1, dimension)...)
    for row in heldout
        witness = collect(row)
        lookup(variable) = witness[variable.value] - source.constants[variable.value]
        lowered_accepts = all(lowered) do (func, set)
            return MOIU.eval_variables(lookup, func) >= set.lower
        end
        @test COIB.accepts_composition(candidate, witness) == lowered_accepts == concept(witness)
    end
end

@testset "Aligned affine blocks with a scalar" begin
    signature = MOI.VectorAffineFunction{Int}
    candidates = COIB.affine_aligned_compositions(signature)
    @test length(candidates) == 25
    @test_throws ArgumentError COIB.affine_aligned_compositions(signature; max_candidates = 24)
    @test_throws DimensionMismatch COIB.accepts_composition(first(candidates), [0, 0])

    function concept(row)
        width = (length(row) - 1) ÷ 2
        return all(i -> row[i] + row[end] >= row[width + i], 1:width)
    end
    training = [collect(row) for row in Iterators.product(ntuple(_ -> -1:1, 5)...)]
    candidate = first(filter(candidates) do rule
        all(row -> COIB.accepts_composition(rule, row) == concept(row), training)
    end)
    clause = only(candidate.clauses)
    @test clause.scalar_slot === COIB.ScalarLast
    @test clause.shifted_block === COIB.FirstBlock
    @test clause.operation === COIB.AddScalar
    @test clause.relation isa MOI.GreaterThan{Int}

    dimension = 7
    model = MOIU.Model{Int}()
    variables = reverse(MOI.add_variables(model, dimension + 2)[2:(dimension + 1)])
    source = signature(MOI.VectorOfVariables(variables))
    source.constants .= [1, -2, 0, 3, -1, 2, -3]
    lowered = COIB.composition_constraints(candidate, source)
    @test length(lowered) == 3
    @test all(iszero(func.constant) for (func, _) in lowered)
    @test_throws DimensionMismatch COIB.composition_constraints(candidate, MOI.VectorOfVariables(variables[1:4]))
    for (func, set) in lowered
        MOI.add_constraint(model, func, set)
    end
    positions = Dict(variable => i for (i, variable) in enumerate(variables))
    heldout = Iterators.product(ntuple(_ -> -1:1, dimension)...)
    for row in heldout
        witness = collect(row)
        lookup(variable) = witness[positions[variable]] - source.constants[positions[variable]]
        lowered_accepts = all(lowered) do (func, set)
            return MOIU.eval_variables(lookup, func) >= set.lower
        end
        @test COIB.accepts_composition(candidate, witness) == lowered_accepts == concept(witness)
    end
end
