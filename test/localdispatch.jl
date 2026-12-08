module LocalDispatchTests
using Test, TurboDispatch

abstract type Term end
struct A <: Term end
struct B <: Term end
@dispatchfamily Term

combine(::A, ::B, x::Int) = x + 1
combine(::A, ::B, x::Float64) = x + 0.5
combine(::B, ::A, x) = x
const prepared = @turbodispatch combine(::Term, ::Term, ::Any)

function bubblepair(terms::DispatchVector{V}, f::F, extra) where {V,F}
    left, right = terms[1], terms[2]
    @turbodispatch result = f(left::V, right::V, extra)
    result
end

function explicitunion(terms::DispatchVector{V}, f, extra) where V
    @turbodispatch result = f(terms[1]::V, terms[2]::V, extra::Union{Int,Float64}) inline=:noinline
    result
end

alternate(::A, ::B, x) = -x
combine(::A, ::B) = 0
combine(::A, ::B, x::Int, y::Float64) = x + y
const preparedsplat = @turbodispatch combine(::Term, ::Term, ::Int, ::Float64)
function splatcall(terms::DispatchVector{V}, f, args...) where V
    @turbodispatch result = f(terms[1]::V, terms[2]::V, args...)
    result
end
altcall(terms, x) = bubblepair(terms, alternate, x)
forwardedunion(terms, integer) = bubblepair(terms, combine, integer ? 3 : 3.0)
shadowed(terms, combine, Term) = (@turbodispatch result = combine(terms[1]::Term, terms[2]::Term, 3))

@testset "local dispatch and forwarded arguments" begin
    terms = append!(DispatchVector{Term}(), (A(), B()))
    @test (@inferred bubblepair(terms, combine, 3)) == 4
    @test (@inferred bubblepair(terms, combine, 3.0)) == 3.5
    @test forwardedunion(terms, true) === 4
    @test forwardedunion(terms, false) === 3.5
    @test TurboDispatch.operation(Tuple{Term,Term,Any}, combine, Val(:auto)) === prepared
    @test explicitunion(terms, combine, 3.0) == 3.5
    @test altcall(terms, 3) == -3
    @test shadowed(terms, alternate, Term) == -3
    @test_throws TypeError shadowed(terms, alternate, Union{B,Missing})
    @test splatcall(terms, combine) === 0
    @test splatcall(terms, combine, 3) === 4
    @test (@inferred splatcall(terms, combine, 3, 0.5)) === 3.5
    @test TurboDispatch.operation(Tuple{Term,Term,Int,Float64}, combine, Val(:auto)) === preparedsplat
    seen = Symbol[]
    record(label, x) = (push!(seen, label); x)
    @test (@turbodispatch result = combine(record(:left, A())::Term,
        record(:right, B())::Term, record(:first, (3,))..., record(:second, (0.5,))...)) === 3.5
    @test seen == [:left, :right, :first, :second]
end

const Selected = Union{A,B}
mixed(::A, x::Int) = x
mixed(::A, x::Float64) = -x
const selective = @turbodispatch mixed(::Dispatch{Selected}, ::Union{Int,Float64})
const ordinary = @turbodispatch mixed(::A, ::Int)
@test selective(A(), 2) === 2
@test selective(A(), 2.0) === -2.0
@test_throws TypeError selective(A(), "unexpected")
@test ordinary(A(), 2) === 2
@test (@turbodispatch result = mixed(A()::A, 2::Int)) === 2
@test (@turbodispatch result = mixed((A(),)..., 2.0::Dispatch{Union{Int,Float64}})) === -2.0
@test TurboDispatch.configurations(Tuple{Selected,Union{Int,Float64}}, Val((1,)))[2] === nothing
end
