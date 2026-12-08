function typename(ex)
    ex isa Symbol && return ex
    ex isa Expr && ex.head in (:(<:),:curly) && return typename(ex.args[1])
    throw(ArgumentError("expected a type declaration"))
end

function finitevalues(values)
    Base.IteratorSize(typeof(values)) isa Union{Base.HasLength,Base.HasShape} ||
        throw(ArgumentError("refinement values must have a finite length"))
    values
end

function refinement(spec)
    entries = Meta.isexpr(spec,:tuple) ? spec.args : [spec]
    groups = map(entries) do entry
        Meta.isexpr(entry,:where) || throw(ArgumentError("use Member{N} where {N in values}"))
        member,bounds... = entry.args
        bindings = map(bounds) do bound
            Meta.isexpr(bound,:call,3) && bound.args[1] in (:in,:∈) && bound.args[2] isa Symbol ||
                throw(ArgumentError("each refinement parameter needs a finite set of values"))
            Expr(:(=),bound.args[2],Expr(:call,GlobalRef(@__MODULE__,:finitevalues),bound.args[3]))
        end
        Expr(:generator,member,bindings...)
    end
    :(Iterators.flatten(($(groups...),)))
end

"""
    @dispatchfamily A [hot=T] [refine=(Block{N} where {N in 1:3})]
    @dispatchfamily (Root{R} where R<:Regime) [hot=T{R}] [refine=(Block{N,R} where {N in 1:2})]
    @dispatchfamily (Root{R,S} where {R<:Regime,S<:Style})
    @dispatchfamily Alias{R} = Root{R} [refine=(Block{N,R} where {N in 1:2})]

- Inputs — a union or abstract type, an optional hot type or tuple of hot types, and optional refinement cases.
- Output — the union of the family's members, or `nothing` for bounded expansion.

Discover members and make the configuration available to every operation on this family.
"""
macro dispatchfamily(ex,options...)
    decl = Meta.isexpr(ex,:abstract)
    A = decl ? typename(ex.args[1]) : ex
    kws = Expr(:parameters)
    for opt in options
        Meta.isexpr(opt,:(=),2) && opt.args[1] in (:hot,:refine) || throw(ArgumentError("expected hot or refine"))
        name,value = opt.args
        push!(kws.args,Expr(:kw,name,name===:refine ? refinement(value) : value))
    end
    if Meta.isexpr(ex,:(=),2)
        alias,rhs = ex.args
        Meta.isexpr(alias,:curly,2) && alias.args[1] isa Symbol && alias.args[2] isa Symbol ||
            throw(ArgumentError("expected Alias{R} = Root{R}"))
        name,R = alias.args
        body = Meta.isexpr(rhs,:where) ? first(rhs.args) : rhs
        Meta.isexpr(body,:curly,2) && body.args[2] === R ||
            throw(ArgumentError("expected an open Root{$R}"))
        root = rhs === body ? body.args[1] : rhs
        defaults = Dict(:hot=>:(()),:refine=>:(()))
        for kw in kws.args
            defaults[kw.args[1]]=kw.args[2]
        end
        settings = :($R -> (hot=$(defaults[:hot]),refine=$(defaults[:refine])))
        define = GlobalRef(@__MODULE__,:definealias)
        return esc(:(const $name = $define($(QuoteNode(__module__)),$root,$settings)))
    end
    if Meta.isexpr(ex, :where)
        body = ex
        bounds = Any[]
        while Meta.isexpr(body, :where)
            append!(bounds, body.args[2:end])
            body = first(body.args)
        end
        if Meta.isexpr(body, :curly) && all(b -> Meta.isexpr(b, :(<:), 2) && b.args[1] isa Symbol, bounds)
            discover = GlobalRef(@__MODULE__, :leaves)
            visit = gensym(:visit)
            register = Expr(:call, visit, kws, body)
            # Nest in binding order so later bounds can use earlier parameters.
            for bound in reverse(bounds)
                parameter, upper = bound.args
                register = quote
                    for $parameter in $discover($upper)
                        $(GlobalRef(Base, :isconcretetype))($parameter) && $register
                    end
                end
            end
            remember = GlobalRef(@__MODULE__, :registerbounded)
            return esc(:($remember($(QuoteNode(__module__)), $(body.args[1]), $visit -> $register)))
        end
    end
    call = Expr(:call,GlobalRef(@__MODULE__,:configure),kws,QuoteNode(__module__),A)
    esc(Expr(:block,decl ? ex : nothing,call))
