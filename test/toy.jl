# A toy harness for the tests: seeded normal draws around `data.mu`, no real
# sampler. Included by runtests.jl and by the subprocess of the key test.

using DocsFits, Random, Statistics

const SAMPLER_CALLS = Ref(0)

function toy_sample(fit)
    SAMPLER_CALLS[] += 1
    rng = Xoshiro(fit.seed)
    (; n_draws, n_chains) = fit.settings
    draws = fit.data.mu .+ randn(rng, 2, n_draws, n_chains)
    return (; draws, divergent=0, kept_chains=n_chains)
end

function toy_summarize(fit, draws, info)
    quantities = map(1:size(draws, 1)) do i
        values = vec(draws[i, :, :])
        (; quantity="theta[$i]", unit="mg/L", description="coordinate $i", median=median(values),
           q025=quantile(values, 0.025), q975=quantile(values, 0.975), rhat=1.001,
           ess_bulk=0.9 * length(values), ess_tail=0.8 * length(values))
    end
    x = collect(1.0:5.0)
    ppc = (; x, q025=x .- 2, q50=fit.data.mu .+ x, q975=x .+ 2)
    return (; quantities, ppc)
end

const TOY_HARNESS = Harness(1; sample=toy_sample, summarize=toy_summarize,
                            description="toy normal draws", packages=[DocsFits])

toy_fit(store; label="toy model", program="parameters { real theta; }", data=(; mu=1.5, y=[1.0, 2.0, 3.0]),
        settings=(; n_chains=2, n_draws=200), seed=20261111, harness=TOY_HARNESS,
        command="julia --project=test test/toy_fit.jl") =
    DocsFit(label; program, data, settings, seed, harness, store, command)
