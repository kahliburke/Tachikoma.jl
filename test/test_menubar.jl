# ═══════════════════════════════════════════════════════════════════════
# MenuBar widget tests
# ═══════════════════════════════════════════════════════════════════════

@testset verbose=true "MenuBar" begin

    @testset "construction" begin
        mb = MenuBar([MenuItem("File", ["Add", "Save", "Quit"]),
                      MenuItem("View", ["Left", "Right"])])
        @test length(mb.items) == 2
        @test mb.items[1].label == "File"
        @test [o.label for o in mb.items[2].options] == ["Left", "Right"]
        @test mb.active == 1
        @test mb.open == 0
        @test mb.choice == [0, 0]
        @test !mb.focused
        @test value(mb) == 0
        @test focusable(mb)
        @test mb.tab_style.decoration isa BoxTabs
    end

    @testset "close_menu! " begin
        mb = MenuBar([MenuItem("File", ["Add", "Save", "Quit"]),
                      MenuItem("View", ["Left", "Right"])])
        tb = T.TestBackend(40, 8)
        # open a menu through the keyboard, render (populates the dropdown
        # rects), then close through the public API
        @test handle_key!(mb, KeyEvent(:down)) == :changed
        @test mb.open == 1
        render(mb, Rect(1, 1, 40, 3), tb.buf)
        @test length(mb._option_rects) == 3
        @test Tachikoma.close_menu!(mb) == :changed
        @test mb.open == 0
        @test mb.hovered == 0
        @test mb.hovered_option == 0
        @test isempty(mb.open_level)
        @test isempty(mb._option_rects)
        @test isempty(mb._cascade_rects)
        # Esc goes through the same reset path
        @test handle_key!(mb, KeyEvent(:down)) == :changed
        render(mb, Rect(1, 1, 40, 3), tb.buf)
        @test length(mb._option_rects) == 3
        @test handle_key!(mb, KeyEvent(:escape)) == :changed
        @test mb.open == 0
        @test isempty(mb._option_rects)
        @test isempty(mb._cascade_rects)
    end

    @testset "keyboard open / navigate / activate" begin
        mb = MenuBar([MenuItem("File", ["Add", "Save", "Quit"]),
            MenuItem("View", ["Left", "Right"])])
        # right moves keyboard focus between menus while closed
        @test handle_key!(mb, KeyEvent(:right)) == :changed
        @test mb.active == 2
        @test handle_key!(mb, KeyEvent(:left)) == :changed
        @test mb.active == 1
        # down opens the focused menu; hovered_option defaults to the choice
        @test handle_key!(mb, KeyEvent(:down)) == :changed
        @test mb.open == 1
        @test mb.hovered_option == 1
        # up wraps to the bottom option
        @test handle_key!(mb, KeyEvent(:up)) == :changed
        @test mb.hovered_option == 3
        # down twice wraps 1, 2
        @test handle_key!(mb, KeyEvent(:down)) == :changed
        @test mb.hovered_option == 1
        @test handle_key!(mb, KeyEvent(:down)) == :changed
        @test mb.hovered_option == 2
        # enter activates the highlighted option
        @test handle_key!(mb, KeyEvent(:enter)) == :activate
        @test mb.last_activation == [1, 2]
        @test mb.choice == [2, 0]
        @test mb.open == 0
        # space activates too
        @test handle_key!(mb, KeyEvent(:space)) == :changed
        @test handle_key!(mb, KeyEvent(:char, ' ', key_press)) == :activate
        @test mb.last_activation == [1, 2]   # hover defaults to the last choice
        # right jumps to the neighbouring open menu, hover follows the choice
        @test handle_key!(mb, KeyEvent(:down)) == :changed
        @test handle_key!(mb, KeyEvent(:right)) == :changed
        @test mb.open == 2
        @test mb.hovered_option == 1
        # esc closes without activating
        @test handle_key!(mb, KeyEvent(:escape)) == :changed
        @test mb.open == 0
        @test mb.hovered == 0
        @test mb.hovered_option == 0
    end

    @testset "empty options menu" begin
        mb = MenuBar([MenuItem("Empty", String[]), MenuItem("Full", ["a", "b"])])
        @test handle_key!(mb, KeyEvent(:down)) == :changed
        @test mb.open == 1
        @test handle_key!(mb, KeyEvent(:enter)) == :changed   # closes, no activation
        @test mb.open == 0
        @test mb.last_activation == [0, 0]
    end

    @testset "mouse clicks" begin
        mb = MenuBar([MenuItem("File", ["Add", "Save", "Quit"]),
                      MenuItem("View", ["Left", "Right"])])
        tb = T.TestBackend(40, 8)
        render(mb, Rect(1, 1, 40, 3), tb.buf)
        @test length(mb._item_rects) == 2
        # click the File tab (its box spans columns 1..8)
        @test handle_mouse!(mb, MouseEvent(4, 2, mouse_left, mouse_press, false, false, false)) == :changed
        @test mb.open == 1
        # re-render so the dropdown rects exist, then click option 2 ("Save")
        render(mb, Rect(1, 1, 40, 3), tb.buf)
        @test length(mb._option_rects) == 3
        click = MouseEvent(mb._option_rects[2].x + 3, mb._option_rects[2].y,
                           mouse_left, mouse_press, false, false, false)
        @test handle_mouse!(mb, click) == :activate
        @test mb.last_activation == [1, 2]
        @test mb.choice == [2, 0]
        @test mb.open == 0
        # click the open tab again toggles it closed
        render(mb, Rect(1, 1, 40, 3), tb.buf)
        @test handle_mouse!(mb, MouseEvent(4, 2, mouse_left, mouse_press, false, false, false)) == :changed
        @test mb.open == 1
        render(mb, Rect(1, 1, 40, 3), tb.buf)
        @test handle_mouse!(mb, MouseEvent(4, 2, mouse_left, mouse_press, false, false, false)) == :changed
        @test mb.open == 0
        # clicking the OTHER tab switches the open menu
        @test handle_mouse!(mb, MouseEvent(12, 2, mouse_left, mouse_press, false, false, false)) == :changed
        @test mb.open == 2
        # clicking far outside (no item) returns :none
        @test handle_mouse!(mb, MouseEvent(39, 8, mouse_left, mouse_press, false, false, false)) == :none
        # a mouse_move does not activate
        @test handle_mouse!(mb, MouseEvent(39, 8, mouse_none, mouse_move, false, false, false)) == :none
    end

    @testset "hover_position" begin
        mb = MenuBar([MenuItem("File", ["Add", "Save", "Quit"]),
                      MenuItem("View", ["Left", "Right"])])
        tb = T.TestBackend(40, 8)
        render(mb, Rect(1, 1, 40, 3), tb.buf)
        @test Tachikoma.hover_position(mb, 4, 2) == :item
        @test mb.hovered == 1
        @test Tachikoma.hover_position(mb, 12, 2) == :item
        @test mb.hovered == 2
        @test Tachikoma.hover_position(mb, 39, 8) == :none
        @test mb.hovered == 0
        @test mb.hovered_option == 0
        # open menu 1, move over an option
        @test handle_key!(mb, KeyEvent(:down)) == :changed
        render(mb, Rect(1, 1, 40, 3), tb.buf)
        r = mb._option_rects[1]
        @test Tachikoma.hover_position(mb, r.x + 3, r.y) == :option
        @test mb.hovered_option == 1
        @test mb.hovered == 1
        # re-render without a move keeps the hover (no per-frame reset)
        render(mb, Rect(1, 1, 40, 3), tb.buf)
        @test mb.hovered_option == 1
    end

    @testset "band rendering" begin
        mb = MenuBar([MenuItem("File", ["Open file", "Save", "Quit"]),
                      MenuItem("View", ["Graph", "View"])])
        tb = T.TestBackend(40, 8)
        render(mb, Rect(1, 1, 40, 3), tb.buf)
        # band rows: box top, labels, shelf
        @test occursin("╭──────╮", row_text(tb, 1))
        @test occursin("│ File │", row_text(tb, 2))
        @test occursin("│ View │", row_text(tb, 2))
        @test occursin("─", row_text(tb, 3))
        # no dropdown while closed
        @test length(mb._option_rects) == 0
        # leftover band area past the tabs is cleared (char_at, 1-based)
        @test all(char_at(tb, x, 1) == ' ' for x in 33:40)
        # open File: the dropdown's top border FUSES with the shelf row —
        # the open tab's segment shows ╭─╮ (its corners), not ╯ ╰ + spaces,
        # so the tab and its choices read as one unit
        handle_key!(mb, KeyEvent(:down))
        render(mb, Rect(1, 1, 40, 3), tb.buf)
        @test char_at(tb, 1, 3) == '╭'     # dropdown top-left corner
        @test char_at(tb, 8, 3) == '─'     # interior of the fused top border
        @test char_at(tb, 4, 3) == '─'
        @test char_at(tb, right(mb._option_rects[1]), 3) == '╮'    # top-right corner
        # the rest of the shelf stays continuous
        @test char_at(tb, 20, 3) == '─'
        @test char_at(tb, 40, 3) == '─'
    end

    @testset "dropdown rendering" begin
        mb = MenuBar([MenuItem("File", ["Open file", "Save", "Quit"]),
                      MenuItem("View", ["Graph", "View"])])
        # choose "Quit" (option 3) so the ▸ marker shows on it
        handle_key!(mb, KeyEvent(:down))
        handle_key!(mb, KeyEvent(:up))          # wrap to 3
        handle_key!(mb, KeyEvent(:enter))
        @test mb.choice == [3, 0]
        handle_key!(mb, KeyEvent(:down))        # re-open
        @test mb.hovered_option == 3
        tb = T.TestBackend(40, 8)
        render(mb, Rect(1, 1, 40, 3), tb.buf)
        # dropdown box sits fused at y=3..7 (top border replaces the shelf row,
        # then 3 options, bottom), under the File tab
        @test char_at(tb, 1, 3) == '╭'
        @test char_at(tb, right(mb._option_rects[1]), 3) == '╮'
        @test char_at(tb, 1, 7) == '╰'
        @test char_at(tb, right(mb._option_rects[1]), 7) == '╯'
        @test occursin("Open file", row_text(tb, 4))
        @test occursin("Save", row_text(tb, 5))
        # ▸ marks the chosen Quit row
        @test occursin("▸ Quit", row_text(tb, 6))
        @test !occursin("▸", row_text(tb, 4))
        # hovered option (3 = hovered) renders with the active style (bold)
        @test style_at(tb, 3, 6).bold
        @test !style_at(tb, 3, 4).bold
        @test length(mb._option_rects) == 3
    end

    @testset "dropdown right-edge clamp" begin
        mb = MenuBar([MenuItem("File", [repeat("x", 30), "y"]), MenuItem("Tiny", ["a"])])
        handle_key!(mb, KeyEvent(:down))          # open File
        tb = T.TestBackend(20, 8)
        render(mb, Rect(1, 1, 20, 3), tb.buf)
        @test length(mb._option_rects) == 2
        @test right(mb._option_rects[1]) == 20    # width clamps to the buffer
        @test char_at(tb, 20, 3) == '╮'     # right corner now on the shelf row
    end

    @testset "dropdown bottom clamp" begin
        mb = MenuBar([MenuItem("File", ["a", "b", "c"])])
        handle_key!(mb, KeyEvent(:down))   # open File
        tb = T.TestBackend(20, 4)   # band 1..3, dropdown would end at row 7
        render(mb, Rect(1, 1, 20, 3), tb.buf)
        # only 4 rows available: dropdown must be clamped so it doesn't overflow
        @test !isempty(mb._option_rects)
        @test all(r -> bottom(r) <= 4, mb._option_rects)
    end

    @testset "dropdown entries fit inside the box (ellipsized)" begin
        # A long option must NEVER cross the right border —
        # the label is ellipsized ('…') into the interior so the box always
        # frames its entries cleanly instead of text bleeding under the border.
        mb = MenuBar([MenuItem("File", [repeat("x", 30), "Save", "Quit"])])
        handle_key!(mb, KeyEvent(:down))          # open File
        tb = T.TestBackend(20, 8)
        render(mb, Rect(1, 1, 20, 3), tb.buf)
        @test length(mb._option_rects) == 3
        r1 = mb._option_rects[1]
        @test right(r1) == 20                     # still clamps to the buffer
        # the box FRAMES the clipped row: '…' is the last interior cell and
        # the border cell right after it is intact
        @test char_at(tb, r1.x + r1.width - 2, r1.y) == '…'
        @test char_at(tb, r1.x + r1.width - 1, r1.y) == '│'
        # the interior (marker + ellipsized label) is exactly w-2 wide
        interior = join(char_at(tb, c, r1.y) for c in (r1.x + 1):(r1.x + r1.width - 2))
        @test textwidth(interior) == r1.width - 2
        @test occursin("x", interior)
        # unclipped rows keep their full label inside the border
        for r in mb._option_rects[2:3]
            @test char_at(tb, r.x + r.width - 1, r.y) == '│'
        end
        @test occursin("Save", row_text(tb, r1.y + 1))
        @test occursin("Quit", row_text(tb, r1.y + 2))
        # at a wide buffer the same long option renders in full (no ellipsis)
        tb2 = T.TestBackend(40, 8)
        render(mb, Rect(1, 1, 40, 3), tb2.buf)
        rw = mb._option_rects[1]
        @test occursin(repeat("x", 30), row_text(tb2, rw.y))
        @test char_at(tb2, rw.x + rw.width - 1, rw.y) == '│'
    end

    @testset "nested submenus" begin
        # ── data model ─────────────────────────────────────────────────────
        leaf = MenuOption("leaf")
        @test leaf.options == []
        @test !Tachikoma.has_children(leaf)
        parent = MenuOption("Theme", ["kokaku", "paper"])
        @test Tachikoma.has_children(parent)
        @test [o.label for o in parent.options] == ["kokaku", "paper"]
        # recursive trees build depth: MenuOption("A", [MenuOption("B", [...])])
        deep = MenuOption("A", [MenuOption("B", [MenuOption("C"), MenuOption("D")]),
                                MenuOption("E")])
        @test [o.label for o in deep.options[1].options] == ["C", "D"]
        # flat MenuItem constructions keep working (strings → leaf options)
        @test [o.label for o in MenuItem("Flat", ["a", "b"]).options] == ["a", "b"]
        @test MenuItem("Empty", String[]).options == []

        # ── keyboard: descend (→ / Enter) and ascend (←) ───────────────────
        mb = MenuBar([MenuItem("File",
                               [MenuOption("Theme", ["kokaku", "paper"]),
                                MenuOption("Mode", ["Light"]),
                                MenuOption("Save")]),
                      MenuItem("View", ["Graph", "View"])])
        @test handle_key!(mb, KeyEvent(:down)) == :changed      # open File
        @test mb.hovered_option == 1
        @test handle_key!(mb, KeyEvent(:enter)) == :changed     # into Theme
        @test mb.open_level == [1]
        @test mb.hovered_option == 1
        @test handle_key!(mb, KeyEvent(:down)) == :changed      # paper
        @test mb.hovered_option == 2
        @test handle_key!(mb, KeyEvent(:left)) == :changed      # pop back to level 1
        @test mb.open_level == []
        @test mb.hovered_option == 1                            # the popped parent
        @test handle_key!(mb, KeyEvent(:enter)) == :changed     # descend again
        @test mb.open_level == [1]
        @test handle_key!(mb, KeyEvent(:enter)) == :activate    # kokaku leaf
        @test mb.last_activation == [1, 1, 1]
        @test mb.choice == [1, 0]                               # level-1 parent index
        @test mb.open == 0

        # 3-deep tree: → descends across cascades, ← ascends stepwise
        mb3 = MenuBar([MenuItem("File", [MenuOption("A", [MenuOption("B",
                                              [MenuOption("C"), MenuOption("D")]),
                                              MenuOption("E")])])])
        @test handle_key!(mb3, KeyEvent(:down)) == :changed     # open
        @test handle_key!(mb3, KeyEvent(:enter)) == :changed    # → A's list
        @test mb3.open_level == [1]
        @test handle_key!(mb3, KeyEvent(:right)) == :changed    # → B's list
        @test mb3.open_level == [1, 1]
        @test mb3.hovered_option == 1
        @test handle_key!(mb3, KeyEvent(:down)) == :changed     # D
        @test handle_key!(mb3, KeyEvent(:enter)) == :activate
        @test mb3.last_activation == [1, 1, 1, 2]
        @test mb3.choice == [1]     # single-menu bar: one entry per menu
        # reopen and climb back out with ← then Esc
        @test handle_key!(mb3, KeyEvent(:down)) == :changed
        @test handle_key!(mb3, KeyEvent(:enter)) == :changed    # A
        @test handle_key!(mb3, KeyEvent(:right)) == :changed    # B
        @test handle_key!(mb3, KeyEvent(:left)) == :changed
        @test mb3.open_level == [1]
        @test mb3.hovered_option == 1
        @test handle_key!(mb3, KeyEvent(:left)) == :changed
        @test mb3.open_level == []
        @test mb3.hovered_option == 1
        @test handle_key!(mb3, KeyEvent(:escape)) == :changed   # close
        @test mb3.open == 0
        # Esc pops one cascade level first, closes only at level 1
        @test handle_key!(mb3, KeyEvent(:down)) == :changed
        @test handle_key!(mb3, KeyEvent(:enter)) == :changed
        @test mb3.open_level == [1]
        @test handle_key!(mb3, KeyEvent(:escape)) == :changed   # pop
        @test mb3.open_level == []
        @test mb3.open == 1
        @test handle_key!(mb3, KeyEvent(:escape)) == :changed   # close
        @test mb3.open == 0

        # ── cascade rendering: trailing ▸, geometry, child rows ────────────
        tb = T.TestBackend(40, 12)
        handle_key!(mb, KeyEvent(:down))            # open File
        render(mb, Rect(1, 1, 40, 3), tb.buf)
        @test length(mb._option_rects) == 3         # level-1 dropdown rows
        or1 = mb._option_rects[1]
        # a parent row carries a trailing ▸ at the box's right edge
        @test char_at(tb, or1.x + or1.width - 2, or1.y) == '▸'
        @test char_at(tb, or1.x + or1.width - 1, or1.y) == '│'   # border survives
        # parent click opens the cascade (no activation)
        @test handle_mouse!(mb, MouseEvent(or1.x + 2, or1.y,
                            mouse_left, mouse_press, false, false, false)) == :changed
        @test mb.open_level == [1]
        render(mb, Rect(1, 1, 40, 3), tb.buf)
        @test length(mb._cascade_rects) == 1
        casc = mb._cascade_rects[1]
        @test length(casc) == 2
        # the cascade sits at the parent row's right edge, one row below its top
        @test casc[1].x == or1.x + or1.width - 1
        @test casc[1].y == or1.y + 1
        @test occursin("kokaku", row_text(tb, casc[1].y))
        @test occursin("paper", row_text(tb, casc[2].y))
        # clicking a cascade child activates with the FULL path
        @test handle_mouse!(mb, MouseEvent(casc[2].x + 2, casc[2].y,
                            mouse_left, mouse_press, false, false, false)) == :activate
        @test mb.last_activation == [1, 1, 2]
        @test mb.choice == [1, 0]
        @test mb.open == 0

        # ── cascade right-edge clamp ────────────────────────────────────────
        mbc = MenuBar([MenuItem("File", [MenuOption("P1", [repeat("x", 30), "y"]),
                                          MenuOption("Save")])])
        handle_key!(mbc, KeyEvent(:down))
        handle_key!(mbc, KeyEvent(:enter))          # descend into P1
        tbc = T.TestBackend(20, 8)
        render(mbc, Rect(1, 1, 20, 3), tbc.buf)
        @test length(mbc._cascade_rects) == 1
        cc = mbc._cascade_rects[1][1]
        @test right(cc) == 20                       # clamps to the buffer
        @test char_at(tbc, right(cc), cc.y) == '│'  # the border holds in place
        @test char_at(tbc, cc.x + cc.width - 2, cc.y) == '…'  # long child ellipsized

        # ── hover opens cascades and rebases the stack on another parent ───
        mbh = MenuBar([MenuItem("File", [MenuOption("P1", ["a"]),
                                          MenuOption("P2", ["b"])])])
        handle_key!(mbh, KeyEvent(:down))           # open File
        tbh = T.TestBackend(40, 10)
        render(mbh, Rect(1, 1, 40, 3), tbh.buf)
        r1h = mbh._option_rects[1]
        r2h = mbh._option_rects[2]
        @test Tachikoma.hover_position(mbh, r1h.x + 2, r1h.y) == :option
        @test mbh.hovered == 1
        @test mbh.open_level == [1]
        @test mbh.hovered_option == 1
        @test Tachikoma.hover_position(mbh, r2h.x + 2, r2h.y) == :option   # rebase
        @test mbh.hovered == 1
        @test mbh.open_level == [2]
        @test mbh.hovered_option == 1

        # ── a stale cascade index (tree flattened beneath it) self-heals ────
        mbs = MenuBar([MenuItem("File", ["a", "b"])])   # flat leaves only
        handle_key!(mbs, KeyEvent(:down))               # open
        mbs.open_level = [1]                            # simulate stale cascade
        render(mbs, Rect(1, 1, 40, 3), tbh.buf)         # validate truncates it
        @test isempty(mbs.open_level)
    end

    @testset "hyperlinked options" begin
        # A menu option may carry an OSC-8 href — `MenuOption(label, href)`
        # builds a leaf whose row text renders with `Style.hyperlink` set (the
        # flush! emitter wraps those cells in `\e]8;;URI\e\\ … \e]8;;\e\\`); the
        # visuals are unchanged, only the hyperlink attribute is added.
        uri = "file:///tmp/report.csv"
        mb = MenuBar([MenuItem("File",
                               [MenuOption("Save copy", ""),
                                MenuOption("Open path", uri),
                                MenuOption("Quit")])])
        # the 2-arg String ctor is a leaf WITH href; the old ctors default to ""
        @test mb.items[1].options[1].options == MenuOption[]
        @test mb.items[1].options[1].href == ""
        @test mb.items[1].options[2].href == uri
        @test mb.items[1].options[3].href == ""
        @test !Tachikoma.has_children(mb.items[1].options[2])
        handle_key!(mb, KeyEvent(:down))               # open File
        tb = T.TestBackend(40, 8)
        render(mb, Rect(1, 1, 40, 3), tb.buf)
        @test length(mb._option_rects) == 3
        r1, r2, r3 = mb._option_rects
        # href row: every interior cell of the row carries the hyperlink
        @test all(c -> style_at(tb, c, r2.y).hyperlink == uri,
                  (r2.x + 1):(r2.x + r2.width - 2))
        # non-href rows keep the default empty hyperlink
        @test all(c -> style_at(tb, c, r1.y).hyperlink == "",
                  (r1.x + 1):(r1.x + r1.width - 2))
        @test all(c -> style_at(tb, c, r3.y).hyperlink == "",
                  (r3.x + 1):(r3.x + r3.width - 2))
        # the label text is unchanged (href is an attribute only)
        @test occursin("Open path", row_text(tb, r2.y))
        # hovered href row keeps the active style AND the hyperlink
        handle_key!(mb, KeyEvent(:down))               # hover 2
        @test mb.hovered_option == 2
        tb2 = T.TestBackend(40, 8)
        render(mb, Rect(1, 1, 40, 3), tb2.buf)
        @test style_at(tb2, r2.x + 3, r2.y).hyperlink == uri
        @test style_at(tb2, r2.x + 3, r2.y).bold
    end
end
