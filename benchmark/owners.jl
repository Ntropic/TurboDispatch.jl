using TurboDispatch, Statistics, Random

abstract type Regime end
struct Fast <: Regime end
abstract type AbstractType{R} end
struct TestStruct{R<:Regime} <: AbstractType{R}
    teststructvec::DispatchVector{AbstractType{R}}
end
struct A{R} <: AbstractType{R}
    x::Int
end
mutable struct B{R} <: AbstractType{R}
    x::Int
end
struct ConcreteOwner{V}
    teststructvec::V
end
const FamilyType = AbstractType{Fast}
@dispatchfamily FamilyType
value(x) = x.x
value(::TestStruct) = 0
const dispatched = @turbodispatch value(::FamilyType)

@noinline function copyfirst!(sink, owners)
    @inbounds for i in eachindex(owners)
        sink[i] = owners[i].teststructvec[1]
    end
end
@noinline function sumfirst(owners, f::F) where F
    total = 0
    @inbounds for owner in owners
        total += f(owner.teststructvec[1])::Int
    end
    total
end
function measure(f, n)
    f()
    median(1:9) do _
        start = time_ns()
        runs = 0
        while time_ns()-start < 30_000_000
            f()
            runs += 1
        end
        (time_ns()-start)/(runs*n)
    end
end
function main()
    rng = MersenneTwister(42)
    owners = map(1:8192) do i
        v = DispatchVector{FamilyType}()
        x = rand(rng, (A{Fast}(i), B{Fast}(i), TestStruct{Fast}(DispatchVector{FamilyType}())))
        TestStruct{Fast}(push!(v,x))
    end
    concrete = [ConcreteOwner(o.teststructvec) for o in owners]
    @assert isconcretetype(fieldtype(eltype(concrete),1))
    sink = Vector{FamilyType}(undef,length(owners))
    expected = sum(o -> value(only(o.teststructvec)), owners)
    for group in (concrete, owners)
        copyfirst!(sink, group)
        @assert all(i -> sink[i] === only(owners[i].teststructvec), eachindex(group))
        @assert sumfirst(group,value) == sumfirst(group,dispatched) == expected
        println(eltype(group), " ns/read: ", map(f -> measure(f,length(group)),
            (() -> copyfirst!(sink,group), () -> sumfirst(group,value), () -> sumfirst(group,dispatched))))
    end
end
main()
