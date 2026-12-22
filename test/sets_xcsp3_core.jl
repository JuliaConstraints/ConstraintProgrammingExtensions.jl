@testset "XCSP3 structural argument contract" begin
    P, V, E, C = CP.XCSP3Position, CP.XCSP3Positions, CP.XCSP3Expression, CP.XCSP3Condition
    for indices in ([1,2], reshape(1:4,2,2))
        original = copy(indices)
        descriptor = V(indices)
        @test size(descriptor.indices) == size(indices)
        @test descriptor == copy(descriptor)
        indices isa Array && (indices[1] = 9)
        @test descriptor.indices == original
    end
    @test_throws ArgumentError P(0)
    @test_throws ArgumentError V([0,1])
    @test_throws ArgumentError E(:abs,1,2)
    @test_throws ArgumentError E(:eval,1)
    @test_throws ArgumentError CP.XCSP3Core{:unknown}(1)
    @test_throws ArgumentError CP.XCSP3Element(1; list = V([1]), value = 1, condition = C(:eq,1))
    @test_throws DimensionMismatch CP.XCSP3Minimum(1; list = V([1]), condition = C(:eq,P(2)))
    for nested in ([MOI.VariableIndex(1)], (; hidden = [MOI.VariableIndex(1)]), Dict(:bad => MOI.VariableIndex(1)))
        @test_throws ArgumentError CP.XCSP3Intension(1; expression = nested)
    end
    set = CP.XCSP3Intension(1; expression = E(:gt,P(1),2))
    @test MOI.dimension(set) == 1
    @test copy(set) == set
    @test CP.semantic_id(set) == :intension
    @test CP.semantic_variant(set) == :xcsp3
end
@testset "XCSP3 positional instantiation bridge preserves repeated variable roles" begin
    backend = MOIU.Model{Float64}()
    model = MOIB.LazyBridgeOptimizer(backend)
    COIB.add_all_set_bridges(model, Float64)
    x, y = MOI.add_variables(model, 2)
    targets = CP.XCSP3Instantiation(2; list=CP.XCSP3Positions([2, 1, 2]), values=[3, 5, 4])
    index = MOI.add_constraint(model, MOI.VectorOfVariables([x, y]), targets)
    F, S = MOI.ScalarAffineFunction{Float64}, MOI.EqualTo{Float64}
    constraints = MOI.get(backend, MOI.ListOfConstraintIndices{F,S}())
    @test length(constraints) == 3
    @test [only(MOI.get(backend, MOI.ConstraintFunction(), ci).terms).variable for ci in constraints] == [y, x, y]
    @test [MOI.get(backend, MOI.ConstraintSet(), ci).value for ci in constraints] == [3, 5, 4]
    MOI.delete(model, index)
    @test isempty(MOI.get(backend, MOI.ListOfConstraintIndices{F,S}()))

    affine = MOIU.vectorize([F([MOI.ScalarAffineTerm(2.0, x)], 1.0), F([MOI.ScalarAffineTerm(1.0, y)], 0.0)])
    fixed = CP.XCSP3Instantiation(2; list=CP.XCSP3Positions([1]), values=(7,))
    MOI.add_constraint(model, affine, fixed)
    ci = only(MOI.get(backend, MOI.ListOfConstraintIndices{F,S}()))
    @test MOI.get(backend, MOI.ConstraintSet(), ci) == MOI.EqualTo(6.0)
    @test MOI.get(backend, MOI.ConstraintFunction(), ci).terms == [MOI.ScalarAffineTerm(2.0, x)]

    malformed = CP.XCSP3Instantiation(2; list=CP.XCSP3Positions([1, 2]), values=[8])
    @test_throws DimensionMismatch MOI.add_constraint(model, MOI.VectorOfVariables([x, y]), malformed)
    inexact = CP.XCSP3Instantiation(2; list=CP.XCSP3Positions([1, 2]), values=[1, 2^53 + 1])
    @test_throws ArgumentError MOI.add_constraint(model, MOI.VectorOfVariables([x, y]), inexact)
    shifted = MOIU.vectorize([F([MOI.ScalarAffineTerm(1.0, x)], -2.0^53)])
    unit_target = CP.XCSP3Instantiation(1; list=CP.XCSP3Positions([1]), values=[1])
    @test_throws ArgumentError MOI.add_constraint(model, shifted, unit_target)
    @test MOI.get(backend, MOI.NumberOfConstraints{F,S}()) == 1
