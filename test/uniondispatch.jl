module UnionDispatchTests
using Test
const ARGS=["8"]
include(joinpath(@__DIR__,"..","benchmark","mixed.jl"))

# A dynamically dispatched outer wrapper used to box every two-argument call
# once the union grew beyond four members. Exercise the actual public forms.
@testset "mixed union binary dispatch" begin
    xs=Family[make(T,i,i+1) for (i,T) in enumerate(members)]
    ys=repeat(xs;inner=length(xs))
    xs=repeat(xs;outer=length(xs))
    expected=loop(binary,xs,ys)
    for f in (runtwo,fasttwo)
        @test loop(f,xs,ys)===expected
        @test (@allocated loop(f,xs,ys))==0
    end
end
end
