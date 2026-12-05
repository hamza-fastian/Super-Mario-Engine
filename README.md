# Super Mario Engine

## Team (fill in)
| Name | Roll number | Modules |
|------|-------------|---------|
| Hamza   | | |
| Farooq  | | |
| Daniyal | | |

## Build and run (DOSBox)
    mount c C:\project
    c:
    build.bat        (needs NASM for DOS, or build with NASM on Windows first)
    MARIO.COM

## Controls
Left / Right (or A / D): move. Left Shift: run. Up arrow or Space: jump. P: pause.
Up / Down and Enter: menu. Esc: title, or exit from the title.
Hold T on the title screen: colour test.

## Memory
The frame buffer is the 64 KB segment right after the program segment (CS + 1000h).
It is used directly; it is not allocated through INT 21h.

## Game states
Title, Playing, Paused, Dying, Life lost, Win sequence, Level complete,
Game over, Exit. A jump table (state_table) picks the handler.

## Deviations and limitations
- The timer chip is set to 30 Hz while the game runs and restored on exit.
  The DOS time of day runs faster during that time.
- Up arrow also jumps (the manual lists Space).
- A and D also move the hero.
- Some procedures use global variables for working values.
- One level, no sound.