end
@testset "XCSP3 positional comparisons project lists and matrix axes" begin
    backend = MOIU.UniversalFallback(MOIU.Model{Float64}())
    equal = MOIB.Constraint.SingleBridgeOptimizer{COIB.XCSP3AllEqualBridge{Float64}}(backend)
    vars = MOI.add_variables(equal, 5)
    list = CP.XCSP3Positions([3, 1, 3])
    index = MOI.add_constraint(equal, MOI.VectorOfVariables(vars), CP.XCSP3AllEqual(5; list))
    F = MOI.VectorOfVariables
    projected = only(MOI.get(backend, MOI.ListOfConstraintIndices{F,CP.AllEqual}()))
    @test MOI.get(backend, MOI.ConstraintFunction(), projected).variables == vars[[3, 1, 3]]
    @test MOI.get(backend, MOI.ConstraintSet(), projected) == CP.AllEqual(3)
    MOI.delete(equal, index)
    @test !MOI.is_valid(backend, projected)

    different = MOIB.Constraint.SingleBridgeOptimizer{COIB.XCSP3AllDifferentBridge{Float64}}(backend)
    A = MOI.VectorAffineFunction{Float64}
    affine = A(MOI.VectorOfVariables(vars))
    matrix = CP.XCSP3Positions([3 2 4; 1 4 5])
    index = MOI.add_constraint(different, affine, CP.XCSP3AllDifferentLists(5; matrix))
    projected_matrix = MOI.get(backend, MOI.ListOfConstraintIndices{A,MOI.AllDifferent}())
    @test length(projected_matrix) == 5
    @test [MOI.get(backend, MOI.ConstraintSet(), ci).dimension for ci in projected_matrix] == [3, 3, 2, 2, 2]
    @test [[term.scalar_term.variable for term in MOI.get(backend, MOI.ConstraintFunction(), ci).terms]
        for ci in projected_matrix] == [vars[p] for p in ([3, 2, 4], [1, 4, 5], [3, 1], [2, 4], [4, 5])]
    MOI.delete(different, index)
    @test isempty(MOI.get(backend, MOI.ListOfConstraintIndices{A,MOI.AllDifferent}()))

    exception = CP.XCSP3AllDifferentLists(5; list, except=[0])
    @test !MOI.supports_constraint(COIB.XCSP3AllDifferentBridge{Float64}, F, typeof(exception))
end
@testset "XCSP3 slide lowers to positional template windows" begin
    backend = MOIU.UniversalFallback(MOIU.Model{Float64}())
    model = MOIB.Constraint.SingleBridgeOptimizer{COIB.XCSP3SlideBridge{Float64}}(backend)
    vars = MOI.add_variables(model, 6)
    f = MOI.VectorOfVariables(vars)
    template = CP.AllEqual(3)
    lists = (CP.XCSP3Positions([1, 2, 3, 4]), CP.XCSP3Positions([5, 6]))
    slide = CP.XCSP3Slide(6; lists, offsets=(2, 1), collects=(2, 1), template)
    index = MOI.add_constraint(model, f, slide)
    children() = MOI.get(backend, MOI.ListOfConstraintIndices{MOI.VectorOfVariables,CP.AllEqual}())
    windows() = [MOI.get(backend, MOI.ConstraintFunction(), ci).variables for ci in children()]
    @test windows() == [vars[[1, 2, 5]], vars[[3, 4, 6]]]
    @test all(ci -> MOI.get(backend, MOI.ConstraintSet(), ci) == template, children())
    MOI.delete(model, index)
    @test isempty(children())

    circular = CP.XCSP3Slide(6; lists, offsets=(3, typemax(Int)),
        collects=(2, 1), circular=true, template)
    circular_index = MOI.add_constraint(model, f, circular)
    @test windows() == [vars[[1, 2, 5]], vars[[4, 1, 6]]]

    too_short = CP.XCSP3Slide(6; lists, offsets=(1, 1), collects=(2, 1), template)
    @test_throws DimensionMismatch MOI.add_constraint(model, f, too_short)
    wrong_arity = CP.XCSP3Slide(6; lists, offsets=(2, 1), collects=(1, 1), template)
    @test_throws DimensionMismatch MOI.add_constraint(model, f, wrong_arity)
    @test length(children()) == 2
    MOI.delete(model, circular_index)
    fixed = CP.XCSP3Positions([6])
    pinned = CP.XCSP3Slide(6; lists=(first(lists),), offsets=(2,), collects=(2,), fixed, template)
    index = MOI.add_constraint(model, f, pinned)
    @test windows() == [vars[[1, 2, 6]], vars[[3, 4, 6]]]
    MOI.delete(model, index)
    @test isempty(children())
