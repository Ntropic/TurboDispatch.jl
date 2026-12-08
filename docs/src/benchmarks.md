# Benchmarks

Median warmed ns/call, including the method body. Each cell shows **1 argument / 2 arguments**. Julia 1.13.3, one desktop core, 8,192 values per sweep.

| Types per argument | Julia, abstract vector | Julia, union vector | TurboDispatch, plain union | TurboDispatch, declared union |
|---:|---:|---:|---:|---:|
| 4 | 15.51 / 84.32 | 1.01 / 86.29 | 0.97 (**1.04×**) / 1.80 (**47.9×**) | 1.00 (**1.01×**) / 1.90 (**45.4×**) |
| 8 | 63.36 / 105.50 | 1.50 / 106.89 | 1.72 (**0.87×**) / 2.85 (**37.5×**) | 1.41 (**1.06×**) / 2.94 (**36.4×**) |
| 16 | 68.07 / 157.04 | 2.29 / 161.65 | 2.04 (**1.12×**) / 3.56 (**45.4×**) | 1.92 (**1.19×**) / 3.48 (**46.5×**) |

Speedups are relative to Julia on the same union vector. The declared case uses the union returned by `@dispatchfamily` with default settings.

#### Preparation

Milliseconds to expand the macro and install the dispatcher, before calling it. Each mode starts a fresh Julia process and prepares the one-argument signature first.

| Types per argument | Plain union | Declared union |
|---:|---:|---:|
| 4 | 601 / 51 | 518 / 52 |
| 8 | 554 / 54 | 520 / 54 |
| 16 | 560 / 65 | 513 / 65 |

```sh
julia --project=. benchmark/mixed.jl 16 plain
julia --project=. benchmark/mixed.jl 16 family
```

Run `benchmark/construction.jl` for vector construction and insertion, and `benchmark/partial.jl` for refinement.
