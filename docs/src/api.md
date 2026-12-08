# API reference

## Dispatch functions

Use `Dispatch{T}` in an annotation to choose tree arguments explicitly. Once
any argument is marked, unmarked arguments keep their type annotations and
pass through. A call without any family or union arguments uses Julia dispatch.

```julia
const fastshift = @turbodispatch shift(::Dispatch{Items}, ::Union{Int,Float64})
```

```@docs
@turbodispatch
@unsupported
```

A repeated type parameter shares one tree lookup. The `supported` predicate
receives argument types at preparation time, or at runtime for open cases.

```julia
comparable(A, B) = A === B
@unsupported combine(x::Item, y::Item) = throw(ArgumentError("unsupported pair"))
combine(x::Count, y::Count) = x.n + y.n
const filtered = @turbodispatch combine(::Item, ::Item) supported=comparable
const diagonal = @turbodispatch (combine(::T, ::T) where T<:Item)
```

Rejected combinations call a marked fallback covering the signature, or throw
`ArgumentError` if there is none.

## Families

```@docs
@dispatchfamily
familyunion
DispatchVector
@dispatchadd
@dispatchupdate
```
