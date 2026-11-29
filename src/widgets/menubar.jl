# ═══════════════════════════════════════════════════════════════════════
# MenuBar ── horizontal pseudo-tab menu bar with box-drawn dropdowns
#            and cascading (nested) submenus
# ═══════════════════════════════════════════════════════════════════════

"""
    MenuOption(label[, options])

A single entry in a [`MenuBar`](@ref) dropdown. `label` is the text shown in
the row; giving `options` (a vector of nested [`MenuOption`](@ref)s) turns the
row into the parent of a cascading submenu. Passing plain strings creates leaf
children via `MenuOption(label, ["a", "b"])`; a bare `MenuOption(label)` is a
leaf (no children).
"""
struct MenuOption
    label::String
    options::Vector{MenuOption}
    href::String
end

MenuOption(label::AbstractString) = MenuOption(String(label), MenuOption[], "")
MenuOption(label::AbstractString, opts::AbstractVector{<:AbstractString}) =
    MenuOption(String(label), [MenuOption(String(s)) for s in opts], "")
MenuOption(label::AbstractString, opts::Vector{MenuOption}) =
    MenuOption(String(label), opts, "")
MenuOption(label::AbstractString, href::AbstractString) =
    MenuOption(String(label), MenuOption[], String(href))

has_children(o::MenuOption) = !isempty(o.options)

"""
    MenuItem(label, options)

A single menu in a [`MenuBar`](@ref). `label` is the text shown in the
pseudo-tab; `options` are the (possibly nested) [`MenuOption`](@ref) entries of
its dropdown. Plain strings are accepted and become leaf options.
"""
struct MenuItem
    label::String
    options::Vector{MenuOption}
end

MenuItem(label::AbstractString, options::AbstractVector{<:AbstractString}) =
    MenuItem(String(label), [MenuOption(String(s)) for s in options])

"""
    MenuBar(items; focused=false, tab_style=TabBarStyle(decoration=BoxTabs(box=BOX_ROUNDED)))

Horizontal menu bar rendered like a `BoxTabs` tab bar (3 rows of height) whose
pseudo-tabs each carry a dropdown of [`MenuOption`](@ref)s, opened by clicking
a menu or by pressing Enter/Space/Down while it has keyboard focus. The level-1
dropdown is drawn fused to the open pseudo-tab: its top border replaces the
band's bottom shelf row (`y+2`) so the tab reads as one unit with its choices.

Options with children open a **cascading submenu** to the right of their row
(any depth): hovering or clicking a parent opens its cascade, →/Enter/Space
descend from the keyboard (← or Esc pop back one level), and hovering another
row rebases the whole cascade stack. ↑/↓ move between options, Enter/Space
activates the highlighted one (defaulting to the last chosen level-1 option
per menu), and Esc or a click outside the pop-ups closes everything. Every
parent row carries a trailing `▸` at the box's right edge; the level-1 choice
marker (▸ + space) marks the last activated option when the menu re-opens and
the cascade chain paints its open-child anchor rows.

`handle_key!`/`handle_mouse!` return a Symbol: `:none` (not handled),
`:changed` (state changed, needs a redraw) or `:activate` (a leaf option was
activated — read `last_activation` for the full `[menu, o1, …, oi]` path,
including any cascaded ancestor indexes). Only leaf options activate.
Call [`hover_position`](@ref) from mouse-move handling to light the menu or
option under the cursor.

# Examples
```julia
mb = MenuBar([
    MenuItem("File", ["Add", "Save", "Quit"]),
    MenuItem("Settings", [
        MenuOption("Theme ▸", [MenuOption("kokaku"), MenuOption("paper")]),
        MenuOption("Mode ▸", [MenuOption("Light mode")]),
    ]),
]);
render(mb, Rect(1, 1, 40, 3), buf)
```
"""
mutable struct MenuBar
    items::Vector{MenuItem}
    active::Int              # keyboard-focused menu (1-based)
    open::Int                # 0 = none open, else index of the open menu
    choice::Vector{Int}      # last chosen LEVEL-1 option per menu (0 = none)
    focused::Bool
    tab_style::TabBarStyle{BoxTabs}
    hovered::Int             # menu under the mouse (0 = none)
    hovered_option::Int      # row under the mouse within the DEEPEST list (0 = none)
    last_activation::Vector{Int}   # full path [menu, o1, …, oi] of the last activation
    open_level::Vector{Int}  # cascade stack: indexes of open parent rows (empty = level 1)
    _item_rects::Vector{Rect}
    _option_rects::Vector{Rect}           # level-1 dropdown row rects
    _cascade_rects::Vector{Vector{Rect}}  # per open_level entry: its submenu row rects