end
@testset "XCSP3 cardinality lowers fixed values to counts and optional domains" begin
    backend = MOIU.UniversalFallback(MOIU.Model{Float64}())
    model = MOIB.Constraint.SingleBridgeOptimizer{COIB.XCSP3CardinalityBridge{Float64}}(backend)
    vars = MOI.add_variables(model, 4)
    F, G = MOI.VectorAffineFunction{Float64}, MOI.ScalarAffineFunction{Float64}
    Count, Domain = CP.Count{MOI.EqualTo{Float64}}, CP.Domain{Float64}
    counts() = MOI.get(backend, MOI.ListOfConstraintIndices{F,Count}())
    domains() = MOI.get(backend, MOI.ListOfConstraintIndices{G,Domain}())
    values = CP.XCSP3Constants([3, 5])
    fixed = CP.XCSP3Cardinality(2; values, occurs=CP.XCSP3Constants([1, 0]))
    index = MOI.add_constraint(model, MOI.VectorOfVariables(vars[1:2]), fixed)
    @test [MOI.get(backend, MOI.ConstraintSet(), c).set.value for c in counts()] == [3, 5]
    @test [MOI.get(backend, MOI.ConstraintFunction(), c).constants for c in counts()] == [[1, 0, 0], [0, 0, 0]]
    @test isempty(domains())
    MOI.delete(model, index)
    @test isempty(counts())

    closed = CP.XCSP3Cardinality(2; values, occurs=CP.XCSP3Variables(2), closed=true)
    index = MOI.add_constraint(model, F(MOI.VectorOfVariables(vars)), closed)
    @test [[term.scalar_term.variable for term in MOI.get(backend, MOI.ConstraintFunction(), c).terms]
        for c in counts()] == [vars[[3, 1, 2]], vars[[4, 1, 2]]]
    @test [MOI.get(backend, MOI.ConstraintSet(), c).values for c in domains()] ==
        [Set([3.0, 5.0]), Set([3.0, 5.0])]
    MOI.delete(model, index)
    @test isempty(counts()) && isempty(domains())

    inexact = CP.XCSP3Cardinality(2; values=CP.XCSP3Constants([3, 2^53 + 1]), occurs=CP.XCSP3Constants([1, 0]))
    @test_throws ArgumentError MOI.add_constraint(model, MOI.VectorOfVariables(vars[1:2]), inexact)
    @test isempty(counts()) && isempty(domains())
    ranges = CP.XCSP3Cardinality(2; values, occurs=CP.XCSP3Constants(Any[0:1, 2:2]))
    @test MOI.supports_constraint(COIB.XCSP3CardinalityBridge{Float64}, F, typeof(ranges))
    index = MOI.add_constraint(model, MOI.VectorOfVariables(vars[1:2]), ranges)
    B = MOI.Interval{Float64}
    bound = only(MOI.get(backend, MOI.ListOfConstraintIndices{MOI.VariableIndex,B}()))
    auxiliary = MOI.get(backend, MOI.ConstraintFunction(), bound)
    @test MOI.get(backend, MOI.ConstraintSet(), bound) == MOI.Interval(0.0, 1.0)
    @test [term.scalar_term.variable for term in MOI.get(backend, MOI.ConstraintFunction(), first(counts())).terms] ==
        [auxiliary, vars[1], vars[2]]
    @test MOI.get(backend, MOI.ConstraintFunction(), last(counts())).constants == [2.0, 0.0, 0.0]
    MOI.delete(model, index)
    @test !MOI.is_valid(backend, auxiliary) && !MOI.is_valid(backend, bound)
    @test isempty(counts()) && isempty(domains())
    inexact_range = (2^53 + 1):(2^53 + 2)
    malformed = CP.XCSP3Cardinality(2; values, occurs=CP.XCSP3Constants([0:1, inexact_range]))
    @test_throws ArgumentError MOI.add_constraint(model, MOI.VectorOfVariables(vars[1:2]), malformed)
    @test MOI.get(backend, MOI.NumberOfVariables()) == 4 && isempty(counts())
end
@testset "XCSP3 distribute repacks variable counts and preserves distinctness" begin
    backend = MOIU.UniversalFallback(MOIU.Model{Float64}())
    model = MOIB.Constraint.SingleBridgeOptimizer{COIB.XCSP3DistributeBridge{Float64}}(backend)
    vars = MOI.add_variables(model, 6)
    F, G = MOI.VectorOfVariables, MOI.ScalarAffineFunction{Float64}
    GCC = CP.GlobalCardinality{CP.VARIABLE_COUNTED_VALUES,CP.OPEN_COUNTED_VALUES,Float64}
    equalities() = MOI.get(backend, MOI.ListOfConstraintIndices{G,MOI.EqualTo{Float64}}())
    for closed in (false, true)
        input = vcat(vars[1:5], vars[5])
        set = CP.XCSP3Cardinality(2; values=CP.XCSP3Variables(2),
            occurs=CP.XCSP3Variables(2), closed)
        index = MOI.add_constraint(model, F(input), set)
        counts = only(MOI.get(backend, MOI.ListOfConstraintIndices{F,GCC}()))
        distinct = only(MOI.get(backend, MOI.ListOfConstraintIndices{F,MOI.AllDifferent}()))
        @test MOI.get(backend, MOI.ConstraintFunction(), counts).variables == input[[1, 2, 5, 6, 3, 4]]
        @test MOI.get(backend, MOI.ConstraintFunction(), distinct).variables == input[3:4]
        @test MOI.get(backend, MOI.ConstraintSet(), distinct) == MOI.AllDifferent(2)
        if closed
            closure = only(equalities())
            @test MOI.get(backend, MOI.ConstraintSet(), closure) == MOI.EqualTo(2.0)
            terms = MOI.get(backend, MOI.ConstraintFunction(), closure).terms
            @test all(term -> term.variable == vars[5], terms) && sum(term -> term.coefficient, terms) == 2.0
        else
            @test isempty(equalities())
        end
        MOI.delete(model, index)
        @test !MOI.is_valid(backend, counts) && !MOI.is_valid(backend, distinct) && isempty(equalities())
    end
