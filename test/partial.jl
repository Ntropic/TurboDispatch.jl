module PartialTests
using Test, TurboDispatch
abstract type Item{R} end
struct Block{N,R} <: Item{R}; n::Int; end
struct Scalar{R} <: Item{R}; n::Int; end
const FloatItem=Item{Float64}
@dispatchfamily FloatItem
score(x::Block)=:general
score(x::Block{2,Float64})=:matrix
score(x::Block{4,Float64})=:four
score(x::Scalar)=x.n
combine(x,y)=(score(x),score(y))
combine(::Block{2,Float64},::Block{4,Float64})=:pair
const one=@turbodispatch score(::FloatItem)
const two=@turbodispatch combine(::FloatItem,::FloatItem)
const data=familyunion(FloatItem)[Block{2,Float64}(1),Block{4,Float64}(2),Block{5,Float64}(3),Scalar{Float64}(4)]
verify()=all(one(x)===score(x) for x in data) && all(two(x,y)===combine(x,y) for x in data for y in data)
@test verify()
@dispatchfamily FloatItem refine=(Block{N,Float64} where {N in 1:3})
@test verify()
@dispatchfamily FloatItem refine=(Block{N,Float64} where {N in 1:4})
@test verify()
@test Block{4,Float64} in TurboDispatch.refinedtypes(TurboDispatch.current(FloatItem))
const FloatMembers = familyunion(FloatItem)
const unionone = @turbodispatch score(::FloatMembers)
@test all(unionone(x)===score(x) for x in data)
@test Block{4,Float64} in TurboDispatch.refinedtypes(TurboDispatch.current(FloatMembers))
@enum Side Left Right
struct Grid{N,T,S} <: Item{Int} end
const Grids=Item{Int}
@dispatchfamily Grids refine=(Grid{N,T,S} where {N in 1:3,T in (Int,String),S in (Left,Right)})
grid(::Grid{N,T,S}) where {N,T,S}=(N,T,S)
const g=@turbodispatch grid(::Grids)
@test g(Grid{2,Int,Left}())===(2,Int,Left)
@test g(Grid{:any,Float64,Right}())===(:any,Float64,Right)
@test_throws ArgumentError (@dispatchfamily FloatItem refine=(Block{N,Float64} where {N in Iterators.countfrom(1)}))
end
