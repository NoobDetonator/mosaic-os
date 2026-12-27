# The interface of a program

Every Mosaic program is built with `mosaic.ui`. This guide shows the
widgets, how they arrange themselves in the window, and the pattern that
makes your program look like part of the system.

## The shape of a program

```
+------------------------------------------+
| Title                               _ + x|
| content: list, fields or drawing         |
|                                          |
| footer: how many, state, what happened   |
| [Open] [New] [Delete]                    |
+------------------------------------------+
```

- **Buttons at the bottom**, on the last row
- A dark **footer** right above, with the state in one short sentence
- **Content** in all the rest of the window
- The title is already on the window bar: do not repeat it inside

In code:

```lua
local ui = mosaic.ui
local f = ui.form()
local list

local bar = ui.row(f, { bottom = 0, items = {
  { text = "&Open", onClick = function()
    local it = list:getSelected()
    if it then ui.msgbox(it, "Opened") end
  end },
  { text = "&Close",
    onClick = function() f:stop() end },
} })
local status = f:add(ui.status {
  above = bar, text = " 3 items" })
list = f:add(ui.list {
  x = 1, y = 1, w = "fill", fillTo = status,
  items = { "Wheat", "Carrot", "Potato" },
  empty = "Nothing planted yet." })

f:run()
```

Copy this skeleton and replace the middle.

## Place and size

The window changes size all the time: people drag it, maximise it, send it
to a monitor. Instead of doing the math, say where the widget goes:

| you write | what happens |
|---|---|
| `x = 2, y = 3` | fixed column and row |
| `w = 20` | 20 columns |
| `w = "fill"` | the full width |
| `w = -3` | the width minus 3 |
| `h = "fill"` or `h = -2` | the same, for the height |
| `right = 0` | against the right edge |
| `bottom = 0` | last row; `bottom = 1`, the one above it |
| `above = other` | the row right above another widget |
| `fillTo = other` | goes down to where another widget starts |

**Order matters.** An anchor only sees widgets already in the form. So
build from bottom to top: buttons, footer, and the list last.

A negative `x` does not stick to the right: it goes off screen. That is
what `right` is for.

Content taller than the window scrolls by itself. A widget with
`pinned = true` stays put while the rest scrolls.

## The widgets

Every widget goes in with `f:add(...)`, which returns it for you to keep.

Changed one of its fields by hand, like `label.text`? Set `f.dirty = true`
so the screen is drawn again.

### label and text

`ui.label` is one line. `ui.text` is a paragraph that wraps and scrolls.

```lua
f:add(ui.label { x = 2, y = 2, text = "Name:" })
f:add(ui.label { x = 2, y = 3, w = -2,
  text = "A blue hint", fg = theme.mutedFg })
f:add(ui.text { x = 2, y = 5, w = -3, h = 4,
  text = "A long text..." })
```

### status

The footer. It comes with the right colour and width; use `above = bar`,
or nothing to sit on the last row. Start the text with a space.

### button and row

```lua
f:add(ui.button { x = 2, y = 4, text = "&Water",
  onClick = water })
```

The `&` marks the shortcut letter: Alt+W triggers it. `disabled = true`
dims the button; use it when there is nothing to act on.

For a row, use `ui.row`: when the buttons do not fit it goes up one line
instead of letting the last one vanish. The buttons are in `bar.buttons`.

### textbox

```lua
local box = f:add(ui.textbox {
  x = 2, y = 3, w = -3,
  placeholder = "plant name",
  onEnter = function(self, text) add(text) end,
})
box:setText("wheat")
```

What was typed is in `box.text`, always as text: use `tonumber` for
numbers. Other fields: `mask = "*"` hides a password, `maxLen` limits it,
`onChange` tells you about each letter.

### list

```lua
local list = f:add(ui.list {
  x = 1, y = 1, w = "fill", fillTo = status,
  empty = "No plants. New creates one.",
  render = function(p)
    return " " .. p.name .. " " .. p.age
  end,
  onSelect = function(_, p) show(p) end,
  onActivate = function(_, p) open(p) end,
})
list:setItems(plants)
```

- `onSelect`: single click or arrow
- `onActivate`: double click or Enter
- `onContext(list, item, index, x, y)`: right button
- `list:getSelected()` returns the item; `list.selected`, its position
- `list:setItems(items, true)` swaps the items and keeps the selection
- an item `{ header = true, text = "Section" }` separates groups
- `empty` shows when there is nothing: say what to do, not just "empty"

### checkbox, dropdown and progress

```lua
f:add(ui.checkbox { x = 2, y = 2,
  text = "&Refill by itself", checked = true,
  onChange = function(_, on) auto = on end })
f:add(ui.dropdown { x = 2, y = 4, w = 14,
  items = { "north", "south" }, selected = 1,
  onChange = function(_, item) go(item) end })
local p = f:add(ui.progress {
  x = 2, y = 6, w = -3, value = 3, max = 10 })
```

