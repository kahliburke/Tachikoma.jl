# ═══════════════════════════════════════════════════════════════════════
# TestBackend ── lightweight test harness for widget rendering
# ═══════════════════════════════════════════════════════════════════════

struct TestBackend
    width::Int
    height::Int
    buf::Buffer
end

function TestBackend(width::Int, height::Int)
    rect = Rect(1, 1, width, height)
    TestBackend(width, height, Buffer(rect))
end

function render_widget!(tb::TestBackend, widget; rect::Union{Rect,Nothing}=nothing)
    reset!(tb.buf)
    r = rect !== nothing ? rect : Rect(1, 1, tb.width, tb.height)
    render(widget, r, tb.buf)
    tb
end

function char_at(tb::TestBackend, x::Int, y::Int)
    in_bounds(tb.buf, x, y) || return ' '
    tb.buf.content[buf_index(tb.buf, x, y)].char
end

function style_at(tb::TestBackend, x::Int, y::Int)
    in_bounds(tb.buf, x, y) || return RESET
    tb.buf.content[buf_index(tb.buf, x, y)].style
end

function row_text(tb::TestBackend, y::Int)
    (y < 1 || y > tb.height) && return ""
    return join(cell_glyph(tb.buf.content[buf_index(tb.buf, x, y)]) for x in 1:tb.width)
end

function find_text(tb::TestBackend, text::AbstractString)
    for y in 1:tb.height
        row = row_text(tb, y)
        pos = findfirst(text, row)
        pos !== nothing && return (x=_column_at_byte(tb, y, first(pos)), y=y)
    end
    nothing
end

# Map a byte offset into `row_text(tb, y)` to the 1-based cell column that
# contains it. Each cell contributes its full glyph (base character plus any
# combining-mark suffix), matching `row_text`'s construction.
function _column_at_byte(tb::TestBackend, y::Int, byte_offset::Int)
    offset = 0
    for x in 1:tb.width
        offset += ncodeunits(cell_glyph(tb.buf.content[buf_index(tb.buf, x, y)]))
        byte_offset <= offset && return x
    end
    return tb.width
end
