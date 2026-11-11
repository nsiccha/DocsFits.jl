# The docs fit of DocsFits' own documentation: a Bayesian linear regression with
# a known noise scale, whose Gaussian posterior is drawn exactly, so the example
# needs no MCMC sampler. Included by docs/make.jl (which builds the fit with a
# version-only harness and never samples) and run as a script to fit and pack:
#
#   julia --project=docs docs/fits.jl [host the upload block copies the asset from]

using DocsFits, LinearAlgebra, Random, Statistics
import MCMCDiagnosticTools

const STORE = FitStore(; repo="nsiccha/DocsFits.jl", cache=joinpath(@__DIR__, "fits-cache"))
const HARNESS_VERSION = 1

const REGRESSION_DATA = (;
    x=[0.0, 0.5, 1.0, 1.5, 2.0, 2.5, 3.0, 3.5, 4.0, 4.5, 5.0, 5.5, 6.0, 6.5, 7.0, 7.5, 8.0, 8.5, 9.0, 9.5],
    y=[-0.24, 1.75, 1.29, 2.36, 2.53, 1.52, 3.44, 3.64, 3.95, 3.85, 4.26, 4.62, 5.11, 5.36, 5.01, 5.43, 5.86, 6.3, 5.7, 6.83],
    sigma=0.5,
    prior_sd=10.0,
)

"Exact draws of (intercept, slope) from the conjugate Gaussian posterior, coordinates × draws × chains."
function regression_sample(fit)
    (; x, y, sigma, prior_sd) = fit.data
    (; n_chains, n_draws) = fit.settings
    design = [ones(length(x)) x]
    precision = Symmetric(design' * design / sigma^2 + I / prior_sd^2)
    mean = precision \ (design' * y / sigma^2)
    factor = cholesky(inv(precision)).L
    rng = Xoshiro(fit.seed)
    draws = Array{Float64}(undef, 2, n_draws, n_chains)
    for chain in 1:n_chains, draw in 1:n_draws
        draws[:, draw, chain] = mean + factor * randn(rng, 2)
    end
    return (; draws, method="exact conjugate draws")
end

"One row of a quantity table from a draws × chains matrix."
function quantity_row(quantity, unit, description, chains::AbstractMatrix)
    values = vec(chains)
    samples = reshape(chains, size(chains, 1), size(chains, 2), 1)   # draws × chains × parameters
    return (; quantity, unit, description, median=median(values),
              q025=quantile(values, 0.025), q975=quantile(values, 0.975),
              rhat=only(MCMCDiagnosticTools.rhat(samples)),
              ess_bulk=only(MCMCDiagnosticTools.ess(samples; kind=:bulk)),
              ess_tail=only(MCMCDiagnosticTools.ess(samples; kind=:tail)))
end

"The tables the page shows: the coefficients and the posterior predictive quantiles on a grid."
function regression_summary(fit, draws, info)
    intercept, slope = draws[1, :, :], draws[2, :, :]
    coefficients = [
        quantity_row("intercept", "", "the line's value at x = 0", intercept),
        quantity_row("slope", "1/x", "change of y per unit of x", slope),
    ]
    rng = Xoshiro(fit.seed + 1)
    grid = range(minimum(fit.data.x), maximum(fit.data.x); length=40)
    predictive = map(grid) do x
        y = vec(intercept .+ slope .* x) .+ fit.data.sigma .* randn(rng, length(intercept))
        (; x, q025=quantile(y, 0.025), q25=quantile(y, 0.25), q50=median(y),
           q75=quantile(y, 0.75), q975=quantile(y, 0.975))
    end
    return (; coefficients, predictive)
end

const HARNESS = Harness(HARNESS_VERSION; sample=regression_sample, summarize=regression_summary,
                        description="exact draws from the conjugate Gaussian posterior",
                        packages=[DocsFits, MCMCDiagnosticTools])

regression_fit(harness) = DocsFit("linear regression";
    program="y ~ normal(intercept + slope * x, sigma); intercept, slope ~ normal(0, prior_sd)",
    data=REGRESSION_DATA, settings=(; n_chains=4, n_draws=1000), seed=20261111,
    harness, store=STORE, command="julia --project=docs docs/fits.jl")

if abspath(PROGRAM_FILE) == @__FILE__
    fit = regression_fit(HARNESS)
    fit.summary
    publish(fit; host=isempty(ARGS) ? nothing : ARGS[1])
end