end

"""
    @dispatchadd T

- Input — an existing type or inline type declaration.
- Output — `nothing`.

Register the type with matching abstract families.
"""
macro dispatchadd(ex)
    decl = ex isa Expr && ex.head in (:struct,:abstract)
    T = decl ? typename(ex.args[ex.head===:struct ? 2 : 1]) : ex
    esc(Expr(:block,decl ? ex : nothing,Expr(:call,GlobalRef(@__MODULE__,:addmember),QuoteNode(__module__),T)))
end

"""
    @dispatchupdate [A]

- Input — an optional declared family type.
- Output — `nothing`.

Rediscover members and expand bounded declarations for the specified root or all families.
"""
macro dispatchupdate(as...)
    length(as)<=1 || throw(ArgumentError("expected at most one family"))
    mod=QuoteNode(__module__)
    target = isempty(as) ? nothing : esc(only(as))
    :(updatefamilies($mod, $target))
end

"""
    @unsupported f(args...) = error(...)

Mark a fallback method. TurboDispatch routes concrete combinations that select
it to one shared call.
"""
macro unsupported(ex)
    ex isa Expr && ex.head in (:function, :(=)) && length(ex.args) == 2 ||
        throw(ArgumentError("expected a method definition"))
    signature, body = ex.args
    head = signature
    while head isa Expr && head.head in (:where, :(::))
        head = first(head.args)
    end
    Meta.isexpr(head, :call) || throw(ArgumentError("expected a method definition"))
    esc(Expr(ex.head, signature, Expr(:block, Expr(:meta, :turbodispatch_unsupported), body)))
end

