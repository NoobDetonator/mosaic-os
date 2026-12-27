# Calculator

Four modes in the same window. The bar at the bottom switches tabs.

## Math

Type the math and press Enter. The up arrow brings back the previous line,
as in a terminal.

- Operators: + - * / % ^ and ! (factorial)
- ^ groups to the right: 2^3^2 is 512, not 64
- -2^2 is -4, because the minus comes after the power
- Implicit multiplication: 2(3+4), 3pi, 2pi radius
- % is the remainder, not a percentage. For a percentage write 50/100

Variables: write radius = 12 and use radius in the next lines. The result
of the last line is always in ans. The footer shows what is defined.

F3 switches between degrees and radians. The footer shows which one is on.

F2 opens the button keypad. It shrinks the history instead of covering it.

The Functions button lists everything available, with one line about each:
sqrt, abs, floor, ceil, round, min, max, sin, cos, tan, asin, acos, atan,
ln, log, exp, hypot, gcd and lcm.

## Blocks

Pick the shape and the size, and it shows the drawing block by block along
with the count.

- Shapes: rectangle, box, circle, ellipse, cylinder, sphere, ellipsoid,
  dome, cone, diamond and triangle
- Hollow leaves only the wall; Wall is how thick it is
- PageUp and PageDown go through the layers of taller shapes
- The 3D box shows the built shape, and the arrows turn the camera

The circle uses the classic builder's rule: the centre of the block
against the radius. It gives 37 blocks for diameter 7 and 177 for 15, the
same numbers as the generators outside the game.

The fields come back with what the shape really used. A circle ignores the
depth and a sphere makes the three axes equal, so leaving what you typed
would lie about the drawing.

## Graph

Draws y = f(x). Use x as the variable.

- Up to two functions at once, in different colours
- Auto fits the height by itself; untick it to set the scale
- The arrows drag the graph, PageUp and PageDown zoom in and out
- The red bar in the middle is the reading: the footer shows the value

Where the function does not exist the drawing leaves a gap instead of a
vertical line. A jump larger than the screen is an asymptote, not a curve.

## Chests

Converts items to stacks and containers, both ways.

- Items: how many you have, and it says how many chests they fill
- Into: how many containers you have, and it says how many items fit
- St picks the stack size: 64, 16 or 1
- Rec picks the container: chest, double chest, barrel, shulker or hopper
- Read counts what is connected to the computer

CC does not say the maximum stack of each item, so the math uses the size
you picked above, not the one from the game. For an item that stacks to
16, change St by hand.