end
@testset "XCSP3 constant supports lower to exact MOI tables" begin
    backend = MOIU.UniversalFallback(MOIU.Model{Float64}())
    model = MOIB.Constraint.SingleBridgeOptimizer{COIB.XCSP3TableBridge{Float64}}(backend)
    vars = MOI.add_variables(model, 3)
    F, A, S = MOI.VectorOfVariables, MOI.VectorAffineFunction{Float64}, MOI.Table{Float64}
    list = CP.XCSP3Positions([3, 1, 3])
    tuples = [(4, -1, 4), (7, 2, 8)]
    set = CP.XCSP3Extension(3; list, tuples)
    index = MOI.add_constraint(model, F(vars), set)
    child = only(MOI.get(backend, MOI.ListOfConstraintIndices{F,S}()))
    @test MOI.get(backend, MOI.ConstraintFunction(), child).variables == vars[[3, 1]]
    @test MOI.get(backend, MOI.ConstraintSet(), child).table == [4.0 -1.0]
    MOI.delete(model, index)
    @test !MOI.is_valid(backend, child)

    empty_supports = CP.XCSP3Extension(3; list, tuples=Tuple{Int,Int,Int}[])
    index = MOI.add_constraint(model, A(F(vars)), empty_supports)
    child = only(MOI.get(backend, MOI.ListOfConstraintIndices{A,S}()))
    @test size(MOI.get(backend, MOI.ConstraintSet(), child).table) == (0, 2)
    MOI.delete(model, index)
    inexact = CP.XCSP3Extension(3; list, tuples=[(1, 2, 2^53 + 1)])
    malformed = CP.XCSP3Extension(3; list, tuples=[(1, 2)])
    @test_throws ArgumentError MOI.add_constraint(model, F(vars), inexact)
    @test_throws DimensionMismatch MOI.add_constraint(model, F(vars), malformed)
    @test isempty(MOI.get(backend, MOI.ListOfConstraintIndices{F,S}()))
    negative = CP.XCSP3Extension(3; list, tuples, positive=false)
    wildcard = CP.XCSP3Extension(3; list, tuples=[(1, CP.XCSP3Star(), 1)])
    @test !MOI.supports_constraint(COIB.XCSP3TableBridge{Float64}, F, typeof(negative))
    @test !MOI.supports_constraint(COIB.XCSP3TableBridge{Float64}, F, typeof(wildcard))
end

@testset "XCSP3 affine windows compose and delete through the scalar AllEqual bridge" begin
    backend = MOIU.Model{Float64}()
    model = MOIB.LazyBridgeOptimizer(backend)
    COIB.add_all_set_bridges(model, Float64)
    x, y, z = MOI.add_variables(model, 3)
    F, S = MOI.ScalarAffineFunction{Float64}, MOI.EqualTo{Float64}
    affines = [F([MOI.ScalarAffineTerm(1.0, variable)], offset)
        for (variable, offset) in zip((x, y, z), (1.0, 3.0, -2.0))]
    template = CP.XCSP3AllEqual(2; list=CP.XCSP3Positions([1, 2]))
    slide = CP.XCSP3Slide(3; lists=(CP.XCSP3Positions([1, 2, 3]),),
        offsets=(1,), collects=(2,), template)
    index = MOI.add_constraint(model, MOIU.vectorize(affines), slide)
    equalities() = MOI.get(backend, MOI.ListOfConstraintIndices{F,S}())
    @test [MOI.get(backend, MOI.ConstraintSet(), c).value for c in equalities()] == [2.0, -5.0]
    @test all(c -> iszero(MOI.get(backend, MOI.ConstraintFunction(), c).constant), equalities())
    MOI.delete(model, index)
    @test isempty(equalities()) && MOI.get(backend, MOI.NumberOfVariables()) == 3
end

