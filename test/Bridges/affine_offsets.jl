@testset "Affine offsets and source ownership" begin
    for T in (Int, Float64), equality in (true, false), n in (1, 3)
        backend = MOIU.Model{T}()
        model = equality ? COIB.AllEqual2EqualTo{T}(backend) : COIB.Decreasing2LP{T}(backend)
        variables = MOI.add_variables(model, n)
        source = MOI.VectorAffineFunction{T}(MOI.VectorOfVariables(variables))
        offsets = T[-1, 0, 1][1:n]
        copyto!(source.constants, offsets)
        set = equality ? CP.AllEqual(n) : CP.Decreasing(n)
        index = MOI.add_constraint(model, source, set)
        @test MOI.is_valid(model, index)
        @test source.constants == offsets
        # The generated constraints must remain independent of the input.
        fill!(source.constants, T(99))
        S = equality ? MOI.EqualTo{T} : MOI.GreaterThan{T}
        rows = MOI.get(backend, MOI.ListOfConstraintIndices{MOI.ScalarAffineFunction{T}, S}())
        @test length(rows) == n - 1
        for point in Iterators.product(ntuple(_ -> -2:2, n)...)
            expected = collect(point) .+ offsets
            accepted = all(rows) do row
                f = MOI.get(backend, MOI.ConstraintFunction(), row)
                bound = MOI.get(backend, MOI.ConstraintSet(), row)
                value = MOIU.eval_variables(v -> T(point[v.value]), f)
                equality ? value == bound.value : value >= bound.lower
            end
            @test accepted == (equality ? allequal(expected) : issorted(expected; rev=true))
        end
    end
end