### iconview and group

`ui.iconview` is the icon grid of the desktop: it takes
`{ name = , icon = }` in `setEntries`, and has the same `onSelect`,
`onActivate` and `empty` as the list. `ui.group` is a frame with a title
around fields about the same subject.

## Tabs

Give each widget a tab name and choose which one to show. A widget without
`tab` shows in all of them.

```lua
local ui = mosaic.ui
local f = ui.form()

ui.row(f, { bottom = 0, items = {
  { text = "&Panel", onClick = function()
    f:showTab("panel") end },
  { text = "&Options", onClick = function()
    f:showTab("options") end },
} })
f:add(ui.label { x = 2, y = 2, tab = "panel",
  text = "Everything is watered." })
f:add(ui.checkbox { x = 2, y = 2,
  tab = "options", text = "Water by itself" })

f:showTab("panel")
f:run()
```

## Questions and notices

```lua
ui.msgbox("Done.", "Garden")
if ui.confirm("Delete all?", "Garden") then
  clear()
end
local name = ui.prompt("Name:", "", "Garden")
if name then create(name) end
```

`prompt` returns nil if the person cancels. For a menu:

```lua
local i = ui.menu({ "Water", "Harvest" }, 5, 3)
if i == 1 then water() end
```

The optional fourth value is the width. `confirm` is for what cannot be
undone; for the rest, do it and show it in the footer.

`mosaic.notify` warns even with the window behind the others. Use it for
what the person is waiting for, not for every click.

## Colours

The system has a single look. Ask for the colour by its role, in
`mosaic.theme`:

| role | where |
|---|---|
| `appBg`, `appFg` | background and text of the window |
| `inputBg`, `inputFg` | fields and lists |
| `mutedFg` | hints, captions, secondary text |
| `selBg`, `selFg` | what is selected |
| `statusBg`, `statusFg` | footer |
| `toastBg`, `toastFg` | attention |
| `errorBg`, `errorFg` | error |

**Attention and errors are a coloured background, never coloured
letters.** Red, orange or green written on the gray cannot be read:

```lua
local function warn(text)
  status.text = " " .. text
  status.bg = theme.errorBg
  status.fg = theme.errorFg
  f.dirty = true
end
```

Gray is the colour of empty: do not use it in a bar or a graph.

## Time, network and other events

`f.onEvent` gets everything before the widgets. Return `true` for what you
handled.

```lua
local ui = mosaic.ui
local f = ui.form()
local clock = f:add(ui.label {
  x = 2, y = 2, w = -2 })
local timer = os.startTimer(1)

f.onEvent = function(_, ev, id)
  if ev == "timer" and id == timer then
    timer = os.startTimer(1)
    clock.text = os.date("%H:%M:%S")
    f.dirty = true
    return true
  end
end

f:run()
```

The same place works for `redstone`, `rednet_message` and `peripheral`.

Do not use `sleep` inside an `onClick`: while it sleeps the window does
not answer. For a long task, show the progress:

```lua
local busy = ui.busy("Garden", "Harvesting...")
for i = 1, 10 do
  harvest(i)
  busy.set(i / 10)
end
busy.close()
f.dirty = true
```

Two form callbacks: `f.onResize` runs after the window changes size, and
`f.onDraw(f, t)` runs before the widgets, to draw on the background.

## Keyboard

It already works without you doing anything: Tab moves between widgets,
arrows and Enter in the list, Alt with the letter on the button. For Enter
and Esc to work anywhere in the window, keep the buttons:

```lua
f.defaultButton = bar.buttons[1]
f.cancelButton = bar.buttons[2]
```

Do not use Ctrl+T, Ctrl+R or Ctrl+S: the computer keeps them.

## On a monitor

Any program can go to the wall, and whoever used the anchors does not need
to change anything. But there is no keyboard and no dragging there, only
one touch at a time. If an action only exists as a key, add a button too.

## Drawing

For graphs and images, `pixel` splits each letter into 2 x 3 points:

```lua
local ui = mosaic.ui
local pixel = mosaic.lib("pixel")
local f = ui.form()

f.onDraw = function(_, t)
  local w, h = t.getSize()
  local c = pixel.new(w, h)
  c:clear(colors.black)
  c:line(1, 1, w * 2, h * 3, colors.lime)
  c:render(t, 1, 1)
end

f:run()
```

Each letter on screen takes only two colours, and no text fits along with
the drawing. It is for images, not for buttons.

For an icon, `mosaic.lib("icons").draw(t, "music", 2, 3, theme.appBg)`.
The last colour is the background.

## Check before publishing

- Buttons at the bottom, footer above them, content in the rest
- An empty list says what to do
- A button with no use is dimmed
- No red, green or orange letters on the gray
- No accents in the text: the computer screen cannot draw them
- It opens at 26 x 10 and maximised with nothing out of place
- It can be used with only the mouse, and with only the keyboard
