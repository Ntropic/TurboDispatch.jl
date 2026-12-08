```@raw html
<h1 class="package-title">
  <img class="package-logo-light" src="assets/turbodispatch-light.svg" alt="TurboDispatch.jl" width="364">
  <img class="package-logo-dark" src="assets/turbodispatch-dark.svg" alt="TurboDispatch.jl" width="364">
</h1>
```

**Binary dispatch trees for faster multiple dispatch in Julia.**

## Install

Install TurboDispatch with Julia’s package manager.

```julia
using Pkg
Pkg.add(url="https://github.com/Ntropic/TurboDispatch.jl")
```

## Basic usage

#### Register a family

Register an abstract type to discover its members and return their union. Both `hot` and `refine` are optional.

```julia
using TurboDispatch

abstract type Item end
struct Count <: Item; n::Int; end
struct Level <: Item; value::Float64; end
struct Phasor <: Item; amplitude::ComplexF64; end
struct Samples{N} <: Item; values::Array{Int,N}; end
const Items = @dispatchfamily Item hot=Count refine=(Samples{N} where {N in 1:2})
```

Register an existing union to configure its dispatch tree.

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

#### Dispatch vectors

`DispatchVector{T}` brings union-like dispatch speed to vectors declared with an abstract family type. You can declare a `DispatchVector{T}` field before the family’s union exists.

```julia
items = DispatchVector{Item}()
push!(items, Count(3))
@turbodispatch result = shift(items[1]::Item, offset::Int)  # 5
```
