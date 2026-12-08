module VectorTests
using TurboDispatch, Test
abstract type Node end
struct Leaf <: Node end
struct Numbered{N} <: Node
    value::Int
end
mutable struct Branch <: Node
    children::DispatchVector{Node}
end
@dispatchfamily Node
const original = DispatchVector{Node}()
@dispatchadd struct Added <: Node end

@testset "family vectors" begin
    @test_throws ArgumentError DispatchVector{String}()
    nodes = DispatchVector{Node}()
    @test eltype(nodes) === Node
    @test_throws ArgumentError nodes.values
    @test isconcretetype(fieldtype(Branch, :children))
    @test isempty(propertynames(nodes))
    @test_throws ArgumentError push!(original, Added())
    @test only(push!(nodes, Added())) === Added()
    empty!(nodes)
    branch = Branch(nodes)
    append!(nodes, (Leaf(), Numbered{4}(3), branch))
    GC.gc()
    @test nodes[3] === branch
    @test nodes[2] === Numbered{4}(3)
    @test_throws ArgumentError push!(nodes, 1)
    @test length(nodes) == 3
    bits = DispatchVector{Union{Leaf,Numbered{4}}}()
    sizehint!(bits, 8)
    push!(bits, Leaf())
    @test bits[1] === Leaf()
    bits[1] = Numbered{4}(9)
    @test only(bits) === Numbered{4}(9)
    @test_throws BoundsError bits[2]
    @test isempty(empty!(bits))
    for i in 1:100
        push!(bits, isodd(i) ? Leaf() : Numbered{4}(i))
    end
    sizehint!(bits, 1000)
    @test all(i -> bits[i] === (isodd(i) ? Leaf() : Numbered{4}(i)), eachindex(bits))
    @test_throws ArgumentError push!(bits, branch)
    singletons = DispatchVector{Union{Leaf,Added}}()
    append!(singletons, (Leaf(), Added(), Leaf()))
    sizehint!(singletons, 32)
    @test Tuple(singletons) === (Leaf(), Added(), Leaf())
    @test append!(singletons, singletons) === singletons
    @test Tuple(singletons) === (Leaf(), Added(), Leaf(), Leaf(), Added(), Leaf())
    @test_throws ArgumentError append!(original, [Added()])
    @test isempty(original)
    @test append!(original, [Leaf()]) === original
    @test_throws ArgumentError setindex!(original, Added(), 1)
    @test only(original) === Leaf()
    @test append!(nodes, original) === nodes
    @test last(nodes) === Leaf()
    @test append!(nodes, (Added() for _ in 1:2)) === nodes
    @test last(nodes) === Added()
    @test sizehint!(nodes, 20; shrink=false) === nodes
end
end
