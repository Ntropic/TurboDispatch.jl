# A signature-specific callable resolves its snapshot in the caller's world.
operation(args...) = nothing
@generated function dispatchstate(::Type{A}) where A
    fallback = A isa Union ? Family{Tuple{Base.uniontypes(A)...},Tuple{},Tuple{}}() : nothing
    :(snapshot($A,Val(1),something(parametricstate($A), $fallback, Some(nothing))))
end
@generated function configurations(::Type{S}) where S
    Expr(:tuple,[:(dispatchstate($A)) for A in S.parameters]...)
end
@generated function configurations(::Type{S}, ::Val{Positions}) where {S,Positions}
    Expr(:tuple, [i in Positions ? :(dispatchstate($A)) : nothing
                  for (i,A) in enumerate(S.parameters)]...)
end
function kernel end

struct AddressOrder{M} <: Function end
function (::AddressOrder{M})() where M
    Tuple(sort([(UInt(pointer_from_objref(T)),i) for (i,T) in enumerate(M.parameters)];by=first))
end
@inline function memberposition(order,key)
    lo,hi=1,length(order)
    @inbounds while lo<hi
        mid=(lo+hi)÷2
        if key<=order[mid][1]
            hi=mid
        else
            lo=mid+1
        end
    end
    @inbounds order[lo][2]
end
coldmembers(state) = [T for T in members(state) if isconcretetype(T) && !any(H->T<:H,hottypes(state))]

function rankbranch(key, values, hit, miss)
    integer = typeof(first(values))
    if length(values)>1 && integer <: Integer && all(v->typeof(v)===integer,values)
        sorted = sort(values)
        function binary(xs)
            length(xs)==1 && return :(if $key === $(only(xs)); $(hit(only(xs))); else; $miss; end)
            mid = length(xs)÷2
            :(if $key <= $(xs[mid]); $(binary(xs[1:mid])); else; $(binary(xs[mid+1:end])); end)
        end
        return :(if $key isa $integer; $(binary(sorted)); else; $miss; end)
    end
    foldr(values;init=miss) do v,rest
        :(if $key === $(QuoteNode(v)); $(hit(v)); else; $rest; end)
    end
end

function refinebranch(x,M,cases,hit)
    miss = hit(M)
    isempty(cases) && return miss
    params = gensym(:parameters)
    slots = findall(p->Base.has_free_typevars(p) || p isa TypeVar,collect(Base.unwrap_unionall(M).parameters))
    function check(ts,depth)
        if depth>length(slots)
            return foldr(ts;init=miss) do T,rest
                :(if $x isa $T; $(hit(T)); else; $rest; end)
            end
        end
        slot = slots[depth]
        key = gensym(:key)
        values = unique(v->(typeof(v),v),Any[T.parameters[slot] for T in ts])
        branch = rankbranch(key,values,v->check(filter(T->T.parameters[slot]===v,ts),depth+1),miss)
        :(let $key = $params[$slot]; $branch; end)
    end
    :(let $params = typeof($x).parameters; $(check(cases,1)); end)
end

function memberbranch(x,state,hit,miss,key,A,table)
    ms = collect(members(state))
    cases = collect(refinedtypes(state))
    leaf(T) = isconcretetype(T) ? hit(T) : refinebranch(x,T,filter(C->C<:T,cases),hit)
    early = unique(Type[T for H in hottypes(state) for T in ms if T <: H])
    append!(early,(T for T in ms if !isconcretetype(T) && !(T in early)))
    cold = filter(T->!(T in early),ms)
    # Cached kernels map process-local address order to member positions.
    relocatable = ccall(:jl_generating_output,Cint,()) != 0
    address(T) = UInt(pointer_from_objref(T))
    exactkey(T) = relocatable ? :(UInt(pointer_from_objref($T))) : address(T)
    position = gensym(:position)
    closed = A <: Union{ms...}
    relocatable || sort!(cold;by=address)
    function balanced(ts)
        isempty(ts) && return miss
        if length(ts)==1
            T = only(ts)
            return closed ? leaf(T) : :(if $key == $(exactkey(T)); $(leaf(T)); else; $miss; end)
        end
        mid = length(ts)÷2
        pivot = ts[mid]
        cond = relocatable ? :($position <= $(findfirst(==(pivot),cold))) :
            :($key <= $(address(pivot)))
        :(if $cond; $(balanced(ts[1:mid])); else; $(balanced(ts[mid+1:end])); end)
    end
    body = balanced(cold)
    if table !== nothing
        lookup = GlobalRef(@__MODULE__,:memberposition)
        body = :(let $position=$lookup($table(),$key); $body; end)
    end
    foldr(early;init=body) do T,rest
        cond = isconcretetype(T) ? :($key == $(exactkey(T))) : :($x isa $T)
        :(if $cond; $(leaf(T)); else; $rest; end)
    end
