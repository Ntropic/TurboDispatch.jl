module PrecompileFixture
using TurboDispatch
abstract type Item end
struct First <: Item; n::Int; end
struct Second <: Item; n::Int; end
@dispatchfamily Item
f(x::Item)=x.n
f(x::Second)=-x.n
const run=@turbodispatch f(::Item)
check(xs)=sum(run,xs)
precompile(check,(Vector{Union{First,Second}},))
abstract type Regime end
abstract type ParamItem{R} end
struct Scalar{R} <: ParamItem{R} end
@dispatchfamily (ParamItem{R} where R<:Regime) hot=Scalar{R}
end
