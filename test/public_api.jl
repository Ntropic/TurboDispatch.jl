module PublicTests
using Test, TurboDispatch
@dispatchfamily abstract type Item end
@test familyunion(Item) === Union{}
struct Count <: Item; n::Int; end
mutable struct Sample <: Item; n::Int; end
const Scalars = Union{Count,Sample}
shift(x::Item,n) = x.n+n
shift(x::Sample,n) = (x.n+n)*1.5
pair(x,n,y) = (shift(x,n),shift(y,n))
const direct = @turbodispatch pair(::Scalars,::Int,::Scalars)
@test TurboDispatch.current(Scalars) === nothing
@test direct(Count(1),2,Sample(2)) === (3,6.0)
@test (@dispatchfamily Item hot=Count) === Scalars
@test Tuple(TurboDispatch.hottypes(TurboDispatch.current(Scalars))) === (Count,)
@test direct(Count(1),2,Sample(2)) === (3,6.0)
const initial = familyunion(Item)[Count(1),Sample(2)]
const run = @turbodispatch pair(::Item,offset::Int,::Item)
call(x,y) = (@turbodispatch result = pair(x::Item,2::Int,y::Item))
@testset "ordinary values and union storage" begin
    @test initial isa Vector{Scalars}
    @test familyunion(Scalars)===Scalars
    @test (@inferred familyunion(Item))===Scalars
    s=Sample(3)
    push!(initial,s)
    @test last(initial)===s
    for x in initial, y in initial
        @test run(x,2,y)===call(x,y)===pair(x,2,y)
    end
    @test_throws TypeError run(5,2,first(initial))
    @test run===(@turbodispatch pair(::Item,::Int,::Item))
    @test_throws ArgumentError familyunion(String)
end
@dispatchadd struct Level <: Item; n::Float64; end
@dispatchfamily Item hot=(Level,)
@test familyunion(Item)===Union{Sample,Count,Level}
@test familyunion(Scalars)===eltype(initial)===Scalars
@test call(Level(1.5),Sample(4))===pair(Level(1.5),2,Sample(4))
struct Extra <: Item; n::Int; end
@test call(Extra(3),Extra(4))===pair(Extra(3),2,Extra(4))
@dispatchupdate
@test Extra <: familyunion(Item)
@test_throws ArgumentError (@dispatchfamily Item hot=(String,))
@test !(isdefined(TurboDispatch,:TaggedArg) || isdefined(TurboDispatch,:tagged) || isdefined(TurboDispatch,:raw))
shift(x::Extra,n)=(:extra,n)
@test call(Extra(3),Count(4))===((:extra,2),6)
calls=Ref(0)
value()=(calls[]+=1; Count(3))
@turbodispatch answer=shift(value()::Item,2::Int)
@test (answer,calls[])==(5,1)
end
