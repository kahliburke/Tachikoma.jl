@testset "terminal probe" begin
    bytes(s) = Vector{UInt8}(codeunits(s))

    @testset "query ends with DA1" begin
        @test T._probe_query() == "\e[c"
        q = T._probe_query(cell_px = true, sixel = true, kitty_keyboard = true,
                           kitty_graphics = true)
        @test endswith(q, "\e[c")
        for part in ("\e[16t\e[14t", "\e[?2;1;0S", T.KITTY_KEYBOARD_QUERY, "\e_Gi=31,")
            @test occursin(part, q)
        end
        @test !occursin("\e_G", T._probe_query(kitty_keyboard = true))
    end

    @testset "parse full reply" begin
        reply = "\e[6;20;10t\e[4;480;800t\e[?2;0;1600;960S\e[?31u" *
                "\e_Gi=31;OK\e\\\e[?62;4;22c"
        r = T._parse_probe_replies(bytes(reply))
        @test r.answered
        @test r.cell_px == (10, 20)          # CSI t gives h;w
        @test r.text_area_px == (800, 480)
        @test r.sixel_area_px == (1600, 960) # XTSMGRAPHICS gives w;h
        @test r.kitty_keyboard
        @test r.kitty_graphics
        @test r.da1_sixel
    end

    @testset "parse DA1 only" begin
        r = T._parse_probe_replies(bytes("\e[?62;22c"))
        @test r.answered
        @test r.cell_px === nothing && r.text_area_px === nothing && r.sixel_area_px === nothing
        @test !r.kitty_keyboard && !r.kitty_graphics && !r.da1_sixel
    end

    @testset "DA1 sixel attribute" begin
        # Attribute 4 after the conformance level means sixel; a level of 4 does not.
        @test T._parse_probe_replies(bytes("\e[?61;4;6;7c")).da1_sixel
        @test !T._parse_probe_replies(bytes("\e[?4;6c")).da1_sixel
        @test !T._parse_probe_replies(bytes("\e[?6c")).da1_sixel
        @test !T._parse_probe_replies(bytes("\e[?64;14;21c")).da1_sixel
    end

    @testset "no reply" begin
        r = T._parse_probe_replies(UInt8[])
        @test !r.answered && !r.kitty_keyboard && r.cell_px === nothing
    end

    @testset "oversized numbers are ignored" begin
        r = T._parse_probe_replies(bytes("\e[6;99999999999999999999999;10t\e[?62c"))
        @test r.cell_px === nothing
    end

    @testset "collect stops at DA1 reply" begin
        chunks = [bytes("\e[?31u"), UInt8[], bytes("\e_Gi=31;OK\e\\\e[?62;"), bytes("4c"),
                  bytes("x")]
        src = () -> isempty(chunks) ? UInt8[] : popfirst!(chunks)
        t0 = time()
        got = T._collect_probe_reply(src; timeout = 5.0)
        @test time() - t0 < 1.0
        @test String(got) == "\e[?31u\e_Gi=31;OK\e\\\e[?62;4c"
        @test chunks == [bytes("x")]  # nothing read past the DA1 reply
    end

    @testset "collect gives up at timeout" begin
        t0 = time()
        got = T._collect_probe_reply(() -> UInt8[]; timeout = 0.05)
        @test isempty(got)
        @test 0.05 <= time() - t0 < 1.0
    end

    @testset "apply pixel replies" begin
        saved = (T.CELL_PX[], T.TEXT_AREA_PX[], T.TEXT_AREA_CELLS[], T.SIXEL_AREA_PX[])
        try
            T.SIXEL_AREA_PX[] = (w = 0, h = 0)
            T._apply_pixel_replies!(T._ProbeReplies(sixel_area_px = (1600, 960)))
            @test T.SIXEL_AREA_PX[] == (w = 1600, h = 960)
            T._apply_pixel_replies!(T._ProbeReplies(sixel_area_px = (0, 960)))
            @test T.SIXEL_AREA_PX[] == (w = 1600, h = 960)  # zero size is not stored
            T._apply_pixel_replies!(T._ProbeReplies(cell_px = (9, 18)))
            @test T.CELL_PX[] == (w = 9, h = 18)
        finally
            T.CELL_PX[], T.TEXT_AREA_PX[], T.TEXT_AREA_CELLS[], T.SIXEL_AREA_PX[] = saved
        end
    end

    @testset "gfx override" begin
        withenv("TACHIKOMA_GFX" => "Kitty") do
            @test T._gfx_override() == T.gfx_kitty
        end
        withenv("TACHIKOMA_GFX" => "none") do
            @test T._gfx_override() == T.gfx_none
        end
        withenv("TACHIKOMA_GFX" => nothing) do
            @test T._gfx_override() === nothing
        end
    end
end