@testset "XCSP3 short supports select one row without expanding domains" begin
    backend = MOIU.UniversalFallback(MOIU.Model{Float64}())
    model = MOIB.Constraint.SingleBridgeOptimizer{COIB.XCSP3ShortTableBridge{Float64}}(backend)
    vars = MOI.add_variables(model, 2)
    list = CP.XCSP3Positions([2, 1, 2])
    star = CP.XCSP3Star()
    tuples = ((1, star, 2), (star, 3, 4))
    set = CP.XCSP3Extension(2; list, tuples)
    f = MOI.VectorAffineFunction{Float64}(MOI.VectorOfVariables(vars))
    f.constants[2] = 5.0
    index = MOI.add_constraint(model, f, set)
    indicator = MOI.Indicator{MOI.ACTIVATE_ON_ONE,MOI.EqualTo{Float64}}
    cells() = MOI.get(backend,
        MOI.ListOfConstraintIndices{MOI.VectorAffineFunction{Float64},indicator}())
    children = cells()
    @test length(children) == 2
    @test MOI.get(backend, MOI.NumberOfVariables()) == 3
    @test [MOI.get(backend, MOI.ConstraintSet(), c).set.value for c in children] == [3, 4]
    pairs = [MOI.get(backend, MOI.ConstraintFunction(), c) for c in children]
    @test [pair.constants[2] for pair in pairs] == [0, 5]
    @test [only(filter(term -> term.output_index == 2, pair.terms)).scalar_term.variable
        for pair in pairs] == vars[[1, 2]]
    MOI.delete(model, index)
    @test isempty(cells())
    @test MOI.get(backend, MOI.NumberOfVariables()) == 2

    for rows in ([(star, star, star)], Tuple{CP.XCSP3Star,Int,Int}[])
        index = MOI.add_constraint(model, f, CP.XCSP3Extension(2; list, tuples=rows))
        coverage = only(MOI.get(backend,
            MOI.ListOfConstraintIndices{MOI.ScalarAffineFunction{Float64},MOI.EqualTo{Float64}}()))
        @test length(MOI.get(backend, MOI.ConstraintFunction(), coverage).terms) == length(rows)
        @test MOI.get(backend, MOI.ConstraintSet(), coverage).value == 1
        @test isempty(cells())
        MOI.delete(model, index)
    end
    inexact = CP.XCSP3Extension(2; list, tuples=[(star, 1, 2^53 + 1)])
    @test_throws ArgumentError MOI.add_constraint(model, f, inexact)
    @test MOI.get(backend, MOI.NumberOfVariables()) == 2
end

@testset "XCSP3 conflicts exclude exactly the declared affine patterns" begin
    backend = MOIU.UniversalFallback(MOIU.Model{Float64}())
    model = MOIB.Constraint.SingleBridgeOptimizer{COIB.XCSP3ShortTableBridge{Float64}}(backend)
    x, y = MOI.add_variables(model, 2)
    f = MOI.VectorAffineFunction{Float64}(MOI.VectorOfVariables([x, y]))
    f.constants[1] = 0.5
    list, star = CP.XCSP3Positions([1, 2, 1]), CP.XCSP3Star()
    rows = ((1, star, 1), (star, 2, 3), (3, star, 4))
    index = MOI.add_constraint(model, f, CP.XCSP3Extension(2; list, tuples=rows, positive=false))
    @test MOI.get(model, MOI.ConstraintFunction(), index) ≈ f
    difference = MOI.Indicator{MOI.ACTIVATE_ON_ONE,CP.DifferentFrom{Float64}}
    cells = MOI.get(backend, MOI.ListOfConstraintIndices{typeof(f),difference}())
    sums = MOI.get(backend,
        MOI.ListOfConstraintIndices{MOI.ScalarAffineFunction{Float64},MOI.EqualTo{Float64}}())
    selectors = setdiff(MOI.get(backend, MOI.ListOfVariableIndices()), [x, y])
    @test length(selectors) == length(cells) == 3
    @test length(sums) == 2
    for xv in (0.5, nextfloat(0.5, 2), 2.5, 3.5), yv in (1, 2)
        exists = any(Iterators.product(fill((0.0, 1.0), length(selectors))...)) do bits
            assignment = Dict(x => xv, y => yv)
            merge!(assignment, Dict(zip(selectors, bits)))
            evaluate(c) = MOIU.eval_variables(v -> assignment[v],
                MOI.get(backend, MOI.ConstraintFunction(), c))
            all(c -> evaluate(c) == MOI.get(backend, MOI.ConstraintSet(), c).value, sums) &&
                all(cells) do c
                    selected, value = evaluate(c)
                    iszero(selected) || value != MOI.get(backend, MOI.ConstraintSet(), c).set.value
                end
        end
        @test exists == (xv + 0.5 != 1 && (yv != 2 || xv + 0.5 != 3))
    end
    MOI.delete(model, index)
    @test all(c -> !MOI.is_valid(backend, c), cells)
    @test all(c -> !MOI.is_valid(backend, c), sums)
    @test MOI.get(backend, MOI.ListOfVariableIndices()) == [x, y]

    for tuples in ((), ((star, star, star),))
        index = MOI.add_constraint(model, f, CP.XCSP3Extension(2; list, tuples, positive=false))
        sums = MOI.get(backend,
            MOI.ListOfConstraintIndices{MOI.ScalarAffineFunction{Float64},MOI.EqualTo{Float64}}())
        @test length(sums) == length(tuples)
        @test all(c -> isempty(MOI.get(backend, MOI.ConstraintFunction(), c).terms), sums)
        MOI.delete(model, index)
    end
    index = MOI.add_constraint(model, f,
        CP.XCSP3Extension(2; list, tuples=((star, 2, star),), positive=true))
    @test length(MOI.get(backend, MOI.ListOfConstraintIndices{typeof(f),
        MOI.Indicator{MOI.ACTIVATE_ON_ONE,MOI.EqualTo{Float64}}}())) == 1
    MOI.delete(model, index)

    variables = MOI.VectorOfVariables([x, y])
    index = MOI.add_constraint(model, variables,
        CP.XCSP3Extension(2; list, tuples=rows, positive=false))
    @test MOI.get(model, MOI.ConstraintFunction(), index).variables == [x, y]
    MOI.delete(model, index)
