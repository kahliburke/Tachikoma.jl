using Tachikoma
const T = Tachikoma

println("Terminal: ", get(ENV, "TERM_PROGRAM", get(ENV, "TERM", "unknown")))
println()

T.detect_cell_pixels!()

println("Cell pixels:   ", T.CELL_PX[])
println("Text area px:  ", T.TEXT_AREA_PX[])
println("Sixel area px: ", T.SIXEL_AREA_PX[])
println()

replies = T._probe_terminal(T._probe_query(kitty_keyboard = true, kitty_graphics = true))
kitty_gfx = replies.kitty_graphics
kitty_kbd = replies.kitty_keyboard

println("Kitty graphics: ", kitty_gfx)
println("Kitty keyboard: ", kitty_kbd)
println()

proto = kitty_gfx ? T.gfx_kitty :
        (T.SIXEL_AREA_PX[].w > 0 || replies.da1_sixel) ? T.gfx_sixel : T.gfx_none
println("Would use: ", proto)
