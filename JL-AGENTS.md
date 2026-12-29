# Code execution

- For evaluating or running Julia code, use `jld` instead of raw `julia -e` / `julia script.jl` — load the `julia-daemon` skill for full CLI usage.
- To install project dependencies (use `--no-revise` first so Revise does not try to load before the project manifest is instantiated, then restart with `--revise` since `--no-revise` is persisted on the daemon):

```sh
jld --idle-timeout=2h --no-revise eval 'using Pkg; Pkg.instantiate(); Pkg.precompile()'
jld restart --revise
```

- Do not revert, `git checkout`, or delete pre-existing `Project.toml` or `Manifest.toml` files or modifications (including `test/Project.toml` and `test/Manifest.toml`) that are already present in `git status` when the task starts — the verifier may depend on them offline.
