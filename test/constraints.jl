module ConstraintTests
using TurboDispatch, Test

struct A end
struct B end
const U = Union{A,B}
@unsupported pair(x::U, y::U) = (:rejected, typeof(x), typeof(y))
pair(::A, ::A) = :aa
pair(::B, ::B) = :bb
pair(::A, ::B) = :ab

const checks = Ref(0)
function compatible(T, S)
    checks[] += 1
    T === S || (T === A && S === B)
end

const filtered = @turbodispatch pair(::U, ::U) supported=compatible inline=:noinline
const diagonal = @turbodispatch (pair(::T, ::T) where T<:U)
const both = @turbodispatch (pair(::T, ::T) where T<:U) supported=compatible

@testset "dispatch constraints" begin
    prepared = checks[]
    @test prepared > 0
    @test filtered(A(), B()) === :ab
    @test filtered(B(), A()) === (:rejected, B, A)
    for dispatch in (diagonal, both)
        @test dispatch(A(), A()) === :aa
        @test dispatch(B(), B()) === :bb
        @test dispatch(A(), B()) === (:rejected, A, B)
    end
    @test checks[] == prepared
    @test (@turbodispatch result = (pair(A()::T, B()::T) where T<:U)) === (:rejected, A, B)
end

plain(x, y) = :ok
const constrainedplain = @turbodispatch (plain(::T, ::T) where T<:U)
@test_throws ArgumentError constrainedplain(A(), B())

quad(a, b, c, d) = :ok
const grouped = @turbodispatch (quad(::T, ::S, ::T, ::S) where {T<:U,S<:U})
@test grouped(A(), B(), A(), B()) === :ok
@test_throws ArgumentError grouped(A(), B(), A(), A())

struct Block{N} end
const WithBlocks = Union{A,Block}
@unsupported blockpair(x::WithBlocks, y::WithBlocks) = :rejected
blockpair(::Block{N}, ::Block{M}) where {N,M} = :blocks
same(T, S) = T === S
const openfiltered = @turbodispatch blockpair(::WithBlocks, ::WithBlocks) supported=same
@test openfiltered(Block{1}(), Block{1}()) === :blocks
@test openfiltered(Block{1}(), Block{2}()) === :rejected

localpair(a, b, extra...) = (@turbodispatch result = (plain(a::T, b::T, extra...) where T<:U))
plain(x, y, z) = z
@test localpair(A(), A(), 7) === 7

abstract type Item end
struct Initial <: Item end
@dispatchfamily Item
itempair(a::Item, b::Item) = typeof(a)
const itemdispatch = @turbodispatch (itempair(::T, ::T) where T<:Item) supported=same
@dispatchadd struct Added <: Item end
@test itemdispatch(Added(), Added()) === Added
@test_throws ArgumentError itemdispatch(Initial(), Added())
end