end

@testset "Exact offsets and domains in XCSP3 disequality indicators" begin
    for T in (Int, Float64)
        backend = MOIU.UniversalFallback(MOIU.Model{T}())
        model = COIB.Indicator1DifferentFrom2PseudoMILP{T}(backend)
        selector, _ = MOI.add_constrained_variable(model, MOI.ZeroOne())
        x = MOI.add_variable(model)
        bad = T === Int ? MOI.VectorAffineFunction{T}(MOI.VectorOfVariables([selector, x])) :
            MOIU.operate(vcat, T, selector,
                MOI.ScalarAffineFunction([MOI.ScalarAffineTerm(one(T), x)], ldexp(one(T), 55)))
        F = MOI.Indicator{MOI.ACTIVATE_ON_ONE}
        @test_throws ArgumentError MOI.add_constraint(model, bad, F(CP.DifferentFrom(one(T))))
        @test MOI.get(backend, MOI.NumberOfVariables()) == 2

        T === Int && MOI.add_constraint(model, x, MOI.Integer())
        f = MOI.VectorOfVariables([selector, x])
        index = MOI.add_constraint(model, f, F(CP.DifferentFrom(one(T))))
        @test MOI.get(backend, MOI.NumberOfVariables()) == 3
        MOI.delete(model, index)
        @test MOI.get(backend, MOI.NumberOfVariables()) == 2
    end
end
@testset "Integer disequality indicators split with exact activation and no captured bounds" begin
    for (activation, rhs, coefficient) in ((MOI.ACTIVATE_ON_ONE, 0, -1), (MOI.ACTIVATE_ON_ZERO, 1, 1))
        backend = MOIU.UniversalFallback(MOIU.Model{Int}())
        B = COIB.IndicatorIntegerDifferentFromSplitBridge{Int,activation}
        model = MOIB.Constraint.SingleBridgeOptimizer{B}(backend)
        flag, _ = MOI.add_constrained_variable(model, MOI.ZeroOne())
        x, _ = MOI.add_constrained_variable(model, MOI.Integer())
        f = MOI.VectorOfVariables([flag, x])
        set = MOI.Indicator{activation}(CP.DifferentFrom(typemin(Int)))
        @test_throws ArgumentError MOI.add_constraint(model, f, set)
        @test MOI.get(backend, MOI.NumberOfVariables()) == 2
        index = MOI.add_constraint(model, f, MOI.Indicator{activation}(CP.DifferentFrom(3)))
        V, F = MOI.VectorAffineFunction{Int}, MOI.ScalarAffineFunction{Int}
        L = MOI.Indicator{MOI.ACTIVATE_ON_ONE,MOI.LessThan{Int}}
        U = MOI.Indicator{MOI.ACTIVATE_ON_ONE,MOI.GreaterThan{Int}}
        low = only(MOI.get(backend, MOI.ListOfConstraintIndices{V,L}()))
        high = only(MOI.get(backend, MOI.ListOfConstraintIndices{V,U}()))
        @test MOI.get(backend, MOI.ConstraintSet(), low).set == MOI.LessThan(-1)
        @test MOI.get(backend, MOI.ConstraintSet(), high).set == MOI.GreaterThan(1)
        @test MOI.get(backend, MOI.ConstraintFunction(), low).constants == [0, -3]
        @test MOI.get(backend, MOI.ConstraintFunction(), high).constants == [0, -3]
        ci = only(MOI.get(backend, MOI.ListOfConstraintIndices{F,MOI.EqualTo{Int}}()))
        @test MOI.get(backend, MOI.ConstraintSet(), ci) == MOI.EqualTo(rhs)
        terms = MOI.get(backend, MOI.ConstraintFunction(), ci).terms
        @test only(filter(term -> term.variable == flag, terms)).coefficient == coefficient
        MOI.delete(model, index)
        @test MOI.get(backend, MOI.NumberOfVariables()) == 2
        @test !MOI.is_valid(backend, low) && !MOI.is_valid(backend, high) && !MOI.is_valid(backend, ci)
    end
end