end

# Resolve the current method on the error path, including methods added after
# this kernel was prepared.
Base.@noinline function unsupportedcall(f, @nospecialize(args...))
    f(args...)
end

function collapseunsupported(ex, jump)
    ex isa Expr || return ex
    args = map(arg -> collapseunsupported(arg, jump), ex.args)
    if ex.head === :block && count(arg -> !(arg isa LineNumberNode), args) == 1
        only(filter(arg -> !(arg isa LineNumberNode), args)) == jump && return jump
    elseif ex.head === :if && length(args) == 3 && args[2] == jump && args[3] == jump
        return jump
    elseif ex.head === :let && last(args) == jump
        return jump
    end
    Expr(ex.head, args...)
end

struct DispatchConstraints{Hint,Pairs,Predicate,Positions} end

function dispatchconstraints(::Val{H}, ::Val{Pairs}, predicate::P, ::Val{Positions}) where {H,Pairs,P,Positions}
    Base.issingletontype(P) || throw(ArgumentError("supported requires a named predicate"))
    DispatchConstraints{H,Pairs,P,Positions}()
end

constraintsettings(::Val{H}) where H = (H, (), nothing)
constraintsettings(::DispatchConstraints{H,Pairs,P}) where {H,Pairs,P} = (H, Pairs, P.instance)
treepositions(mode) = nothing
treepositions(::DispatchConstraints{H,Pairs,P,Positions}) where {H,Pairs,P,Positions} = Positions
configurations(::Type{S}, ::Val{nothing}) where S = configurations(S)

Base.@noinline function rejectedcall(f, handler, @nospecialize(args...))
    handler === nothing && throw(ArgumentError("unsupported argument types: $(map(typeof, args))"))
    invoke(f, handler, args...)
end

Base.@noinline function constrainedfallback(f, predicate, handler, @nospecialize(args...))
    if predicate !== nothing && !predicate(map(typeof, args)...)
        return rejectedcall(f, handler, args...)
    end
    f(args...)
end

