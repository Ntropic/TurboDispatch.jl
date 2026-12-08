using TurboDispatch, Statistics, Random
abstract type Node end
struct Leaf <: Node; x::Int; end
struct PairLeaf <: Node; x::Int; y::Int; end
mutable struct Branch <: Node; x::Int; children::DispatchVector{Node}; end
const Bits=Union{Leaf,PairLeaf}
const Mixed=@dispatchfamily Node
const Refs=Union{Branch,Base.RefValue{Int}}
value(x)=x.x
value(x::Ref)=x[]
const nodevalue = @turbodispatch value(::Node)
@noinline function empties!(sink,ctor::Type{C}) where C
    for i in eachindex(sink)
        sink[i]=ctor()
    end
end
@noinline function fillvalues!(out,src)
    empty!(out)
    for x in src
        push!(out,x)
    end
end
@noinline function reads(v, f::F=value) where F
    s=0
    @inbounds for i in eachindex(v)
        s+=f(v[i])::Int
    end
    s
end
function measure(f,n)
    f()
    samples=map(1:7) do _
        start=time_ns()
        runs=0
        while time_ns()-start<20_000_000
            f()
            runs+=1
        end
        (time_ns()-start)/(runs*n)
    end
    round(median(samples);digits=2)
end
@noinline function readchildren(branch::Branch, f::F) where F
    children = branch.children
    s = 0
    @inbounds for i in eachindex(children)
        s += f(children[i])::Int
    end
    s
end
@noinline readbatch(branch::Branch, f::F) where F = reads(branch.children, f)::Int
@noinline function copyitems!(sink, v)
    @inbounds for i in eachindex(v)
        sink[i] = v[i]
    end
end
function report(ctor::Type{C},src; dispatch=nothing) where C
    n=length(src)
    v=sizehint!(ctor(),n)
    sink=Vector{typeof(v)}(undef,n)
    fillvalues!(v,src)
    @assert all(v[i]===src[i] for i in eachindex(v))
    @assert reads(v)==sum(value,src)
    println((measure(()->empties!(sink,ctor),n),measure(()->fillvalues!(v,src),n),measure(()->reads(v),n)))
    if dispatch !== nothing
        items = Vector{Node}(undef,n)
        copyitems!(items,v)
        @assert all(items[i] === src[i] for i in eachindex(src))
        println("getindex into preallocated output: ", measure(()->copyitems!(items,v),n))
        @assert reads(v,dispatch)==reads(v)
        println("read with @turbodispatch: ", measure(()->reads(v,dispatch),n))
    end
end
function main()
    rng=MersenneTwister(42)
    b=Branch(3,DispatchVector{Node}())
    for (F,U,values) in ((Bits,Bits,(Leaf(1),PairLeaf(2,3))),(Node,Mixed,(Leaf(1),PairLeaf(2,3),b)),(Refs,Refs,(b,Ref(4))))
        src=U[rand(rng,values) for _ in 1:8192]
        println(F," union / DispatchVector: empty, push, read ns")
        if F === Node
            for ctor in (Vector{U},DispatchVector{U},Vector{F},DispatchVector{F})
                println(ctor)
                report(ctor,src; dispatch=nodevalue)
            end
            parent = Branch(0, DispatchVector{Node}())
            append!(parent.children, src)
            for scan in (readchildren, readbatch), f in (value, nodevalue)
                @assert scan(parent, f) == sum(value, src)
                println((scan, f, measure(() -> scan(parent, f), length(src))))
            end
        else
            report(Vector{U},src)
            report(DispatchVector{F},src)
        end
    end
end
main()
