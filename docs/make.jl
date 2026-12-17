using Documenter: Documenter
using SwirlLMCloudBench: SwirlLMCloudBench

Documenter.makedocs(;
    modules = [SwirlLMCloudBench],
    authors = "CliMA Contributors",
    sitename = "SwirlLMCloudBench.jl",
    format = Documenter.HTML(; prettyurls = get(ENV, "CI", nothing) == "true"),
    pages = [
        "Home" => "index.md",
        "API" => "api.md",
    ],
)

Documenter.deploydocs(;
    repo = "github.com/jbphyswx/SwirlLMCloudBench.jl",
    devbranch = "main",
    push_preview = false,
)