function installkernel(mod,S,f,mode,states=Base.invokelatest(configurations,S,Val(treepositions(mode))))
    C = typeof(states)
    F = typeof(f)
    Base.issingletontype(F) || throw(ArgumentError("dispatch requires a named function"))
    sig = Tuple{Type{S},C,F,typeof(mode)}
    hasmethod(kernel,sig;world=Base.get_world_counter()) && return
    args = [gensym(:value) for _ in S.parameters]
    keys = [gensym(:address) for _ in args]
    tables = Any[nothing for _ in args]
    label = gensym(:unsupported)
    jump = Expr(:symbolicgoto, label)
    marked = Set(m for m in methods(f, S)
        if m.source !== nothing &&
           any(node -> Meta.isexpr(node, :meta) && :turbodispatch_unsupported in node.args,
               Base.uncompressed_ast(m).code))
    inlinehint, pairs, predicate = constraintsettings(mode)
    rejected = gensym(:rejected)
    reject = Expr(:symbolicgoto, rejected)
    constrained = !isempty(pairs) || predicate !== nothing
    handlers = constrained ?
        [Base.tuple_type_tail(m.sig) for m in marked if Tuple{F,S.parameters...} <: m.sig] : Type[]
    if length(handlers) > 1
        throw(ArgumentError("constraints require at most one @unsupported handler covering the signature"))
    end
    handler = length(handlers) == 1 ? only(handlers) : nothing
    rejectcall = GlobalRef(@__MODULE__, :rejectedcall)
    fallback = predicate === nothing ? nothing :
        Expr(:call, GlobalRef(@__MODULE__, :constrainedfallback), f, predicate, handler, args...)
    hint = inlinehint === :inline ? Symbol("@inline") : Symbol("@noinline")
    function emitcall(values)
        call = Expr(:call, f, values...)
        inlinehint === :auto && return call
        Expr(:macrocall, GlobalRef(Base, hint), LineNumberNode(0), call)
    end
    function axis(i,values,types)
        if i > length(states)
            concrete = all(isconcretetype, types)
            if predicate !== nothing
                concrete || return fallback
                predicate(types...) || return reject
            end
            if !isempty(marked) && concrete
                match = Base._which(Tuple{F,types...}; raise=false)
                if match !== nothing && match.method in marked
                    return jump
                end
            end
            return emitcall(values)
        end
        x = args[i]
        next(v,T) = axis(i+1,[values;v],[types;T])
        earlier = findfirst(pair -> pair[2] == i, pairs)
        if earlier !== nothing
            T = types[pairs[earlier][1]]
            return next(:($x::$T), T)
        end
        states[i]===nothing && return next(x,S.parameters[i])
        miss = fallback === nothing ? emitcall(args) : fallback
        memberbranch(x,states[i],T->next(:($x::$T),T),miss,keys[i],S.parameters[i],tables[i])
    end
    entry = gensym(:dispatch)
    # Assert the types inside the front function. Union annotations on the
    # method itself can send large binary signatures through generic dispatch.
    head = Expr(:call,entry,args...)
    body = Expr(:block)
    leadtypes = Dict{Int,Symbol}()
    for (leader, follower) in pairs
        leadtype = get!(leadtypes, leader) do
            name = gensym(:type)
            push!(body.args, :($name = typeof($(args[leader]))))
            name
        end
        push!(body.args, :($leadtype === typeof($(args[follower])) || $reject))
    end
    orders = Dict{Type,Symbol}()
    for (i,state) in enumerate(states)
        (state===nothing || any(pair -> pair[2] == i, pairs)) && continue
        cold=coldmembers(state)
        any(isconcretetype,members(state)) || continue
        runtime = get(leadtypes, i, :(typeof($(args[i]))))
        key = :(UInt(pointer_from_objref($runtime)))
        if length(cold)>1 && ccall(:jl_generating_output,Cint,()) != 0
            types=Tuple{cold...}
            table=get!(orders,types) do
                name=gensym(:order)
                T=NTuple{length(cold),Tuple{UInt,Int}}
                init=AddressOrder{types}()
                Core.eval(mod,:(const $name=Base.OncePerProcess{$T}($init)))
                name
            end
            tables[i]=table
        end
        push!(body.args,:($(keys[i])=$key))
    end
    tree = axis(1,Any[],Type[])
    constrained && (tree = collapseunsupported(tree, reject))
    if isempty(marked) && !constrained
        push!(body.args,tree)
    else
        push!(body.args, Expr(:return, collapseunsupported(tree,jump)))
        if !isempty(marked)
            push!(body.args, Expr(:symboliclabel,label))
            push!(body.args, Expr(:return, Expr(:call, GlobalRef(@__MODULE__, :unsupportedcall), f, args...)))
        end
        if constrained
            push!(body.args, Expr(:symboliclabel,rejected))
            push!(body.args, Expr(:call, rejectcall, f, handler, args...))
        end
    end
    Core.eval(mod,:(Base.@inline $head = begin $body end))
    select = GlobalRef(@__MODULE__,:kernel)
    Core.eval(mod,:($select(::Type{$S},::$C,::$F,::$(typeof(mode))) = $entry))
    if Base.invokelatest(operation,S,f,mode) === nothing
        front=gensym(:dispatchcall)
        signature=Expr(:call,front,args...)
        checked=[:($arg::$T) for (arg,T) in zip(args,S.parameters)]
        config=GlobalRef(@__MODULE__,:configurations)
        Core.eval(mod,:(Base.@inline $signature = begin
            dispatch=$select($S,$config($S,$(Val(treepositions(mode)))),$f,$mode)
            Base.@inline dispatch($(checked...))
        end))
        accessor=GlobalRef(@__MODULE__,:operation)
        Core.eval(mod,:($accessor(::Type{$S},::$F,::$(typeof(mode))) = $front))
    end
end

Base.@inline function calloperation(mod, f, ::Type{S}, mode, args...) where S
    dispatch = operation(S, f, mode)
    dispatch === nothing && return preparecall(mod, f, S, mode, args)
    Base.@inline dispatch(args...)
end

# Keep concrete tuple element types available when constructing the signature.
Base.@inline splattypes(::T) where {T<:Tuple} = fieldtypes(T)

Base.@noinline function preparecall(mod, f, S, mode, args)
    dispatch = lock(registrylock) do
        Base.invokelatest(installkernel, mod, S, f, mode)
        Base.invokelatest(operation, S, f, mode)
    end
    Base.invokelatest(dispatch, args...)
end

function refreshkernels(mod,A,newstate)
    signatures = Set{Tuple{Type,Any,Any}}()
    for method in methods(kernel)
        params=Base.unwrap_unionall(method.sig).parameters
        S = params[2].parameters[1]
        mode = params[5].instance
        positions = treepositions(mode)
        any(i -> S.parameters[i] === A && (positions === nothing || i in positions), 1:length(S.parameters)) &&
            push!(signatures,(S,params[4].instance,mode))
    end
    for (S,f,mode) in signatures
        positions = treepositions(mode)
        states = ntuple(length(S.parameters)) do i
            positions !== nothing && !(i in positions) && return nothing
            T = S.parameters[i]
            T === A ? newstate : Base.invokelatest(dispatchstate,T)
        end
        installkernel(mod,S,f,mode,states)
    end
end
