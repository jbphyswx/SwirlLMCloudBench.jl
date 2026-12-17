"""
    split_q_c(q_c, T; backend = DefaultThermodynamicsBackend()) -> (; q_liq, q_ice)

Split the cloud condensate `q_c` [kg/kg] of `data.zarr` into liquid and ice at air temperature `T` [K] with
[`liquid_fraction`](@ref). `q_c` and `T` are two scalars, or two arrays with the same axes.
"""
@inline function split_q_c(q_c::Real, T::Real; backend = DefaultThermodynamicsBackend())
    FT = float(promote_type(typeof(q_c), typeof(T)))
    fl = liquid_fraction(backend, FT(T))
    qc = FT(q_c)
    return (; q_liq = qc * fl, q_ice = qc * (one(FT) - fl))
end

function split_q_c(q_c::AbstractArray, T::AbstractArray; backend = DefaultThermodynamicsBackend())
    axes(q_c) == axes(T) ||
        throw(DimensionMismatch("q_c and T must have the same axes; got $(axes(q_c)) and $(axes(T))"))
    f = liquid_fraction.(backend, float.(T))
    q_liq = q_c .* f
    q_ice = q_c .* (1 .- f)
    return (; q_liq, q_ice)
end
