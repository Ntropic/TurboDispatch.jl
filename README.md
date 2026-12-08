<picture>
  <source media="(prefers-color-scheme: dark)" srcset="Logo/TurboDispatch-dark.svg">
  <img alt="TurboDispatch.jl" src="Logo/TurboDispatch-light.svg" width="364">
</picture>

[![License: MIT](https://img.shields.io/badge/License-MIT-blue)](LICENSE)
[![Julia 1.13.3+](https://img.shields.io/badge/Julia-1.13.3%2B-9558B2)](Project.toml)
[![Documentation](https://img.shields.io/badge/docs-dev-blue.svg)](https://ntropic.github.io/TurboDispatch.jl/dev/)
[![Tests](https://github.com/Ntropic/TurboDispatch.jl/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/Ntropic/TurboDispatch.jl/actions/workflows/ci.yml)

**Binary dispatch trees for faster multiple dispatch in Julia.**




| Types per argument | Native Julia | TurboDispatch  |
|---:|---:|---:|
| 4x4 | 86.29 ns | 1.80 ns (**47.9×**) |
| 8x8 | 106.89 ns | 2.85 ns (**37.5×**) |
| 16x16 | 161.65 ns | 3.56 ns (**45.4×**) |

Measured with Julia 1.13.3 on Ryzen7 7950X. [Benchmark details](docs/src/benchmarks.md)

## Installation

Install TurboDispatch with Julia’s package manager.

```julia
using Pkg
Pkg.add(url="https://github.com/Ntropic/TurboDispatch.jl")
```

## Basic usage

#### Register a family

Register a `@dispatchfamily` from an abstract type (`Item`) and create a union (`Items`) from its subtypes. 

```julia
using TurboDispatch

abstract type Item end
struct Count <: Item; n::Int; end
struct Level <: Item; value::Float64; end
struct Phasor <: Item; amplitude::ComplexF64; end
struct Samples{N} <: Item; values::Array{Int,N}; end
const Items = @dispatchfamily Item hot=Count refine=(Samples{N} where {N in 1:2})
```
Dispatchfamilies have two additional but optional parameters, `hot` to create fast paths for the most common elements in the union and `refine` to expand the dispatch tree for selected subtypes.

You can also register an existing union to configure its dispatch tree.
```julia
const Scalars = Union{Count,Level}
@dispatchfamily Scalars hot=Count
```

#### Dispatch Function

Define the methods and annotate the union argument at the call site.

```julia
shift(x::Count, offset::Int) = x.n + offset
shift(x::Level, offset::Int) = x.value + offset
shift(x::Phasor, offset::Int) = x.amplitude + offset
shift(x::Samples, offset::Int) = x.values .+ offset

offset = 2
item = Samples([1, 2, 3])
@turbodispatch result = shift(item::Items, offset::Int)  # [3, 4, 5]
```

Save the dispatcher under its own name for repeated calls.

```julia
const shiftfast = @turbodispatch shift(::Items, ::Int)
shiftfast(item, offset)  # [3, 4, 5]
```

#### Dispatch vectors

`DispatchVector{T}` brings union-like dispatch speed to vectors declared with an abstract family type. You can declare a `DispatchVector{T}` field before the family’s union exists.

```julia
items = DispatchVector{Item}()
push!(items, Count(3))
@turbodispatch result = shift(items[1]::Item, offset::Int)  # 5
```

## Author

Michael Schilling (Ntropic)
