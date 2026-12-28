# Julia execution

- To install project dependencies

```sh
julia --project=@. -e 'using Pkg; Pkg.instantiate(); Pkg.precompile()'
```

- For evaluating or running Julia code, use `jld` ([JuliaDaemon.jl](https://github.com/KristofferC/JuliaDaemon.jl)) instead of raw `julia -e` / `julia script.jl` — load the `julia-daemon` skill for full CLI usage. The `Pkg` command above is the exception: run them with raw `julia` to bootstrap the project before the daemon can load it.
