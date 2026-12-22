using Documenter, ConstraintProgrammingExtensions

# More than inspired by https://github.com/jump-dev/MathOptInterface.jl/blob/master/docs/make.jl.

makedocs(
    sitename="ConstraintProgrammingExtensions",
    build=get(ENV, "CPE_DOCUMENTER_BUILD", "build"),
    format=Documenter.HTML(
        # See https://github.com/JuliaDocs/Documenter.jl/issues/868
        prettyurls=get(ENV, "CI", nothing) == "true",
        mathengine=Documenter.MathJax2(),
        collapselevel=1,
        edit_link=nothing,
        repolink=nothing,
    ),
    remotes=nothing,
    modules=[ConstraintProgrammingExtensions],
    checkdocs=:exports,
    pages=[
        "Introduction" => "index.md",
        "Bridge tutorial" => "bridges.md",
        "Reference" => [
            "reference/sets.md",
            "reference/bridges_sets.md",
            "reference/xcsp3_core.md",
        ],
        "Comparison to other CP packages" => [
            "mappings/constraintsolver.md",
            "mappings/cplexcp.md",
            "mappings/disjunctive.md",
            "mappings/facile.md",
            "mappings/hakank.md",
            "mappings/juliaconstraints.md",
            "mappings/numberjack.md",
            "mappings/sas.md",
            "mappings/yalmip.md",
        ],
    ],
)

if get(ENV, "GITHUB_ACTIONS", "false") == "true"
    deploydocs(
        push_preview=true,
        repo="github.com/JuliaConstraints/ConstraintProgrammingExtensions.jl.git",
    )
end
