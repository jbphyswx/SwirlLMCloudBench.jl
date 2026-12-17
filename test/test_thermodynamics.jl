using Test: Test
using SwirlLMCloudBench: SwirlLMCloudBench as CB
using Thermodynamics: Thermodynamics as TD

# NaN in every field not listed, so a result that depends on one is NaN
const RUN_PARAMETERS = let w = CB.SWIRL_LM_CLOUDBENCH_WATER_PARAMETERS, c = CB.SWIRL_LM_CONSTANTS
    values = (;
        T_0 = w.t_0, T_triple = w.t_triple, T_freeze = w.t_freeze, T_icenuc = w.t_icenuc, T_min = w.t_min,
        p_ref_theta = w.p00, press_triple = w.p_triple, R_d = c.R_D, R_v = w.r_v, grav = c.G, cp_d = w.cp_d,
        cp_v = w.cp_v, cp_l = w.cp_l, cp_i = w.cp_i, LH_v0 = w.lh_v0, LH_s0 = w.lh_s0, pow_icenuc = 1.0,
    )
    P = TD.Parameters.ThermodynamicsParameters
    P{Float64}(; (name => get(values, name, NaN) for name in fieldnames(P))...)
end

Test.@testset "saturation: $(nameof(typeof(backend)))" for backend in (
    CB.DefaultThermodynamicsBackend(), RUN_PARAMETERS,
)
    Test.@test CB.saturation_vapor_pressure_liq(backend, 290.0) ≈ CB.saturation_vapor_pressure(backend, 290.0)
    Test.@test CB.saturation_vapor_pressure_ice(backend, 230.0) ≈ CB.saturation_vapor_pressure(backend, 230.0)

    # warm cloud, then mixed-phase cloud
    for (p, θ_li, q_tot) in ((9.0e4, 290.0, 0.014), (6.0e4, 308.0, 0.006))
        s = CB.saturation_adjust_pθq(backend, p, θ_li, q_tot)
        q_c = s.q_liq + s.q_ice
        Test.@test q_c > 1e-4
        Test.@test sum(CB.equilibrium_condensate(backend, s.T, s.ρ, q_tot)) ≈ q_c atol = 1e-8
        Test.@test CB.liquid_ice_pottemp(backend, s.T, p, q_tot, s.q_liq, s.q_ice) ≈ θ_li atol = 1e-3
    end
end

Test.@testset "internal energy inverts with both condensates" begin
    b = CB.DefaultThermodynamicsBackend()
    e = CB.internal_energy(b, 265.0, 5e-3, 3e-4, 2e-4)
    Test.@test CB.air_temperature(b, e, 5e-3, 3e-4, 2e-4) ≈ 265.0
end

Test.@testset "split_q_c" begin
    q_liq, q_ice = CB.split_q_c([1e-3, 1e-3, 1e-3], [280.0, 253.075, 230.0])
    Test.@test q_liq ≈ [1e-3, 5e-4, 0.0]
    Test.@test q_ice ≈ [0.0, 5e-4, 1e-3]
end
