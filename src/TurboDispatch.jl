module TurboDispatch

using InteractiveUtils: subtypes
export familyunion, @dispatchfamily, @dispatchadd, @dispatchupdate, @turbodispatch
export DispatchVector
export @unsupported

struct Family{Members,Hot,Refined} end
members(::Family{M}) where M = M.parameters
hottypes(::Family{M,H}) where {M,H} = H.parameters
refinedtypes(::Family{M,H,R}) where {M,H,R} = R.parameters
@generated memberunion(::Family{M}) where M = QuoteNode(Union{M.parameters...})

# Publishing a more specific method invalidates callers using the previous
# snapshot. No generated tree reads a mutable registry or embeds a value tag.
const registrylock = ReentrantLock()
snapshot(::Type, ::Val, state) = state
@inline current(A) = snapshot(A,Val(1),nothing)
parametricstate(::Type) = nothing
@inline familystate(A) = snapshot(A,Val(1),parametricstate(A))

"""
    familyunion(A)

- Input — a declared family type.
- Output — the union of its currently registered members.
"""
function familyunion(A::Type)
    state = familystate(A)
    state === nothing && throw(ArgumentError("declare $A with @dispatchfamily first"))
    memberunion(state)
end

function aliasmember(member, root, parameter)
    variables = TypeVar[]
    body = member
    while body isa UnionAll
        push!(variables,body.var)
        body = body.body
    end
    parent = supertype(body)
    while parent.name !== root.body.name
        parent = supertype(parent)
    end
    regime = only(parent.parameters)
    regime in variables && regime.lb === Union{} && parameter.ub <: regime.ub ||
        throw(ArgumentError("member $member does not span the parameter of $root. Declare that regime with @dispatchfamily separately"))
    rest = filter(v->v !== regime,variables)
    # Put the regime binder first, then instantiate it with the alias parameter.
    UnionAll(regime,foldr(UnionAll,rest;init=body)){parameter}
end

function definealias(mod,root,settings)
    root isa UnionAll && root.body isa DataType && isabstracttype(root) &&
        only(root.body.parameters) === root.var ||
        throw(ArgumentError("expected an abstract family with one open parameter"))
    ms = leaves(root)
    isempty(ms) && throw(ArgumentError("the family has no members"))
    U = UnionAll(root.var,Union{map(M->aliasmember(M,root,root.var),ms)...})
    for spelling in (root,U)
        state = GlobalRef(@__MODULE__,:parametricstate)
        build = GlobalRef(@__MODULE__,:aliasstate)
        # The annotation binds the same parameter for either spelling.
        R = root.var
        # A where signature exposes the parameter to the method body.
        var = gensym(:R)
        arg = Expr(:(::),Expr(:curly,:Type,Expr(:curly,spelling,var)))
        head = Expr(:where,Expr(:call,state,arg),Expr(:(<:),var,R.ub))
        Core.eval(mod,Expr(:(=),head,Expr(:call,build,U,var,settings)))
    end
    U
end

function aliasstate(U,R,settings)
    value = U{R}
    options = settings(R)
    Family{Tuple{Base.uniontypes(value)...},Tuple{hotlist(options.hot)...},Tuple{options.refine...}}()
end

hotlist(hot::Type) = (hot,)
hotlist(hot) = hot

function leaves(A)
    A === Union{} && return Type[]
    A isa Union && return Base.uniontypes(A)
    isabstracttype(A) || return Type[A]
    reduce(vcat, (leaves(T) for T in subtypes(A)); init=Type[])
end

function configure(mod, A; add=(), discover=true, hot=nothing, refine=(), publishunion=true)
    lock(registrylock) do
        state = Base.invokelatest(current,A)
        ms = state === nothing ? Type[] : Type[members(state)...]
        for T in (add..., (discover ? leaves(A) : ())...)
            T <: A || throw(ArgumentError("$T is outside $A"))
            any(M -> T <: M, ms) && continue
            any(M -> typeintersect(M,T) !== Union{}, ms) && throw(ArgumentError("overlapping members of $A"))
            push!(ms,T)
        end
        hs = hot === nothing ? (state === nothing ? () : Tuple(hottypes(state))) : hotlist(hot)
        all(H -> H isa Type && any(M -> M <: H,ms),hs) || throw(ArgumentError("unknown hot type"))
        rs = state === nothing ? Type[] : Type[refinedtypes(state)...]
        for T in refine
            isconcretetype(T) && any(M -> !isconcretetype(M) && T <: M,ms) ||
                throw(ArgumentError("$T must specialize an open member of $A"))
            T in rs || push!(rs,T)
        end
        newstate = Family{Tuple{ms...},Tuple{hs...},Tuple{rs...}}()
        U = memberunion(newstate)
        if publishunion && U !== A && U !== Union{}
            configure(mod,U;hot=hs,refine=rs,publishunion=false)
        end
        newstate === state && return U
        n = 1 + count(m->Base.unwrap_unionall(m.sig).parameters[2]===Type{A}, methods(snapshot))
        name = GlobalRef(@__MODULE__,:snapshot)
        Base.invokelatest(refreshkernels,mod,A,newstate)
        Core.eval(mod,:(Base.@inline $name(::Type{$A},::Val{$n},previous) = begin
            $name($A,Val($(n+1)),$newstate)
        end))
        U
    end
end

function roots()
    result = Type[]
    for method in methods(snapshot)
        arg = Base.unwrap_unionall(method.sig).parameters[2]
        arg isa DataType && arg <: Type && length(arg.parameters)==1 || continue
        A = only(arg.parameters)
        A isa Type && !(A in result) && push!(result,A)
    end
    result
end

# A declaration contributes a method in its own module so it survives precompilation.
function boundedrecipe end

function registerbounded(mod, root, expand)
    lock(registrylock) do
        expand((A; options...) -> configure(mod, A; options...))
        recipe = GlobalRef(@__MODULE__, :boundedrecipe)
        Core.eval(mod, :($recipe(::Type{$root}, ::Type{$(typeof(expand))}) = $(QuoteNode(expand))))
    end
    nothing
end

function updatefamilies(mod, target=nothing)
    lock(registrylock) do
        existing = Set(roots())
        visited = Set{Type}()
        function refresh(A; options...)
            if A in existing
                A in visited || configure(mod, A)
            else
                configure(mod, A; options...)
            end
            push!(visited, A)
        end
        matched = false
        for m in sort!(collect(methods(boundedrecipe)); by=m -> m.primary_world)
            root, key = m.sig.parameters[2:3]
            A = only(root.parameters)
            isnothing(target) || A === target || continue
            matched = true
            expand = Base.invokelatest(boundedrecipe, A, only(key.parameters))
            Base.invokelatest(expand, refresh)
        end
        if isnothing(target)
            foreach(refresh, existing)
        elseif target in existing
            refresh(target)
        elseif !matched
            throw(ArgumentError("unknown family"))
        end
    end
    nothing
end

function addmember(mod,T)
    for A in roots()
        A isa Union && continue
        M = typeintersect(A,T)
        M === Union{} || configure(mod,A; add=leaves(M),discover=false)
    end
    nothing
end

include("dispatch.jl")
include("vector.jl")
include("macros.jl")
end
