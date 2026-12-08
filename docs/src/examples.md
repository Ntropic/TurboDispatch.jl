# User Guide

## Local dispatch

The assignment form accepts local functions and types. Unannotated arguments
are forwarded, including positional splats.

```julia
function bubblepair(terms::DispatchVector{V}, f, args...) where V
    @turbodispatch result = f(terms[1]::V, terms[2]::V, args...)
    return result
end
```

## Family management

#### Register an abstract type

Register an abstract type to discover its members and return their union.

```@example items
using TurboDispatch
abstract type Item end
struct Count <: Item; n::Int; end
struct Level <: Item; value::Float64; end
const InitialItems = @dispatchfamily Item
nothing # hide
```

Use `@dispatchadd` for one new member or `@dispatchupdate` to rescan.

```@example items
@dispatchadd struct Phasor <: Item; amplitude::ComplexF64; end
struct Samples <: Item; values::Vector{Int}; end
@dispatchupdate Item
nothing # hide
```

#### Register a union

Register an existing union to configure its dispatch tree.

```@example items
const Scalars = Union{Count,Level}
@dispatchfamily Scalars hot=Count
nothing # hide
```

Explicit unions can also be used directly, with default settings.

#### Dispatch vectors for abstract families

Declare the field before registering the family. Construct the vector after registration.

```@example recursive
using TurboDispatch
abstract type Node end
struct Leaf <: Node end
struct Branch <: Node
    children::DispatchVector{Node}
end
@dispatchfamily Node
children = DispatchVector{Node}()
push!(children, Leaf())
append!(children, [Leaf()])
arity(::Leaf) = 0
arity(x::Branch) = length(x.children)
parent = Branch(children)
@turbodispatch result = arity(parent.children[1]::Node)
@assert result == 0 # hide
nothing # hide
```

`push!`, `append!`, and indexed assignment check membership. Register all
members before starting readers. Mutating the backing storage directly can
cause undefined behavior.

#### Parametric families

```julia
abstract type Field{R} end
struct Block{N,R} <: Field{R}; values::Array{Float64,N}; end
struct Scalar{R} <: Field{R}; value::Float64; end

@dispatchfamily Fields{R} = Field{R} refine=(Block{N,R} where {N in 1:2})

struct Storage{R}
    items::Vector{Fields{R}}
end
```

The alias inherits the bound on `R`. Use `(Field{R} where R<:Regime)` on the
right-hand side to narrow it. Refinement prepares ranks 1 and 2, with ordinary
Julia dispatch for other ranks.

Bounded expansion registers each concrete combination separately and creates
no union alias. Later bounds may depend on earlier parameters.

```julia
@dispatchfamily (Field{R} where R<:Regime) refine=(Block{N,R} where {N in 1:2})
@dispatchfamily (Item{R,S} where {R<:Regime,S<:Style}) hot=Scalar{R,S}
```

Use `@dispatchupdate Field` to discover new regimes with the saved settings.
Bare `@dispatchupdate` refreshes all roots.

#### Hot paths

Set `hot=Count` to test that type first, or `hot=()` for a balanced tree.

```@example items
@dispatchfamily Item hot=Count
nothing # hide
```

#### Refining an open parameter

Prepare ranks 1 and 2 for vector and matrix methods.

```@example items
const FloatArrays = Array{Float64}
@dispatchfamily FloatArrays refine=(Array{Float64,N} where {N in 1:2})

shape(::Vector{Float64}) = :vector
shape(::Matrix{Float64}) = :matrix
shape(a::FloatArrays) = size(a)

v, m, cube = zeros(3), zeros(2, 3), zeros(2, 3, 4)
map((v, m, cube)) do a
    @turbodispatch result = shape(a::FloatArrays)
end
```

## Defining and calling functions

```@example items
shift(x::Count, k::Int) = x.n + k
shift(x::Level, k::Int) = x.value + k
shift(x::Phasor, k::Int) = x.amplitude + k
shift(x::Samples, k::Int) = x.values .+ k
items = familyunion(Item)[Count(3), Level(5.5)]
k = 2
@turbodispatch result = shift(items[2]::Item, k::Int)
```

```@example items
# Both Item arguments participate in dispatch.
add_offset(x::Item, y::Item, k::Int) = shift(x, k) .+ shift(y, 0)
@turbodispatch result = add_offset(items[1]::Item, items[2]::Item, k::Int)
```

#### Dispatch tree for shift

The hot type `Count` is checked first. This example assumes the other type
addresses sort as `Level`, `Phasor`, `Samples`. A miss calls Julia dispatch.

```julia
# Generated dispatcher for shift(x::Item, offset::Int), shown as an anonymous function
function (x::Item, offset::Int)
    address(T) = UInt(pointer_from_objref(T))
    key = address(typeof(x))
    if key == address(Count)
        return shift(x::Count, offset)
    elseif key <= address(Level)
        key == address(Level) && return shift(x::Level, offset)
    elseif key <= address(Phasor)
        key == address(Phasor) && return shift(x::Phasor, offset)
    else
        key == address(Samples) && return shift(x::Samples, offset)
    end
    return shift(x, offset)
end
```
