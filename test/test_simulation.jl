using Test: Test
using NCDatasets: NCDatasets
using SwirlLMCloudBench: Simulation as S, SwirlLMCloudBench

# every column distinct, with ascent at the first level and subsidence above
const SOUNDING_CSV = """
$(S.CLOUDBENCH_SOUNDING_CSV_HEADER)
0,300,280,0.010,1,2,0.10,1e-5,1e-8,281,1e5,1.2,0.3
100,290,270,0.008,3,4,-0.05,2e-5,2e-8,271,9e4,1.0,0.2
300,295,262,0.002,5,6,-0.02,3e-5,3e-8,263,7e4,0.8,0.1
"""

const PARAMETERS_JSON = """
{"experiment":"amip-p4k","month":4,"latitude":16.5,"longitude":-141.875,"sst":297.5,"p_sfc":101447.7,
"theta_li_sfc":296.36,"q_t_sfc":0.018,"zenith":0.89,"insolation":333.0,"irrad":532.0,
"sounding_path":"/x/sounding.csv","config_path":"/x/config.pbtxt"}
"""

const INSTANCE = S.CloudBenchInstance(7, 4, :amip_p4k)

function write_case(root)
    mkpath(S.local_simulation_dir(root, INSTANCE))
    write(S.sounding_path(INSTANCE, root), SOUNDING_CSV)
    write(S.parameters_path(INSTANCE, root), PARAMETERS_JSON)
    return root
end

Test.@testset "bucket layout" begin
    Test.@test S.cloudbench_zarr_url(INSTANCE) ==
               "https://storage.googleapis.com/cloudbench-simulation-output/7/4/amip-p4k/data.zarr"
    Test.@test S.sounding_path(INSTANCE, "root") == joinpath("root", "7", "4", "amip-p4k", "sounding.csv")
    Test.@test length(Set(S.CloudBenchSelection(0:2, (1, 4), (:amip, :amip_p4k)))) == 12
end

Test.@testset "case files" begin
    mktempdir() do root
        write_case(root)
        sim = S.load_cloudbench_simulation(INSTANCE; root, download = false)
        (; parameters, sounding) = sim.metadata
        Test.@test (parameters.sst, parameters.zenith, parameters.insolation) == (297.5f0, 0.89f0, 333.0f0)

        # a second load holds different vectors with the same content
        again = S.load_cloudbench_simulation(INSTANCE; root, download = false)
        Test.@test sim == again && hash(sim) == hash(again)

        nc = S.write_sounding_netcdf!(joinpath(root, "sounding.nc"), sounding, "case")
        columns = NCDatasets.NCDataset(nc) do ds
            [ds.group["case"][name][:] for name in split(S.CLOUDBENCH_SOUNDING_CSV_HEADER, ',')]
        end
        rows = [parse.(Float32, split(line, ',')) for line in split(SOUNDING_CSV, '\n')[2:4]]
        Test.@test stack(columns) == stack(rows; dims = 1)

        # upwind: one-sided at the surface under ascent, from above under subsidence
        m = S.cloudbench_sounding_zt_matrices(sounding, 1)
        Test.@test m.temperature_horizontal_advective_tendency[1:2, 1] ≈
                   [1e-5 + 0.10 * (271 - 281) / 100, 2e-5 - 0.05 * (263 - 271) / 200]
        Test.@test m.q_t_horizontal_advective_tendency[1:2, 1] ≈
                   [1e-8 + 0.10 * (0.008 - 0.010) / 100, 2e-8 - 0.05 * (0.002 - 0.008) / 200]
    end
    Test.@test_throws ArgumentError S.parse_cloudbench_parameters(replace(PARAMETERS_JSON, "\"sst\"" => "\"extra\":1,\"sst\""))
end

Test.@testset "statistics are read for the requested case" begin
    mktempdir() do dir
        path = joinpath(dir, "statistics.nc")
        sites, months, experiments = [9, 7], [1, 7, 4], ["amip", "amip-p4k"]
        value(z, e, m, s) = 1000z + 100e + 10m + s
        NCDatasets.NCDataset(path, "c") do ds
            NCDatasets.defVar(ds, "site", sites, ("site",))
            NCDatasets.defVar(ds, "month", months, ("month",))
            NCDatasets.defVar(ds, "experiment", experiments, ("experiment",))
            NCDatasets.defVar(ds, "T", [value(z, e, m, s) for z in 1:5, e in 1:2, m in 1:3, s in 1:2], ("z", "experiment", "month", "site"))
            NCDatasets.defVar(ds, "lwp", [value(0, e, m, s) for e in 1:2, m in 1:3, s in 1:2], ("experiment", "month", "site"))
        end
        NCDatasets.NCDataset(path) do ds
            Test.@test S.cloudbench_statistics_profile(ds, INSTANCE, "T") == value.(1:5, 2, 3, 2)
            Test.@test S.cloudbench_statistics_scalar(ds, INSTANCE, "lwp") == value(0, 2, 3, 2)
        end
    end
end

Test.@testset "parallel extensions" begin
    using OhMyThreads: OhMyThreads
    using Distributed: Distributed
    mktempdir() do root
        write_case(root)
        dirs = SwirlLMCloudBench.cloudbench_pmap_download_raw!([INSTANCE], root)
        Test.@test dirs == [S.local_simulation_dir(root, INSTANCE)]
        Test.@test SwirlLMCloudBench.cloudbench_tmap(d -> sort(readdir(d)), dirs) == [["parameters.json", "sounding.csv"]]
    end
end
