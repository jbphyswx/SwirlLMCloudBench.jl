# Maintainer script: build the bundled CloudBench **soundings** artifact.
#
# Downloads `sounding.csv` (and, by default, `parameters.json`) for the full published catalog into a staging tree
# in bucket layout `[root]/[site_id]/[month]/[experiment]/`, packs it into a content-addressed `Pkg` artifact, archives
# that to a `.tar.gz`, and prints the `git-tree-sha1`, the tarball `sha256`, and a ready-to-paste `Artifacts.toml`
# entry.
#
# Usage (from the package directory):
#   pkg> activate gen
#   julia> using Pkg; Pkg.instantiate()
#   julia> include("gen/build_sounding_artifact.jl")
#   julia> build_sounding_artifact()                      # full catalog, soundings + parameters
#   julia> build_sounding_artifact(; limit = 20)          # first 20 cases
#   julia> build_sounding_artifact(; parameters = false)  # soundings only
#
# Then:
#   1. Upload the printed `*.tar.gz` as a GitHub Release asset on jbphyswx/SwirlLMCloudBench.jl.
#   2. Paste the printed `[cloudbench_soundings]` block into `Artifacts.toml` (filling the release `url`).
#   3. The runtime API (`Simulation.bundled_soundings_dir` / `bundled_sounding_path`) then serves them offline.

using Pkg.Artifacts: create_artifact, archive_artifact
using SwirlLMCloudBench: Simulation as S

function build_sounding_artifact(;
    parameters::Bool = true,
    limit::Union{Nothing,Int} = nothing,
    ntasks::Int = 32,
    out::AbstractString = abspath("cloudbench_soundings.tar.gz"),
)
    sims = collect(S.each_simulation(S.CloudBenchSelection()))
    limit === nothing || (sims = sims[1:min(limit, length(sims))])
    n = length(sims)
    println("Building soundings artifact: $(n) cases, parameters=$(parameters), ntasks=$(ntasks)")

    # Populate a fresh content-addressed artifact directory by downloading into it (atomic, skip-if-present).
    done = Threads.Atomic{Int}(0)
    hash = create_artifact() do dir
        asyncmap(sims; ntasks) do sim
            S.download_cloudbench_raw!(S.cloudbench_instance(sim); root = dir, sounding = true, parameters)
            c = Threads.atomic_add!(done, 1) + 1
            c % 250 == 0 && println("  downloaded $(c)/$(n)")
            return nothing
        end
        return nothing
    end

    # archive_artifact writes the tarball to `out` and returns its sha256 (hex string)
    tar_sha = archive_artifact(hash, out)
    sz = round(filesize(out) / 1024 / 1024; digits = 1)

    println("\n=== artifact built ===")
    println("git-tree-sha1 : ", hash)
    println("tarball       : ", out, "  (", sz, " MB)")
    println("tarball sha256: ", tar_sha)
    println("\nUpload the tarball as a GitHub Release asset, then add this to Artifacts.toml (fill in <url>):\n")
    println("""
    [cloudbench_soundings]
    git-tree-sha1 = "$(hash)"
    lazy = true

        [[cloudbench_soundings.download]]
        url = "<github-release-asset-url>/$(basename(out))"
        sha256 = "$(tar_sha)"
    """)
    return nothing
end
