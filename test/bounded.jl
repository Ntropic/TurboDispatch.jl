module BoundedTests
using TurboDispatch, Test

abstract type Regime end
abstract type Intermediate <: Regime end
struct First <: Intermediate end
struct Second <: Regime end
abstract type Item{R} end
struct Storage{R<:Regime}
    items::DispatchVector{Item{R}}
end
struct Block{N,R} <: Item{R} end
struct Scalar{R} <: Item{R} end
struct Special <: Item{First} end

@dispatchfamily (Item{R} where R<:Regime)
@test Special <: familyunion(Item{First})
@test !(Special <: familyunion(Item{Second}))
@test_throws ArgumentError familyunion(Item{Intermediate})
@dispatchfamily (Item{R} where R<:Regime) hot=Scalar{R} refine=(Block{N,R} where {N in 1:2})

score(::Block) = :general
score(::Block{2,R}) where R = :two
score(::Block{5,R}) where R = :five
const firstscore = @turbodispatch score(::Item{First})
const secondscore = @turbodispatch score(::Item{Second})

@testset "bounded family expansion" begin
    for (R, dispatch) in ((First, firstscore), (Second, secondscore))
        state = TurboDispatch.current(Item{R})
        @test Tuple(TurboDispatch.hottypes(state)) == (Scalar{R},)
        @test Set(TurboDispatch.refinedtypes(state)) == Set((Block{1,R}, Block{2,R}))
        storage = Storage{R}(DispatchVector{Item{R}}())
        append!(storage.items, (Block{1,R}(), Block{2,R}(), Block{5,R}()))
        @test map(dispatch, storage.items) == [:general, :two, :five]
    end
end

abstract type Style end
struct Dense <: Style end
struct Sparse <: Style end
abstract type PairItem{R,S} end
struct PairStorage{R,S}
    items::DispatchVector{PairItem{R,S}}
end
struct PairBlock{N,R,S} <: PairItem{R,S} end
struct PairScalar{R,S} <: PairItem{R,S} end
struct Exclusive <: PairItem{First,Dense} end
@dispatchfamily (PairItem{R,S} where {R<:Regime,S<:Style}) hot=PairScalar{R,S} refine=(PairBlock{N,R,S} where {N in 1:2})
score(::PairBlock) = :general
score(::PairBlock{2,R,S}) where {R,S} = :two
score(::PairBlock{5,R,S}) where {R,S} = :five
@testset "two bounded parameters" begin
    for R in (First,Second), S in (Dense,Sparse)
        F = PairItem{R,S}
        @test (Exclusive <: familyunion(F)) == (R === First && S === Dense)
        state = TurboDispatch.current(F)
        @test Tuple(TurboDispatch.hottypes(state)) == (PairScalar{R,S},)
        @test Set(TurboDispatch.refinedtypes(state)) == Set((PairBlock{1,R,S}, PairBlock{2,R,S}))
        storage = PairStorage{R,S}(DispatchVector{F}())
        push!(storage.items, PairBlock{5,R,S}())
        @test only(storage.items) isa PairBlock{5,R,S}
    end
    run = @turbodispatch score(::PairItem{Second,Sparse})
    @test [run(PairBlock{n,Second,Sparse}()) for n in (1,2,5)] == [:general,:two,:five]
end

abstract type Mode{R} end
struct FirstMode <: Mode{First} end
struct SecondMode <: Mode{Second} end
abstract type Triple{R,S,M,T} end
struct Entry{R,S,M,T} <: Triple{R,S,M,T} end
@dispatchfamily ((Triple{R,S,M,Int} where M<:Mode{R}) where {R<:Regime,S<:Style})
@testset "dependent bounds and a fixed argument" begin
    for (R,M) in ((First,FirstMode),(Second,SecondMode)), S in (Dense,Sparse)
        @test familyunion(Triple{R,S,M,Int}) === Entry{R,S,M,Int}
    end
    @test_throws ArgumentError familyunion(Triple{Second,Dense,FirstMode,Int})
    @test_throws ArgumentError familyunion(Triple{First,Dense,FirstMode,String})
end

const olditems = DispatchVector{PairItem{First,Dense}}()
@dispatchadd struct Extra{R,S} <: PairItem{R,S} end
struct Third <: Intermediate end
struct ThirdMode <: Mode{Third} end
@dispatchupdate PairItem
@testset "targeted bounded update" begin
    @test_throws ArgumentError push!(olditems, Extra{First,Dense}())
    @test Extra{First,Dense} <: familyunion(PairItem{First,Dense})
    for S in (Dense,Sparse)
        F = PairItem{Third,S}
        @test Extra{Third,S} <: familyunion(F)
        @test Tuple(TurboDispatch.hottypes(TurboDispatch.current(F))) == (PairScalar{Third,S},)
        @test Set(TurboDispatch.refinedtypes(TurboDispatch.current(F))) == Set((PairBlock{1,Third,S}, PairBlock{2,Third,S}))
        @test only(push!(DispatchVector{F}(), Extra{Third,S}())) isa Extra{Third,S}
    end
    @test_throws ArgumentError familyunion(Item{Third})
end
struct NewStyle <: Style end
@dispatchupdate
@testset "global bounded update" begin
    @test PairBlock{1,Third,NewStyle} <: familyunion(PairItem{Third,NewStyle})
    @test familyunion(Triple{Third,NewStyle,ThirdMode,Int}) === Entry{Third,NewStyle,ThirdMode,Int}
    @test Scalar{Third} in TurboDispatch.hottypes(TurboDispatch.current(Item{Third}))
    dispatch = @turbodispatch score(::Item{Third})
    @test dispatch(Block{5,Third}()) === :five
end
end
