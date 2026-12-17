# Run in the `test/environments/clima` environment.

using Test: Test
using ClimaAtmos: ClimaAtmos
using SwirlLMCloudBench: Simulation as S, SwirlLMCloudBench

Test.@testset "ClimaParams overrides reach the ClimaAtmos thermodynamics" begin
    W = SwirlLMCloudBench.SWIRL_LM_CLOUDBENCH_WATER_PARAMETERS
    C = SwirlLMCloudBench.SWIRL_LM_CONSTANTS
    tp = SwirlLMCloudBench.ClimaAtmos_SwirlLMCloudBench_params(Float64, :amip).thermodynamics_params
    expected = (;
        R_d = C.R_D, R_v = W.r_v, grav = C.G, cp_d = W.cp_d, cp_v = W.cp_v, cp_l = W.cp_l, cp_i = W.cp_i,
        LH_v0 = W.lh_v0, LH_s0 = W.lh_s0, T_0 = W.t_0, T_triple = W.t_triple, T_freeze = W.t_freeze,
        T_icenuc = W.t_icenuc, T_min = W.t_min, press_triple = W.p_triple, p_ref_theta = W.p00,
    )
    Test.@test NamedTuple(name => getproperty(tp, name) for name in keys(expected)) == expected
end

const SOUNDING_CSV = """
$(S.CLOUDBENCH_SOUNDING_CSV_HEADER)
0,300,300,0.015,-7,-2,0.0,-1.9e-5,-1.8e-8,300,1.013e5,1.18,0.15
1000,295,290,0.010,-6,-1,-0.01,-1.5e-5,-1.2e-8,290,9.0e4,1.0,0.2
5000,270,260,0.003,2,1,-0.02,-1.0e-5,-0.8e-8,260,5.4e4,0.7,0.05
20000,230,220,1e-5,10,0,0.0,0.0,0.0,220,5.5e3,0.087,0.0
"""

Test.@testset "column forcing and setup (ClimaAtmos $(SwirlLMCloudBench.climaatmos_pkg_version()))" begin
    FT = Float64
    mktempdir() do dir
        csv = joinpath(dir, "sounding.csv")
        write(csv, SOUNDING_CSV)
        case = (; FT, cos_zenith = FT(0.5), toa_flux = FT(400))
        setup = SwirlLMCloudBench.ClimaAtmosSwirlLMCloudBenchSetup(
            S.CloudBenchSounding(csv; eltype = FT); surface_temperature = FT(301), case...,
        )
        forcing = ClimaAtmos.Setups.external_forcing(setup, FT)

        nc = joinpath(dir, "forcing.nc")
        SwirlLMCloudBench.write_ClimaAtmosSwirlLMCloudBenchForcing_netcdf!(nc, forcing)
        read_back = SwirlLMCloudBench.read_ClimaAtmosSwirlLMCloudBenchForcing(nc; FT)
        Test.@test all(name -> getfield(read_back, name) == getfield(forcing, name), fieldnames(typeof(forcing)))

        grid = ClimaAtmos.ColumnGrid(FT; z_elem = 30, z_max = 30000.0, z_stretch = false)
        spaces = ClimaAtmos.get_spaces(grid)
        params = SwirlLMCloudBench.ClimaAtmos_SwirlLMCloudBench_params(FT, :amip)
        Y = ClimaAtmos.Setups.initial_state(
            setup, params, ClimaAtmos.AtmosModel(grid; params), spaces.center_space, spaces.face_space,
        )
        Test.@test all(isfinite, parent(Y.c)) && all(isfinite, parent(Y.f))

        # cell centers at 500, 1500, 2500, … m: w is linear between the 1 km and 5 km levels
        cache = ClimaAtmos.external_forcing_cache(Y, forcing, params, nothing)
        Test.@test vec(parent(cache.ᶜls_subsidence))[1:3] ≈ [-0.005, -0.01125, -0.01375]
        # scalars relax only above 4 km, at 1 / 6 h from 6 km up; momentum relaxes everywhere
        inv_τ = vec(parent(cache.ᶜinv_τ_scalar))
        Test.@test iszero(inv_τ[1:4]) && all(≈(1 / 21600), inv_τ[7:end])
        Test.@test all(≈(1 / 21600), parent(cache.ᶜinv_τ_wind))

        Test.@test ClimaAtmos.Setups.surface_condition(setup, params).temperature.f(nothing) == 301
    end
end
