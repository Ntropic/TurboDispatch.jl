@testset "downstream package cache" begin
    root=dirname(@__DIR__)
    code="""
        using PrecompileFixture, TurboDispatch
        const F=PrecompileFixture
        struct Later <: F.Regime end
        @dispatchupdate F.ParamItem
        @assert familyunion(F.ParamItem{Later}) === F.Scalar{Later}
        @assert only(TurboDispatch.hottypes(TurboDispatch.current(F.ParamItem{Later}))) === F.Scalar{Later}
        xs=familyunion(F.Item)[F.First(3),F.Second(1)]
        @assert F.check(xs)==2
        struct Added <: F.Item; n::Int; end
        @assert F.run(Added(4))==4
        @dispatchadd Added
        @assert Added <: familyunion(F.Item)
        @assert F.run(Added(4))==4
        """
    paths=join((root,joinpath(@__DIR__,"fixtures"),"@stdlib"),Sys.iswindows() ? ';' : ':')
    @test success(addenv(`$(Base.julia_cmd()) --startup-file=no --project=$root -e $code`,"JULIA_LOAD_PATH"=>paths))
end