"""
    @turbodispatch f(::Family, ::Int)
    @turbodispatch result = f(x::Family, offset::Int)
    @turbodispatch result = f(x::Family, offset)
    @turbodispatch f(::Family, ::Int) inline=:auto
    @turbodispatch f(::Family, ::Family) supported=predicate
    @turbodispatch (f(::T, ::T) where T<:Family)

- Inputs — an existing function and positional arguments annotated with unions, declared families, or forwarded types.
- Output — a reusable callable or, in assignment form, the result.

Annotated families select branches. Unannotated arguments pass through and may
specialize the selected call. Assignment form can use local functions and types.
If any argument uses `::Dispatch{T}`, only marked arguments select branches.
Choose `:inline`, `:noinline`, or `:auto` (default) for the calls selected by the dispatcher.
Repeated bounded parameters require equal concrete types. The `supported`
predicate selects admissible combinations of argument types.
"""
macro turbodispatch(ex, options...)
    mode = Val(:auto)
    predicate = nothing
    seen = Set{Symbol}()
    for option in options
        Meta.isexpr(option, :(=), 2) || throw(ArgumentError("expected inline or supported"))
        name, value = option.args
        key = name === :noinline ? :inline : name
        key in (:inline, :supported) && !(key in seen) ||
            throw(ArgumentError("expected distinct inline and supported options"))
        push!(seen, key)
        if name === :supported
            predicate = value
        elseif name === :noinline && value isa Bool
            mode = Val(value ? :noinline : :auto)
        elseif name === :inline && value isa QuoteNode && value.value in (:inline, :noinline, :auto)
            mode = Val(value.value)
        else
            throw(ArgumentError("expected inline=:inline, inline=:noinline, or inline=:auto"))
        end
    end
    assignment = Meta.isexpr(ex,:(=),2)
    call = assignment ? ex.args[2] : ex
    bounds = Dict{Symbol,Any}()
    while Meta.isexpr(call, :where)
        for bound in call.args[2:end]
            Meta.isexpr(bound, :(<:), 2) && first(bound.args) isa Symbol ||
                throw(ArgumentError("expected a type parameter with an upper bound"))
            parameter, upper = bound.args
            haskey(bounds, parameter) && throw(ArgumentError("duplicate bounded parameter"))
            bounds[parameter] = upper
        end
        call = first(call.args)
    end
    firstposition = Dict{Symbol,Int}()
    pairs = Tuple{Int,Int}[]
    Meta.isexpr(call,:call) || throw(ArgumentError("expected an annotated function call"))
    types,values = Any[],Any[]
    bindings = Dict{Int,Expr}()
    splats = Symbol[]
    marked = Any[]
    for a in call.args[2:end]
        if assignment && Meta.isexpr(a, :..., 1)
            saved = gensym(:splat)
            push!(splats, saved)
            bindings[length(values)+1] = :($saved = ($(only(a.args))...,))
            push!(types, Expr(:..., Expr(:call, GlobalRef(@__MODULE__, :splattypes), saved)))
            push!(values, Expr(:..., saved))
            continue
        end
        if assignment && !Meta.isexpr(a, :(::))
            a isa Expr && a.head in (:parameters, :kw, :...) &&
                throw(ArgumentError("expected positional arguments"))
            push!(types, Any)
            push!(values, a)
            continue
        end
        Meta.isexpr(a,:(::)) || throw(ArgumentError("every argument needs a type annotation"))
        annotation = last(a.args)
        explicit = Meta.isexpr(annotation, :curly) && first(annotation.args) === :Dispatch
        if explicit
            length(annotation.args) == 2 || throw(ArgumentError("expected Dispatch{T}"))
            annotation = annotation.args[2]
        end
        position = length(types) + 1
        if haskey(bounds, annotation)
            isempty(bindings) || throw(ArgumentError("put splats after bounded arguments"))
            leader = get!(firstposition, annotation, position)
            position == leader || push!(pairs, (leader, position))
            position = leader
            annotation = bounds[annotation]
        end
        if explicit
            index = isempty(splats) ? position :
                Expr(:call, +, position - length(splats), [Expr(:call, length, saved) for saved in splats]...)
            index in marked || push!(marked, index)
        end
        push!(types, annotation)
        if assignment
            length(a.args)==2 || throw(ArgumentError("expected value::Type"))
            push!(values,first(a.args))
        end
    end
    length(firstposition) == length(bounds) || throw(ArgumentError("each bound must annotate an argument"))
    if !isempty(pairs) || predicate !== nothing || !isempty(marked)
        positions = isempty(marked) ? Val(nothing) : Expr(:call, Val, Expr(:tuple, marked...))
        mode = Expr(:call, GlobalRef(@__MODULE__, :dispatchconstraints), mode, Val(Tuple(pairs)), predicate, positions)
    end
    if assignment
        fn = first(call.args)
        ordered = Any[]
        if !isempty(bindings)
            # Evaluate the function and positional arguments in call order.
            savedfn = gensym(:function)
            push!(ordered, :($savedfn = $fn))
            fn = savedfn
            for i in eachindex(values)
                if haskey(bindings, i)
                    push!(ordered, bindings[i])
                else
                    saved = gensym(:argument)
                    push!(ordered, :($saved = $(values[i])))
                    values[i] = saved
                end
            end
        end
        S = Expr(:curly, Tuple, types...)
        invoke = GlobalRef(@__MODULE__, :calloperation)
        body = Expr(:call, invoke, QuoteNode(__module__), fn, S, mode, values...)
        isempty(ordered) || (body = Expr(:let, Expr(:block, ordered...), Expr(:block, body)))
        return esc(Expr(:(=), first(ex.args), body))
    end
    S = Tuple{map(t->Core.eval(__module__,t),types)...}
    mode isa Expr && (mode = Core.eval(__module__, mode))
    lock(registrylock) do
        Base.invokelatest(installkernel,__module__,S,Core.eval(__module__,first(call.args)),mode)
    end
    op = Expr(:call,GlobalRef(@__MODULE__,:operation),S,first(call.args),mode)
    esc(op)
end