end

function MenuBar(items::Vector{<:MenuItem};
    focused::Bool=false,
    tab_style::TabBarStyle=TabBarStyle(decoration=BoxTabs(box=BOX_ROUNDED)),
)
    MenuBar(collect(items), 1, 0, zeros(Int, length(items)), focused, tab_style,
            0, 0, Int[0, 0], Int[], Rect[], Rect[], Vector{Rect}[])
end

value(bar::MenuBar) = bar.open
focusable(::MenuBar) = true

_is_space(evt::KeyEvent) = evt.key == :space || (evt.key == :char && evt.char == ' ')

_option_len(o::AbstractString) = textwidth(o)

_render_menu_label!(buf::Buffer, x::Int, y::Int, label::String, sty::Style, max_x::Int) =
    set_string!(buf, x, y, label, sty; max_x=max_x)

# ── Option-tree helpers ──────────────────────────────────────────────

# The deepest option list the navigation currently works on: the level-1
# dropdown, or the cascade list at the end of `open_level`. Defensive walk:
# a stale index (menu re-synced while open) just shortens the walk — the
# render pass validates the stack for good.
function _current_options(bar::MenuBar)
    opts = bar.items[bar.open].options
    for lv in bar.open_level
        (1 <= lv <= length(opts) && has_children(opts[lv])) || break
        opts = opts[lv].options
    end
    opts
end

# The MenuOption at full path `p` (`p[1]` = the open menu index). Paths are
# built by `_option_at`/`_activate_option` and always index real rows.
function _option_at_path(bar::MenuBar, p::Vector{Int})
    cur = bar.items[p[1]].options
    for k in 2:length(p)
        cur = cur[p[k]]
        k < length(p) && (cur = cur.options)
    end
    cur
end

# Find the option under (x, y) as a FULL path [menu, o1, …, oi], or nothing.
# Cascades are checked deepest-first so a submenu drawn over a shallower box
# wins.
function _option_at(bar::MenuBar, x::Int, y::Int)
    # `_cascade_rects` may be stale (rebase/hover/keyboard changed the stack
    # since the last render) — only walk levels the stack still has.
    for lv in min(length(bar._cascade_rects), length(bar.open_level)):-1:1
        rects = bar._cascade_rects[lv]
        for (oi, r) in enumerate(rects)
            if Base.contains(r, x, y)
                return vcat([bar.open], bar.open_level[1:lv], oi)
            end
        end
    end
    for (oi, r) in enumerate(bar._option_rects)
        if Base.contains(r, x, y)
            return [bar.open, oi]
        end
    end
    nothing
end

# Rebase the cascade stack onto the option at full path `p`: the row's
# ancestors stay open; if the row itself has children its submenu opens too
# (`p[end]` included), a leaf keeps only the ancestors.
function _rebase_submenu!(bar::MenuBar, p::Vector{Int})
    empty!(bar.open_level)
    for k in 2:(length(p) - 1)
        push!(bar.open_level, p[k])
    end
    if length(p) >= 2 && has_children(_option_at_path(bar, p))
        push!(bar.open_level, p[end])
    end
    return
end

# Pop one cascade level (← / Esc): back to the parent list, hovering the
# row we just left.
function _pop_level(bar::MenuBar)::Symbol
    bar.hovered_option = pop!(bar.open_level)
    !isempty(bar._cascade_rects) && pop!(bar._cascade_rects)
    return :changed
end

# Truncate any cascade-stack entries that no longer correspond to a parent
# (e.g. the menu was re-synced while open), keeping `_cascade_rects` parallel
# to `open_level`. Rows are re-checked against the option tree, not the rect
# cache.
function _validate_open_level!(bar::MenuBar)
    opts = bar.items[bar.open].options
    k = 1
    while k <= length(bar.open_level)
        lv = bar.open_level[k]
        if 1 <= lv <= length(opts) && has_children(opts[lv])
            opts = opts[lv].options
            k += 1
        else
            break
        end
    end
    if k <= length(bar.open_level)
        resize!(bar.open_level, k - 1)
    end
    while length(bar._cascade_rects) > length(bar.open_level)
        pop!(bar._cascade_rects)
    end
    return
