"""
    DispatchVector{F}()

Construct an empty vector for a registered family or explicit union `F`.
Insertion accepts the members known at construction. `append!` checks an
accepted source vector’s element type once for the whole batch.
"""
struct DispatchVector{F} <: AbstractVector{F}
    values::Vector{F}
    accepted::Type

    function DispatchVector{F}() where F
        state = dispatchstate(F)
        state === nothing && throw(ArgumentError("register family $F first"))
        new{F}(Vector{F}(), memberunion(state))
    end
end

Base.IndexStyle(::Type{<:DispatchVector}) = IndexLinear()
storage(v::DispatchVector) = getfield(v, :values)
snapshotunion(v::DispatchVector) = getfield(v, :accepted)
Base.propertynames(::DispatchVector, private::Bool=false) = private ? (:values, :accepted) : ()
Base.getproperty(::DispatchVector, name::Symbol) = throw(ArgumentError("DispatchVector has no public property `$name`"))
Base.size(v::DispatchVector) = size(storage(v))
function Base.sizehint!(v::DispatchVector, n::Integer; first::Bool=false, shrink::Bool=true)
    sizehint!(storage(v), n; first, shrink)
    v
end
Base.empty!(v::DispatchVector) = (empty!(storage(v)); v)

@inline function checkmember(v::DispatchVector{F}, x) where F
    U = memberunion(dispatchstate(F))
    accepted = snapshotunion(v)
    valid = accepted === U ? x isa U : x isa accepted
    valid || throw(ArgumentError("value outside this family snapshot"))
end

@inline function Base.push!(v::DispatchVector, x)
    checkmember(v, x)
    push!(storage(v), x)
    v
end

Base.@propagate_inbounds function Base.setindex!(v::DispatchVector, x, i::Int)
    checkmember(v, x)
    storage(v)[i] = x
end

function Base.append!(v::DispatchVector, src::Vector{T}) where T
    if T <: snapshotunion(v)
        append!(storage(v), src)
    else
        for x in src
            push!(v, x)
        end
    end
    v
end

Base.append!(v::DispatchVector, src::DispatchVector) =
    append!(v, v === src ? copy(storage(src)) : storage(src))

Base.@propagate_inbounds function Base.getindex(v::DispatchVector{F}, i::Int) where F
    x = storage(v)[i]
    U = memberunion(dispatchstate(F))
    # All public writes enforce membership before storing the value.
    if !(x isa U)
        Base.llvmcall("unreachable", Cvoid, Tuple{})
        error("invalid DispatchVector storage")
    end
    x::U
end
