using TurboDispatch, Random, Statistics
const N=parse(Int,first(ARGS))
const configured=length(ARGS)>1 && ARGS[2]=="family"
abstract type AuditItem end
struct Bits{K} <: AuditItem
    a::Int
    b::Int
end
struct RefItem{K} <: AuditItem
    a::Int
    b::Base.RefValue{Int}
end
mutable struct Mut{K} <: AuditItem
    a::Int
    b::Int
end
mutable struct MutRef{K} <: AuditItem
    a::Int
    b::Base.RefValue{Int}
end
fieldb(x::Union{RefItem,MutRef})=x.b[]
fieldb(x::Union{Bits,Mut})=x.b
make(::Type{T},a,b) where T<:Union{Bits,Mut}=T(a,b)
make(::Type{T},a,b) where T<:Union{RefItem,MutRef}=T(a,Ref(b))
const choices=(Bits,RefItem,Mut,MutRef)
const members=ntuple(i->choices[mod1(i,4)]{i},N)
const Mixed=Union{members...}
const Family=configured ? (@dispatchfamily Mixed) : Mixed

# Inputs are generated so both operations compute precisely the same result at every index.
for (i,X) in enumerate(members)
    @eval @inline unary(x::$X) = xor(x.a+$i, fieldb(x))
    for (j,Y) in enumerate(members)
        @eval @inline binary(x::$X,y::$Y) = xor(x.a+$i, fieldb(y)+$j)
    end
end


const preparationone=@elapsed @eval const runone=@turbodispatch unary(::Family)
const preparationtwo=@elapsed @eval const runtwo=@turbodispatch binary(::Family,::Family)
@inline fastone(x)=(@turbodispatch result=unary(x::Family))
@inline fasttwo(x,y)=(@turbodispatch result=binary(x::Family,y::Family))
@noinline function loop(f::F,xs) where F
    s=0
    @inbounds for x in xs; s+=f(x)::Int; end
    s
end
@noinline function loop(f::F,xs,ys) where F
    s=0
    @inbounds for i in eachindex(xs,ys); s+=f(xs[i],ys[i])::Int; end
    s
end
function compare(f::F,args,expected) where F
    @assert loop(f,args...)===expected
    bytes=@allocated loop(f,args...)
    samples=map(1:7) do _
        start=time_ns()
        count=0
        elapsed=0
        while elapsed<20_000_000
            loop(f,args...)===expected || error("incorrect result")
            count+=1
            elapsed=time_ns()-start
        end
        elapsed/(count*length(first(args)))
    end
    label=f in (unary,binary) ? "Julia" : f in (fastone,fasttwo) ? "TurboDispatch call site" : "prepared"
    storage=eltype(first(args))===AuditItem ? "abstract" : "union"
    println(N," ",length(args)," ",label," ",storage," ns/call=",median(samples)," bytes/sweep=",bytes)
end
function main()
    println(N," ",configured ? "family" : "plain"," preparation ms=",1000preparationone," / ",1000preparationtwo)
    n=8192
    rng=MersenneTwister(42)
    ix,iy=ntuple(_->rand(rng,1:N,n),2)
    a,b=rand(rng,Int,n),rand(rng,Int,n)
    xs=Family[make(members[ix[k]],a[k],b[k]+iy[k]) for k in 1:n]
    ys=Family[make(members[iy[k]],a[k],b[k]) for k in 1:n]
    expected=sum(xor.(a.+ix,b.+iy))
    abstractxs,abstractys=Vector{AuditItem}(xs),Vector{AuditItem}(ys)
    compare(unary,(abstractxs,),expected)
    compare(binary,(abstractxs,abstractys),expected)
    for f in (unary,fastone,runone); compare(f,(xs,),expected); end
    for f in (binary,fasttwo,runtwo); compare(f,(xs,ys),expected); end
end
abspath(PROGRAM_FILE)==(@__FILE__) && main()