end

# ── Keyboard ─────────────────────────────────────────────────────────

function handle_key!(bar::MenuBar, evt::KeyEvent)::Symbol
    isempty(bar.items) && return :none
    if bar.open > 0
        _validate_open_level!(bar)      # re-base a stale cascade stack on the current tree
        opts = _current_options(bar)
        n = length(opts)
        h = clamp(bar.hovered_option > 0 ? bar.hovered_option : 1, 1, max(1, n))
        if evt.key == :escape      # Tachikoma's canonical Escape key symbol
            return isempty(bar.open_level) ? close_menu!(bar) : _pop_level(bar)
        elseif evt.key == :up
            n == 0 && return :none
            bar.hovered_option = mod1(h - 1, n)
            return :changed
        elseif evt.key == :down
            n == 0 && return :none
            bar.hovered_option = mod1(h + 1, n)
            return :changed
        elseif evt.key == :enter || _is_space(evt)
            if n == 0
                # an empty (deepest) list: close without activating, keeping
                # the pre-nesting empty-options semantics
                return close_menu!(bar)
            end
            if has_children(opts[h])
                push!(bar.open_level, h)
                bar.hovered_option = 1
                return :changed
            end
            return _activate_option(bar, vcat([bar.open], bar.open_level, h))
        elseif evt.key == :left
            if !isempty(bar.open_level)
                return _pop_level(bar)
            end
            return _jump_menu(bar, mod1(bar.open - 1, length(bar.items)))
        elseif evt.key == :right
            if isempty(bar.open_level)
                # at level 1 (no cascade) → still switches menus
                return _jump_menu(bar, mod1(bar.open + 1, length(bar.items)))
            end
            if n > 0 && has_children(opts[h])
                push!(bar.open_level, h)
                bar.hovered_option = 1
                return :changed
            end
            return :none
        end
        return :none
    else
        n = length(bar.items)
        if evt.key == :right || evt.key == :tab
            bar.active = mod1(bar.active + 1, n)
            return :changed
        elseif evt.key == :left || evt.key == :backtab
            bar.active = mod1(bar.active - 1, n)
            return :changed
        elseif evt.key == :down || evt.key == :enter || _is_space(evt)
            bar.open = bar.active
            m = length(bar.items[bar.active].options)
            bar.hovered_option = clamp(bar.choice[bar.active], 1, max(1, m))
            empty!(bar.open_level)
            empty!(bar._option_rects)
            empty!(bar._cascade_rects)
            return :changed
        end
        return :none
    end
end

function close_menu!(bar::MenuBar)::Symbol
    bar.open = 0
    bar.hovered = 0
    bar.hovered_option = 0
    empty!(bar.open_level)
    empty!(bar._option_rects)
    empty!(bar._cascade_rects)
    return :changed
end

function _activate_option(bar::MenuBar, path::Vector{Int})::Symbol
    bar.last_activation = path
    bar.choice[bar.open] = path[2]   # parents are never activatable → level-1 index
    bar.open = 0
    bar.hovered = 0
    bar.hovered_option = 0
    empty!(bar.open_level)
    empty!(bar._option_rects)
    empty!(bar._cascade_rects)
    return :activate
end

function _jump_menu(bar::MenuBar, idx::Int)::Symbol
    bar.open = idx
    bar.active = idx
    m = length(bar.items[idx].options)
    bar.hovered_option = clamp(bar.choice[idx], 1, max(1, m))
    empty!(bar.open_level)
    empty!(bar._option_rects)
    empty!(bar._cascade_rects)
    return :changed
end

# ── Mouse ────────────────────────────────────────────────────────────

function handle_mouse!(bar::MenuBar, evt::MouseEvent)::Symbol
    (evt.button == mouse_left && evt.action == mouse_press) || return :none
    # Options first: the dropdowns overlap the area below the band.
    if bar.open > 0
        p = _option_at(bar, evt.x, evt.y)
        if p !== nothing
            if has_children(_option_at_path(bar, p))
                # a parent row opens (or rebases) its cascade — no activation
                _rebase_submenu!(bar, p)
                bar.hovered_option = 1
                return :changed
            end
            return _activate_option(bar, p)
        end
    end
    for (i, r) in enumerate(bar._item_rects)
        if Base.contains(r, evt.x, evt.y)
            if i == bar.open
                return close_menu!(bar)      # toggle close
            else
                bar.open = i                 # switch the open menu
                bar.active = i
                bar.hovered = i
                bar.hovered_option = 0
                empty!(bar.open_level)
                empty!(bar._option_rects)
                empty!(bar._cascade_rects)
                return :changed
            end
        end
    end
    :none