@testset "XCSP3 literal normalization keeps numeric and wildcard rows distinct" begin
    star = CP.XCSP3Star()
    list = CP.XCSP3Positions([1, 2])
    VoV = MOI.VectorOfVariables
    B = COIB.XCSP3InstantiationBridge{Float64}

    wild = CP.XCSP3Instantiation(2; list, values=[1, star])
    @test typeof(wild.arguments.values) == Vector{Union{Real,CP.XCSP3Star}}
    @test wild.arguments.values[2] == star
    @test copy(wild) == wild
    @test MOI.supports_constraint(B, VoV, typeof(wild))
    @test MOI.supports_constraint(B, MOI.VectorAffineFunction{Float64}, typeof(wild))

    numeric = CP.XCSP3Instantiation(2; list, values=Any[1, 2])
    @test typeof(numeric.arguments.values) == Vector{Real}
    @test MOI.supports_constraint(B, VoV, typeof(numeric))

    tupled = CP.XCSP3Instantiation(2; list, values=(1, star))
    @test typeof(tupled.arguments.values) == Tuple{Int,CP.XCSP3Star}
    @test MOI.supports_constraint(B, VoV, typeof(tupled))

    invalid = CP.XCSP3Instantiation(2; list, values=Any[1, "a"])
    @test typeof(invalid.arguments.values) == Vector{Any}
    @test !MOI.supports_constraint(B, VoV, typeof(invalid))

    plain = CP.XCSP3Instantiation(2; list, values=[1, 2])
    @test typeof(plain.arguments.values) == Vector{Int}

    rows = CP.XCSP3Extension(2; list, tuples=[[1, star], [2, 3]])
    @test eltype(rows.arguments.tuples) == CP._XCSP3LiteralRow
    @test MOI.supports_constraint(COIB.XCSP3ShortTableBridge{Float64}, VoV, typeof(rows))
    @test !MOI.supports_constraint(COIB.XCSP3TableBridge{Float64}, VoV, typeof(rows))
    @test copy(rows) == rows

    numeric_rows = CP.XCSP3Extension(2; list, tuples=Any[Any[1, 2], Any[3, 4]])
    @test typeof(numeric_rows.arguments.tuples) == Vector{Vector{Real}}
    @test MOI.supports_constraint(COIB.XCSP3TableBridge{Float64}, VoV, typeof(numeric_rows))

    untouched = CP.XCSP3Extension(2; list, tuples=((1, 2), (3, 4)))
    @test typeof(untouched.arguments.tuples) == Tuple{Tuple{Int,Int},Tuple{Int,Int}}

    bad_rows = CP.XCSP3Extension(2; list, tuples=Any[Any[1, "a"]])
    @test bad_rows.arguments.tuples[1] == Any[1, "a"]
    @test !MOI.supports_constraint(COIB.XCSP3ShortTableBridge{Float64}, VoV, typeof(bad_rows))
    @test !MOI.supports_constraint(COIB.XCSP3TableBridge{Float64}, VoV, typeof(bad_rows))

    @test_throws ArgumentError CP.XCSP3Extension(2; list, tuples=[(1, 2)], positive=1)
    @test_throws ArgumentError CP.XCSP3Extension(2; list, tuples=[(1, 2)], positive="yes")
    flagged = CP.XCSP3Extension(2; list, tuples=[(1, 2)], positive=false)
    @test flagged.arguments.positive == false
end

@testset "XCSP3 instantiation bridge skips wildcard values" begin
    backend = MOIU.Model{Float64}()
    model = MOIB.LazyBridgeOptimizer(backend)
    COIB.add_all_set_bridges(model, Float64)
    x, y = MOI.add_variables(model, 2)
    F, S = MOI.ScalarAffineFunction{Float64}, MOI.EqualTo{Float64}
    equalities() = MOI.get(backend, MOI.ListOfConstraintIndices{F,S}())
    star = CP.XCSP3Star()

    targets = CP.XCSP3Instantiation(2; list=CP.XCSP3Positions([2, 1, 2]), values=[3, star, 4])
    index = MOI.add_constraint(model, MOI.VectorOfVariables([x, y]), targets)
    @test length(equalities()) == 2
    @test [only(MOI.get(backend, MOI.ConstraintFunction(), ci).terms).variable for ci in equalities()] == [y, y]
    @test [MOI.get(backend, MOI.ConstraintSet(), ci).value for ci in equalities()] == [3, 4]
    MOI.delete(model, index)
    @test isempty(equalities())

    all_stars = CP.XCSP3Instantiation(2; list=CP.XCSP3Positions([1, 2]), values=[star, star])
    index = MOI.add_constraint(model, MOI.VectorOfVariables([x, y]), all_stars)
    @test isempty(equalities())
    MOI.delete(model, index)
    @test isempty(equalities())

    shifted = MOIU.vectorize([F([MOI.ScalarAffineTerm(1.0, x)], Inf), F([MOI.ScalarAffineTerm(1.0, y)], 1.0)])
    partial = CP.XCSP3Instantiation(2; list=CP.XCSP3Positions([1, 2]), values=[star, 2])
    index = MOI.add_constraint(model, shifted, partial)
    @test length(equalities()) == 1
    ci = only(equalities())
    @test MOI.get(backend, MOI.ConstraintSet(), ci) == MOI.EqualTo(1.0)
    @test MOI.get(backend, MOI.ConstraintFunction(), ci).terms == [MOI.ScalarAffineTerm(1.0, y)]
    MOI.delete(model, index)
    @test isempty(equalities())

    inexact = CP.XCSP3Instantiation(2; list=CP.XCSP3Positions([1, 2]), values=[star, 2^53 + 1])
    @test_throws ArgumentError MOI.add_constraint(model, MOI.VectorOfVariables([x, y]), inexact)
    @test isempty(equalities())

    malformed = CP.XCSP3Instantiation(2; list=CP.XCSP3Positions([1, 2]), values=[star])
    @test_throws DimensionMismatch MOI.add_constraint(model, MOI.VectorOfVariables([x, y]), malformed)
    @test isempty(equalities())
