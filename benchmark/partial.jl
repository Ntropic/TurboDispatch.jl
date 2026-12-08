using TurboDispatch, Statistics
abstract type Item{R} end
struct Block{N,R} <: Item{R}; value::Int; end
struct Scalar{R} <: Item{R}; value::Int; end
const FloatItem=Item{Float64}
@dispatchfamily FloatItem
score(x::Block{N}) where N=x.value+N
score(x::Block{2})=2x.value
score(x::Scalar)=x.value
const run=@turbodispatch score(::FloatItem)
const values=familyunion(FloatItem)[Block{2,Float64}(1),Block{4,Float64}(2),Scalar{Float64}(3)]
@noinline total(f::F,xs) where F=sum(f,xs)
function report(label)
    expected=total(score,values)
    @assert total(run,values)==expected
    for f in (score,run)
        samples=map(1:7) do _
            start=time_ns()
            for _ in 1:10000
                total(f,values)==expected || error("incorrect result")
            end
            (time_ns()-start)/30000
        end
        println(label," ",f===score ? "Julia" : "TurboDispatch"," ns/call=",median(samples))
    end
end
report("open")
@dispatchfamily FloatItem refine=(Block{N,Float64} where {N in 1:3})
report("ranks 1:3")
@dispatchfamily FloatItem refine=(Block{N,Float64} where {N in 1:4})
report("ranks 1:4")