end

"""
    hover_position(bar::MenuBar, x, y) -> Symbol

Update `bar.hovered` / `bar.hovered_option` from a mouse position and return
`:option` when over a dropdown entry (rebasing the open cascade stack onto
that row), `:item` when over a pseudo-tab, or `:none`. Call this from
mouse-move handling.
"""
function hover_position(bar::MenuBar, x::Int, y::Int)::Symbol
    bar.hovered = 0
    bar.hovered_option = 0
    if bar.open > 0
        p = _option_at(bar, x, y)
        if p !== nothing
            opt = _option_at_path(bar, p)
            _rebase_submenu!(bar, p)
            # a hovered parent shows its (newly opened) children list from the
            # top; a hovered leaf highlights its own row in the deepest list
            bar.hovered_option = has_children(opt) ? 1 : p[end]
            bar.hovered = bar.open
            return :option
        end
    end
    for (i, r) in enumerate(bar._item_rects)
        if Base.contains(r, x, y)
            bar.hovered = i
            return :item
        end
    end
    :none
end

# ── Rendering ────────────────────────────────────────────────────────

function render(bar::MenuBar, rect::Rect, buf::Buffer)
    ts = bar.tab_style
    box = ts.decoration.box
    rect.height < 3 && return
    y_top, y_mid, y_bot = rect.y, rect.y + 1, rect.y + 2
    empty!(bar._item_rects)
    empty!(bar._option_rects)
    empty!(bar._cascade_rects)

    # Baseline "shelf" — continuous with the open menu's color when open.
    baseline_sty = bar.open > 0 ? ts.active : ts.inactive
    for x in rect.x:right(rect)
        set_char!(buf, x, y_bot, box.h, baseline_sty)
    end

    cx = rect.x
    max_rx = right(rect)
    for (i, item) in enumerate(bar.items)
        tw = _option_len(item.label)
        tab_w = tw + 4          # │ + pad + label + pad + │
        (cx + tab_w - 1) > max_rx && break
        tab_start = cx
        is_open = i == bar.open
        is_hl = is_open || i == bar.hovered
        sty = is_hl ? ts.active : ts.inactive

        # Top border: ╭──────╮
        set_char!(buf, cx, y_top, box.tl, sty)
        for j in 1:(tw + 2)
            set_char!(buf, cx + j, y_top, box.h, sty)
        end
        set_char!(buf, cx + tw + 3, y_top, box.tr, sty)
        # Middle:     │ label │
        set_char!(buf, cx, y_mid, box.v, sty)
        set_char!(buf, cx + 1, y_mid, ' ', sty)
        _render_menu_label!(buf, cx + 2, y_mid, item.label, sty, cx + tw + 1)
        set_char!(buf, cx + tw + 2, y_mid, ' ', sty)
        set_char!(buf, cx + tw + 3, y_mid, box.v, sty)
        # Bottom: left continuous for EVERY tab — the open menu's dropdown is
        # drawn one row up (see _render_dropdown!) so its top border replaces
        # this shelf segment and the tab reads as joined to its choices
        push!(bar._item_rects, Rect(tab_start, y_top, tab_w, 3))
        cx += tab_w
    end
    # Clear the leftover band area past the last pseudo-tab.
    for x in cx:max_rx
        set_char!(buf, x, y_top, ' ', ts.inactive)
        set_char!(buf, x, y_mid, ' ', ts.inactive)
    end

    bar.open > 0 && bar.open <= length(bar.items) && _render_dropdown!(bar, buf)
    return
end

# One dropdown box: border + `opts` rows starting at (x, y) of width `w`.
# `hot` is the highlighted row (0 = none). Level-1 boxes pass `mark_choice=true`
# so the last-chosen option carries the 2-cell `▸ ` marker (cascades never
# mark — parents can't be activated). Parent rows (any level) get a trailing
# `▸` at `x + w - 2`.
# An option row whose `href` is set renders hyperlinked (OSC 8) — the
# `hyperlink` attribute only; the visual style is unchanged.
_option_row_style(row_sty::Style, o::MenuOption) =
    isempty(o.href) ? row_sty :
    Style(row_sty.fg, row_sty.bg, row_sty.bold, row_sty.dim, row_sty.italic,
          row_sty.underline, row_sty.strikethrough, o.href)