end

@testset "XCSP3 instantiation bridge skips wildcards with integer coefficients" begin
    backend = MOIU.Model{Int}()
    model = MOIB.LazyBridgeOptimizer(backend)
    COIB.add_all_set_bridges(model, Int)
    x, y = MOI.add_variables(model, 2)
    F, S = MOI.ScalarAffineFunction{Int}, MOI.EqualTo{Int}
    star = CP.XCSP3Star()
    targets = CP.XCSP3Instantiation(2; list=CP.XCSP3Positions([2, 1]), values=[5, star])
    index = MOI.add_constraint(model, MOI.VectorOfVariables([x, y]), targets)
    constraints = MOI.get(backend, MOI.ListOfConstraintIndices{F,S}())
    @test length(constraints) == 1
    ci = only(constraints)
    @test MOI.get(backend, MOI.ConstraintSet(), ci) == MOI.EqualTo(5)
    @test only(MOI.get(backend, MOI.ConstraintFunction(), ci).terms).variable == y
    MOI.delete(model, index)
    @test isempty(MOI.get(backend, MOI.ListOfConstraintIndices{F,S}()))
end

@testset "XCSP3 extension lowers normalized vector rows through the matching bridge" begin
    star = CP.XCSP3Star()
    list = CP.XCSP3Positions([1, 2])
    VoV = MOI.VectorOfVariables
    indicator = MOI.Indicator{MOI.ACTIVATE_ON_ONE,MOI.EqualTo{Float64}}
    VAF = MOI.VectorAffineFunction{Float64}

    backend = MOIU.Model{Float64}()
    model = MOIB.LazyBridgeOptimizer(backend)
    COIB.add_all_set_bridges(model, Float64)
    x, y = MOI.add_variables(model, 2)

    supports = CP.XCSP3Extension(2; list, tuples=[[1, star], [2, 3]])
    index = MOI.add_constraint(model, VoV([x, y]), supports)
    cells() = MOI.get(backend, MOI.ListOfConstraintIndices{VAF,indicator}())
    @test length(cells()) == 3
    @test [MOI.get(backend, MOI.ConstraintSet(), c).set.value for c in cells()] == [1, 2, 3]
    @test MOI.get(backend, MOI.NumberOfVariables()) == 4
    MOI.delete(model, index)
    @test isempty(cells())
    @test MOI.get(backend, MOI.NumberOfVariables()) == 2

    numeric = CP.XCSP3Extension(2; list, tuples=Any[Any[1, 2], Any[3, 4]])
    index = MOI.add_constraint(model, VoV([x, y]), numeric)
    tables() = MOI.get(backend, MOI.ListOfConstraintIndices{VoV,MOI.Table{Float64}}())
    @test length(tables()) == 1
    @test MOI.get(backend, MOI.ConstraintSet(), only(tables())).table == [1.0 2.0; 3.0 4.0]
    @test isempty(cells())
    MOI.delete(model, index)
    @test isempty(tables())

    backend2 = MOIU.UniversalFallback(MOIU.Model{Float64}())
    model2 = MOIB.Constraint.SingleBridgeOptimizer{COIB.XCSP3ShortTableBridge{Float64}}(backend2)
    x2, y2 = MOI.add_variables(model2, 2)
    f = VAF(VoV([x2, y2]))
    conflicts = CP.XCSP3Extension(2; list, tuples=[[1, star], [2, 3]], positive=false)
    index2 = MOI.add_constraint(model2, f, conflicts)
    difference = MOI.Indicator{MOI.ACTIVATE_ON_ONE,CP.DifferentFrom{Float64}}
    diffs() = MOI.get(backend2, MOI.ListOfConstraintIndices{VAF,difference}())
    @test length(diffs()) == 3
    MOI.delete(model2, index2)
    @test isempty(diffs())
end
