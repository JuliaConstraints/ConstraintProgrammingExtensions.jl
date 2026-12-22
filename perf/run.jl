using PerfChecker

function catalog()
    specs = PerfChecker.ScenarioSpec[]
    for family in ("equal", "decreasing"), scalar in ("Int", "Float64")
        push!(specs, PerfChecker.ScenarioSpec("bridge-$family-$scalar";
            source=joinpath(@__DIR__, "workloads.jl"), factory="BridgeWorkloads.make_case",
            requirements=["ConstraintProgrammingExtensions", "MathOptInterface"], repeatable=true,
            parameters=Dict("family" => family, "scalar" => scalar),
            collectors=[:benchmark, :chairmark, :profile_alloc]))
    end
    return PerfChecker.ScenarioCatalog(@__DIR__, specs)
end

if abspath(PROGRAM_FILE) == @__FILE__
    PerfChecker.foreach_scenario_run(catalog();
        project=@__DIR__, reports=joinpath(@__DIR__, "reports")) do bundle
        println(bundle.manifest["qualification"])
        PerfChecker.bundle_passed(bundle) || error("Bridge scenario did not qualify")
    end
end
