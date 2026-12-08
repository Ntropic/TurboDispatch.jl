module ParametricTests
using Test, TurboDispatch

abstract type Item{R} end
struct Block{N,R} <: Item{R} end
struct Scalar{R} <: Item{R} end
@dispatchfamily Items{R} = Item{R} hot=Scalar{R} refine=(Block{N,R} where {N in 1:2})
struct Storage{R}
    items::Vector{Items{R}}
end
score(::Block{N,R}) where {N,R} = N
score(::Block{3,Int}) = :unrefined
score(::Scalar) = :scalar
const byroot = @turbodispatch score(::Item{Int})
const byalias = @turbodispatch score(::Items{Int})
@test familyunion(Item{Int}) === Items{Int}
@test TurboDispatch.dispatchstate(Item{Int}) === TurboDispatch.dispatchstate(Items{Int})
@test Tuple(TurboDispatch.hottypes(TurboDispatch.dispatchstate(Items{Int}))) === (Scalar{Int},)
@test Block{2,Int} in TurboDispatch.refinedtypes(TurboDispatch.dispatchstate(Items{Int}))
data = Storage{Int}(Items{Int}[Block{1,Int}(),Block{2,Int}(),Block{3,Int}(),Scalar{Int}()])
@test map(byroot,data.items) == map(byalias,data.items) == [1,2,:unrefined,:scalar]

abstract type Regime end
abstract type Active <: Regime end
struct Fast <: Active end
struct Slow <: Regime end
abstract type Bounded{R<:Regime} end
struct Entry{R<:Regime} <: Bounded{R} end
@dispatchfamily Inherited{R} = Bounded{R}
@test Inherited{Slow} === Entry{Slow}
@test_throws TypeError Inherited{Int}
@dispatchfamily Narrow{R} = (Bounded{R} where {R<:Active})
@test Narrow{Fast} === Entry{Fast}
@test_throws TypeError Narrow{Slow}

struct FastOnly <: Bounded{Fast} end
@test_throws ArgumentError @eval @dispatchfamily Unsupported{R} = Bounded{R}
@test (@dispatchfamily Bounded{Fast}) === Union{Entry{Fast},FastOnly}
@test familyunion(Bounded{Fast}) === Union{Entry{Fast},FastOnly}
end