function _draw_menu_box!(bar::MenuBar, buf::Buffer, x::Int, y::Int, w::Int,
                         opts::Vector{MenuOption}, hot::Int, mark_choice::Bool)
    ts = bar.tab_style
    box = ts.decoration.box
    rects = Rect[]
    # Top border
    set_char!(buf, x, y, box.tl, ts.active)
    for j in 1:(w - 2)
        set_char!(buf, x + j, y, box.h, ts.active)
    end
    set_char!(buf, x + w - 1, y, box.tr, ts.active)

    for (oi, o) in enumerate(opts)
        ry = y + oi
        row_sty = oi == hot ? ts.active : ts.inactive
        marker = mark_choice && oi == bar.choice[bar.open] ? "▸ " : "  "
        # The box must FIT AROUND its entries: the label is ellipsized into the
        # interior (`w - 2` cells minus the 2 marker columns), so a row too long
        # for the buffer ends with '…' inside the box instead of text bleeding
        # under the border painted at `x + w - 1`.
        txt = marker * truncate_to_width(o.label, max(0, w - 4))
        pad = max(0, w - 2 - _option_len(txt))
        set_char!(buf, x, ry, box.v, ts.active)
        set_string!(buf, x + 1, ry, txt * repeat(" ", pad), _option_row_style(row_sty, o))
        has_children(o) && set_char!(buf, x + w - 2, ry, '▸', row_sty)
        set_char!(buf, x + w - 1, ry, box.v, ts.active)
        push!(rects, Rect(x, ry, w, 1))
    end

    yb = y + length(opts) + 1
    set_char!(buf, x, yb, box.bl, ts.active)
    for j in 1:(w - 2)
        set_char!(buf, x + j, yb, box.h, ts.active)
    end
    set_char!(buf, x + w - 1, yb, box.br, ts.active)
    return rects
end

function _render_dropdown!(bar::MenuBar, buf::Buffer)
    item = bar.items[bar.open]
    opts = item.options
    if isempty(opts)
        empty!(bar.open_level)
        empty!(bar._cascade_rects)
        return
    end
    _validate_open_level!(bar)
    ts = bar.tab_style

    # ── level-1 dropdown: fused to the open pseudo-tab ──
    tw = _option_len(item.label)
    w = max(maximum(o -> _option_len(o.label), opts; init=0) + 4, tw + 4)
    ir = bar._item_rects[bar.open]
    h = length(opts) + 2
    x = clamp(ir.x, buf.area.x, max(buf.area.x, right(buf.area) - w + 1))
    w = min(w, right(buf.area) - x + 1)   # never wider than the buffer
    y = clamp(ir.y + 2, buf.area.y, max(buf.area.y, bottom(buf.area) - h + 1))
    # The deepest open list is painted from `hovered_option`; a shallower box
    # paints its open-child anchor row — the "you are here" chain.
    hot = isempty(bar.open_level) ? bar.hovered_option : bar.open_level[1]
    rows = _draw_menu_box!(bar, buf, x, y, w, opts, hot, true)
    append!(bar._option_rects, rows)

    # ── cascades: one box per open level, sitting at the parent row's right ──
    parent_rows = rows
    parent_opts = opts
    for (lv, plv) in enumerate(bar.open_level)
        pr = parent_rows[plv]        # the parent row (rects of the box above)
        popts = parent_opts[plv].options
        cw0 = maximum(o -> _option_len(o.label), popts; init=0) + 4
        ch = length(popts) + 2
        cx = clamp(pr.x + pr.width - 1, buf.area.x,
                   max(buf.area.x, right(buf.area) - cw0 + 1))
        cw = min(cw0, right(buf.area) - cx + 1)
        cy = clamp(pr.y, buf.area.y, max(buf.area.y, bottom(buf.area) - ch + 1))
        chot = lv == length(bar.open_level) ? bar.hovered_option : bar.open_level[lv + 1]
        crows = _draw_menu_box!(bar, buf, cx, cy, cw, popts, chot, false)
        push!(bar._cascade_rects, crows)
        parent_rows = crows
        parent_opts = popts
    end
    return
end
