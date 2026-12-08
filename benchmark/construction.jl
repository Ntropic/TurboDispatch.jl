# julia --project=. benchmark/construction.jl 4 both direct
include("run.jl")
const Input = familyunion(Item)
@noinline function buildempty!(outputs)
    for i in eachindex(outputs)
        outputs[i] = Input[]
    end
    length(outputs)
end
@noinline function fillitems!(out,src)
    empty!(out)
    for x in src
        push!(out,x)
    end
    length(out)
end
function construction()
    rng=MersenneTwister(42)
    n=8192
    src=Input[TYPES[i](ntuple(_->rand(rng,Int),i)) for i in rand(rng,1:N,n)]
    outputs=Vector{Vector{Input}}(undef,n)
    measure("empty union vector",()->buildempty!(outputs),n,n)
    reserved=sizehint!(Input[],n)
    measure("push",()->fillitems!(reserved,src),n,n)
    measure("build and fill",()->fillitems!(sizehint!(Input[],n),src),n,n)
    @assert reserved==src
end
construction()
