module UnsupportedTests
using TurboDispatch, Test
struct A end
struct B end
struct C end
const U = Union{A,B,C}
@unsupported function combine(x::U, y::U)
    throw(ArgumentError("unsupported $(typeof(x)), $(typeof(y))"))
end
combine(::A, ::B) = 2
const inlinecall = @turbodispatch combine(::U, ::U)
const outlined = @turbodispatch combine(::U, ::U) inline=:noinline
const forced = @turbodispatch combine(::U, ::U) inline=:inline

@testset "shared unsupported method and call-site inlining" begin
    @test inlinecall !== outlined
    @test forced !== inlinecall && forced !== outlined
    @test inlinecall === (@turbodispatch combine(::U, ::U) inline=:auto)
    @test outlined === (@turbodispatch combine(::U, ::U) noinline=true)
    @test (@turbodispatch result = combine(A()::U, B()::U) inline=:inline) == 2
    for dispatch in (inlinecall, outlined, forced)
        @test dispatch(A(), B()) == 2
        @test_throws ArgumentError("unsupported $A, $C") dispatch(A(), C())
        @test_throws ArgumentError dispatch(B(), B())
    end
    signature = Tuple{U,U}
    for mode in (:auto, :inline, :noinline)
        entry = TurboDispatch.kernel(signature, TurboDispatch.configurations(signature), combine, Val(mode))
        lowered = only(code_lowered(entry, Tuple{A,B}))
        @test count("unsupportedcall", sprint(show, lowered)) == 1
        for (hint, flag) in ((:inline, Base.Compiler.IR_FLAG_INLINE), (:noinline, Base.Compiler.IR_FLAG_NOINLINE))
            @test any(bits -> !iszero(bits & flag), lowered.ssaflags) == (mode === hint)
        end
    end
end

combine(::B, ::B) = 3
@test inlinecall(B(), B()) == outlined(B(), B()) == forced(B(), B()) == 3
end
