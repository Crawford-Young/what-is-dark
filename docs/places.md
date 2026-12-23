# The seven places

Design notes for the course's seven phases (phase-4 spec §6). Each phase is an avoidance
behaviour, set in a real place from one life, where something happened that the runner
never faced. The place is built from memory, so it is **liminal**: true in its details and
wrong in its proportions, empty of people, and floating in the void.

Blender is the design source (`art/course/<nn>-<place>.blend`). These notes say what each
place must make the player feel. The `.blend` says how it looks.

## The life

The runner is never named or seen (founding §6). Seven places, seven ages, and one phrase
that runs through all of them: their father's **"Don't make a scene."** The dark quotes it
back in the second person, and its swallow lines come from these events.

| # | Phase | Place | Age | What happened |
|---|---|---|---|---|
| 1 | Distraction | School corridors | 10 | Pulled out of class and told in the corridor that Mum had gone |
| 2 | Busyness | Kitchen at night | 14 | The birthday dinner that burnt during the argument |
| 3 | Blame | The car, night road | 15 | The drive to give the dog away |
| 4 | Denial | Hospital waiting room | 19 | Called in to see Dad, and didn't go |
| 5 | Numbing | A party | 19 | The night of the funeral |
| 6 | Isolation | The empty house | 23 | Clearing the family house alone |
| 7 | Spiralling | The bedroom, repeating | 26 | Now: the months of not leaving it |

## Rules that bind every place

- **Empty.** No people, ever. A crowd shows up only as what it leaves behind: coats on
  pegs, chairs pushed back, cups set down.
- **One wrongness per place.** One proportion or behaviour the real place would never
  have. It is the place's signature, and it reads at speed, from first person.
- **Fragments in the void.** No skybox and no horizon. Every place ends in black, and its
  edges are already coming apart at loop 0.
- **One dominant light** per place, plus practical lights (lamps, screens, signs) that
  can fail one by one.
- **Readable at speed.** Every surface you can ride is lit and lighter than its
  surroundings, with a hard edge against the dark. Dressing never sits on a lip or seam
  or in a sightline corridor (spec §5.2): readability beats atmosphere.
- **Room for lingering** (spec, Carried forward). Each place gets one **memory object**
  in a quiet pocket off the racing line. It stays visible from the line, and stopping
  there costs time.
- **Ant scale, 3–5 minutes** (user rulings, 2026-10-23, #23 feel-ride). Every place is
  built at ant scale (≥ 100×; the rider's movement is unchanged, the world grows) and
  takes 3–5 minutes to ride. This replaces the ten-minute-lap spec's ~90 s per place. The
  school (corridor scale) predates the ruling; the kitchen is being rebuilt at 100× in #26
  (its first greybox stretch is below).

## The fade, every loop

Memory loosens loop by loop, and the place goes before the feeling does. The fade is
**visual only**: it never moves a collider. Erosion (`erosion_logic.gd`) owns geometry and
the pursuit (`void_logic.gd`) owns pressure.

| Loop | Colour | Detail | Light | Edges | Memory object |
|---|---|---|---|---|---|
| 0 | full | every label, poster and name legible | all practical lights on | void bites the far ends | lit, full colour |
| 1 | −20 % | text blurs to shapes | 1 in 6 practical lights dead | edges fray ~1 m | unchanged |
| 2 | −45 % | posters and labels blank, small props gone | 1 in 3 dead, the rest flicker | ~3 m | unchanged |
| 3 | −65 % | furniture loses its smaller parts (handles, legs) | half dead | ~6 m, walls thin to frames | starts to desaturate |
| 4 | −80 % | only silhouettes keep their mass | one light per room | ~10 m | dulled, and still lit |
| 5 (plateau) | −90 %, near-monochrome | surfaces you ride, plus their edge lines | the dominant light only | ~15 m, rooms read as islands | **the last coloured thing in the place** |

The memory object holds on longest because it is what the runner keeps. At plateau the
place is outlines in the dark, and the one thing in colour is the thing they never put down.

Blender and Godot play the same fade from the same tables (#24): the builder's scene through
`apply_loop`, the game through the sidecar. The game falls short of Blender's picture in haze,
bloom, see-through glass and bounced light, and on purpose it never opens a hole in what a rider
can stand on; the pipeline section of `CLAUDE.md` lists it all.

---

## 1 · Distraction: School corridors

**What happened.** Age ten, a Tuesday, mid-afternoon. Dad came in during maths and took
them out into the corridor. Mum had "gone to stay with Gran." They started crying. Dad
gripped their shoulder: *"Don't make a scene."* Through the wired-glass panel in the
classroom door, every face in the class watched. After that, they were always on their way
somewhere: the next bell, the next room, the next thing.

**Verb.** Bhop straights and open ground: long corridors, the hall and the gym. You
always have somewhere to be.

**Wrongness.** The corridor never ends, and every classroom is the same classroom: chairs
up on the desks, the blinds half down, the clock at 2:40. The bell rings and nobody comes.

**Landmark.** Lockers in endless ranks with the doors' wired-glass panels between them.
The panel is the image the player keeps.

**Palette and light.** Cold fluorescent green-grey (phase-2 tint). Ceiling panels in long
rhythm lines that draw the eye down the straight. Waxed linoleum with long reflections.
One red EXIT sign at the far end, never reached.

**Memory object.** A child's yellow raincoat still on its peg, the only one left. Its name
tag is blank, the writing worn off (the runner is never named). The other pegs are empty.

**Fade.** The art and timetables go first, then the names on the lockers, then the
fluorescents, in the order they would fail. At plateau there is one corridor of light,
the outlines of the lockers, and the coat.

**Loop-back.** It's the course start, so loop-back recognition depends on its look. Its
silhouette (ranks of lockers, a ceiling of light strips) must read in one frame, even
at plateau.

---

## 2 · Busyness: Kitchen at night

**What happened.** Age fourteen, Mum's birthday. They cooked for the first time, and the
card was already on the fridge. Dad came home late and the argument started in the
hallway. The pan burnt while they listened. Afterwards they cleaned: they wiped every
counter, scrubbed the pan and put everything away until 2 a.m., so nobody had to talk
about it.

**Verb.** Wall rides, climbs, furniture scale. You are always moving, and the route uses
the whole room on several levels (#26): floor, chair, table, counters, shelf.

**Wrongness.** Scale: they're a child on a giant's counters. Cupboard faces are ride
walls, and the gap between counters is a chasm. The oven clock reads **23:47** and never
changes. The tap runs and never fills the sink.

**Landmark.** The fridge, tall as a building, its door ajar and spilling cold blue light.

**Palette and light.** The warm amber of the cooker-hood bulb against the fridge's cold
blue. The two lights fight across the room. A wisp of smoke hangs near the ceiling.

**Memory object.** The burnt pan, scrubbed clean and set upside down on the drying rack.
The birthday card is on the fridge above it.

**Fade.** The fridge magnets and the card's writing go first, then the cooker-hood bulb.
At plateau only the fridge light is left: cold, blue and open.

**The course as built: greybox stretch 1 at 100× (#26 step 3, `just kitchen`).** Plain boxes,
no dressing, built at `reset_scene(..., scale=100)`: about **775 m** of line, to be ridden for
scale feel before the full ~2.8 km route. The floor is fragments in the void, so nothing but
the route stands under you. Three straight legs, Godot frame (the spawn's rug top is y 0):

1. **−z on the floor.** A 4 m-thick rug runs from the school door (the spawn, marker 0). A
   **crack** opens across it at 75 m: 3.0 m at loop 0, 7.5 m at plateau (0.9 m a loop; the
   near rug piece erodes back toward the spawn). Beside the counter (90 m tall, its body a
   `floor`: its top is the worktop) the rug ends at 150 m on a **76 m gap** in the floor tiles,
   with the bare floor 4 m lower beyond it. That gap is the **barrier**, crossed by the
   **wall ride with wall jumps** on the cupboard doors: 2 m-proud ride walls of 25 m at most,
   with 1 m recesses between them (past the 0.7 m ride rays, so they break the shell run and
   the chain carries over them). A ride alone sinks out; it takes 8–10 wall jumps at 11 m/s,
   5–6 at 17. The doors end 12 m over the rug and the panels above carry no ride, so chained
   wall jumps stop there (11.8 m at the highest) and never reach the worktop. The lip is split
   at an 8 m ride lane by the doors (`RugEnd_0`, declared the `wall_ride`) and the rest
   (`RugEnd_1`, declared the `barrier`), one verb per span. Turn left at 300 m, round the
   pedal bin.
2. **−x on the floor.** A second crack (3.0 → 7.5 m), then the **mandatory climb**: a stair
   of stacked slabs (books, at dressing) up to the chair seat, 22 risers of 2.05 m (under the
   2.51 m jump) on 6 m treads, with a 12 m landing halfway. Each slab runs on to the seat
   under the ones above, so no step reads as a span. The floor narrows to the stair's 24 m at
   its foot, so a fall off its side is a fall. Turn right on the seat, 45 m up, round the
   cereal box; a 6 m rail closes the foot of the chair's back, where the gaps between bare
   spindles would stop a rider who drifts wide.
3. **−z from the seat.** A second stair, 15 risers of 2 m with a landing, on a block standing
   against the chair, up to the table top (75 m). The door is at 766 m, near the table's far
   end. The finish is no stop: the loop keeps the rider's velocity, so speed carries into the
   next lap.

**What the barrier takes.** Speed on open floor has no cap: circling in the air on the rug
builds it for as long as a rider keeps turning, so 35.45 m/s (the harness's `TOP_SPEED`) is a
measured run, not a limit. Any bound on it is a choice, and the audit's
(`CourseLaw.barrier_holds`) is 15 s of perfect air strafing from that top speed, which the last
lap's finish can carry in: **72.85 m/s** by the landing. The rug (40 × 162 m) is big enough to
build all of it. Every barrier gets the same bound, even one with only small floors before it: a
small floor does cap circling, but a rider hops from floor to floor without losing speed, so
what he built earlier on the route still counts. By the law, which allows for the 4 m drop and
the rider's body, jumping the gap without touching a door takes **73.69 m/s**, held from the lip
to the landing. Strafing for 15 s doesn't give him that by then, so the barrier holds, with 0.9
m of gap to spare. In scripted flights the slowest straight jump to cross left the lip at 74.45
m/s; strafing over the gap gains speed on the way, and the slowest rider to cross like that left
at 73.55. A scripted rider circling for up to 15 s, with the void held off, left the lip at 60
m/s at best. At plateau the void catches him long before that (30 m/s at best).

Those 15 s end at the landing, so the flight is part of them. Read the other way, as 15 s before
the lip and perfect strafing over the gap on top, the reach is 76.10 m on paper against the 76 m
gap, though no scripted flight that left the lip at 72.85 to 73.45 m/s crossed it. Kicks off the
doors on the run-up are not counted either: they start before the lip, and a rider on them is on
the wall ride.

The bound stops at 15 s of circling. On loop 0 there is no void on the start stretch
(pursuit begins at 150 m, `VoidLogic.OPENING_END`), so nothing ends a longer circle there, and a
rider who keeps at it past 15 s is not covered: he may reach the speed that clears the gap.

That bound covers speed from air strafing alone, a jump off level ground and nothing touched over
the gap. The rug and the floor past the gap are that shape. The audit also fails a barrier for two
things around it: a surf ramp before it on the route, and an easier jump than the one over the gap,
off a block or higher floor riders can get onto first, or on to any floor they can hop to the far
one from.

**The audit doesn't read wall jumps.** A box near the far lip, or a post in the gap, can carry a
rider who falls short: he kicks up it, or hops from it on to a wall. Off an untagged tower beside the
edge, 73 to 84 of 200 riders crossed a gap the audit passes; off the same tower tagged, none. So tag
every box near a barrier `ride=False` in the builder, and fly it before trusting it. The same goes
for any other shape: it can pass the audit and still be crossed. The other limits known so far are
in the comment on `CourseLaw.barrier_holds`.

**The turns.** The void reads progress along the line, so a rider must gain progress on every
line he can stand on. At a square corner he doesn't: the whole detour outside it projects onto
one point. So the line rounds each turn on a 22 m arc, and the floor outside it ends 12 m off
the line at the first turn and 10 m at the second. A pedal bin (24 m square) and a cereal box
fill the inside of each from 10 m off. The arc is wider than the 20 m of floor inside it, so a
landing behind either block, however fast the jump, still walks the ±10 m progress window
round to the next leg. `tests/unit/test_kitchen_route.gd` sweeps the standable lines.

Nine markers stand on wide `marker_floor` slabs that never erode (0, 112, 236, 331, 391, 471,
550, 656, 731 m), all on a straight. The widest step, 124 m, spans the barrier. Only the
cupboard doors carry a wall ride; every other box is `ride: false`. The near wall is solid only
behind the rug; the room's other walls, the ceiling (240 m), the wall cupboards and the fridge
are visual context, out of reach. `just audit kitchen` finds nothing (empty baseline).

**Place control at 100× (#26 step 2b).** A rider is reset when more than **6 m under the
line** at their progress (`fall_depth` 6, from the sidecar), not under one plane: a missed
step on the stair is a reset, not a ride along the floor below. The sidecar's `fall_y` stays the
backstop and the audit's ray depth, derived by the exporter as the lowest ridden top − 6 m
(−10.0: the bare floor). Progress is **windowed** (±10 m of the last frame, reseeded at the
marker on every respawn), so a stacked or neighbouring leg never captures it. Plateau fog is
**0.0025 /m** (31 % fogged at 150 m, 71 % at 500 m). The void's sheet is 1000 × 480 × 500 m,
reaching 240 m under the line; the route never doubles back, so the sheet never covers a leg
ahead.

**The look lab (#23, `just kitchen-look`).** The dressed 10× kitchen, no longer a place in the
game: #26 rebuilds the place at 100×. The hob run (Godot −x) and the sink run (+x) face each other
across the chasm, worktop top at 9 m. Each run is a fixed back slab (|x| 4.0–9.6, where the
markers stand) and a front strip that erodes on x toward it, pinned at the seam. That makes
the chasm **3.0 m at loop 0 and 7.5 m at plateau** (0.9 m a loop). Both crossings run
straight across (z −24 and −34.5), so neither is ever longer than the chasm. Six gaps are
**barriers**, built never to be crossed: a barrier must take more speed than a
15 s run-up builds (#26), and these (hob run 8.5 m and 12.5 m, the broken sink run 8.5 m; slab
and strip each) don't — they were hopped at carried speed, so this room is a look lab. The
12.5 m one is crossed only by the cupboard-face wall ride off the microwave. Behind those three
gaps the back wall is **open** from the floor to the cupboards' underside (each gap ±1.05 m),
so no low wall ride crosses a barrier: a rider who flies in falls and resets. Markers stand 0 /
40.3 / 56.3 m along the line, and the door at 89.6 m is the landing by the rack. The calendar
hangs on the sink-side wall across the first crossing.

---

## 3 · Blame: The car, night road

**What happened.** Age fifteen, after the divorce. Dad drove them and the dog, Biscuit,
two hours to a farm because "the flat doesn't allow dogs." They spent the whole drive
shouting that it was Mum's fault. Biscuit's lead lay on the back seat on the way home.

**Verb.** Kickers and aggressive verticality: outward force. The first hard-stop
obstacles.

**Wrongness.** The road is inside the car, and the car is inside the road. Seat backs
rise like cliffs, the dashboard is a ridge, and the windscreen opens onto a motorway that
loops back under itself. The headlights don't move, and the cat's eyes never get closer.

**Landmark.** A sodium-lit overpass, and the dashboard's green clock.

**Palette and light.** Sodium orange street light in passing bands, red tail lights
ahead that never get closer, and the green dashboard.

**Memory object.** The dog's lead, coiled on the back seat. The empty water bowl sits in
the footwell.

**Fade.** The street lights die one by one, back to front. At plateau there is the
dashboard glow, the outlines of the seats, and the lead.

---

## 4 · Denial: Hospital waiting room

**What happened.** Age nineteen. Dad had a heart attack, and they waited six hours in
plastic chairs. A nurse called the name and said he was asking for them. They said they'd
just grab a coffee first, said they were fine, and sat back down. He died before they
went in. The dark's line: *"You said you were fine."*

**Verb.** Gates: doors and curtains you look at, click away, and pass. You face the door
and never go through it to *him*. Open-once gates here, taught before the timed ones.

**Wrongness.** The ticket display counts **backwards**. The chair rows go on past the
walls. Every door has a name plate, and every plate has the same name.

**Landmark.** The ticket display, red numbers in the dark, and the rows of linked chairs.

**Palette and light.** Pale washed blue-white (phase-2 tint), flat and shadowless, the
kind of light that makes everyone look ill. The vending machine glows warm in a corner.

**Memory object.** A paper cup of vending-machine coffee, full and cold, on the chair
arm. A visitor badge sits next to it.

**Fade.** The door plates go blank first, then the chairs lose their legs and float.
The ticket display is the last practical light left: at plateau it counts down to
nothing.

---

## 5 · Numbing: A party

**What happened.** Age nineteen, the night of the funeral. A friend said come out, so
they went, drank whatever was handed to them, and danced until they couldn't feel their
feet. Their phone buzzed fourteen times in their pocket. It was Mum. They didn't look.

**Verb.** Surf and hop chains. You never touch down and you never feel the impact.

**Wrongness.** The floor tilts into surf ramps, as if the room were sliding off. The music
is heard from underwater, muffled and a beat behind, and the strobe freezes the room
between flashes.

**Landmark.** The staircase from the hallway down into the room, stretched into a long
surf ramp, with the bannisters as lip edges.

**Palette and light.** Magenta and violet wash, the one saturated place in the course.
A white strobe, slick floors with smeared reflections, and haze.

**Memory object.** A phone on the edge of the kitchen-island ramp, face down, lighting up
with **14 missed calls**.

**Fade.** This place fades **backwards**: the colour drains, but the strobe gets
brighter and faster, until at plateau the room is a white flash and black. Numbing
doesn't fade, it gets louder. Only the phone's screen keeps any colour.

---

## 6 · Isolation: The empty house

**What happened.** Age twenty-three. Mum moved to a flat after selling the family house,
and they cleared it alone over one weekend. They didn't call anyone for help. Their
height marks were still on the kitchen door frame, and they painted over them before
the buyers came.

**Verb.** Precision gaps and chasms: everything spread apart, nothing in between, no
margin. Timed gates show up here, and the pressure peaks.

**Wrongness.** The rooms have come apart: each one hangs on its own in the void, joined
by doorways with the floor gone. The paler rectangles where pictures hung are the only
light sources in the room.

**Landmark.** The kitchen door frame standing alone on an island, with the height marks.

**Palette and light.** Dusty, low winter daylight through curtainless windows that look
out onto void. Cold grey walls, warmer pale patches where the furniture stood, and dust
hanging in the light.

**Memory object.** The door frame with the pencil height marks, half painted over.

**Fade.** This place is built to vanish: its small stepping platforms are the erosion
targets (spec §7, R9). Each loop the walls between the rooms thin to studs, then the
rooms drift further apart. At plateau the door frame stands alone in its own light.

---

## 7 · Spiralling: The bedroom, repeating

**What happened.** Age twenty-six, now. After a winter of the same bedroom: curtains
closed, phone face down, the alarm snoozed into the afternoon. Nothing happened here.
That is what happened.

**Verb.** Lip-to-lip surf and everything combined. You never break contact and you never
land. It feeds the compression sprint into the light-door.

**Wrongness.** The same bedroom repeats, each copy a little smaller. Doors shrink until
the last one is the light-door. The ceiling fan turns very slowly in every copy, in sync.

**Landmark.** The light-door: a thin warm line under the bedroom door, the only warm
light this deep. It grows through the zone until it is the exit.

**Palette and light.** Blue phone-screen light and grey curtain glow, with the warm line
under the door getting brighter ahead.

**Memory object.** The alarm clock, flashing **12:00** after a power cut nobody reset.

**Fade.** This place fades least, because it is the present. Each loop the copies shrink
faster and there are more of them, and the line of light under the door gets brighter.
At plateau the light-door is the only thing in colour in the whole course.

---

## Seams between places

Places join through liminal seams (founding §3), each one a thing that could be in
both rooms: a door, a corridor, a stair. Each seam hides the ring and doesn't announce
the next place, so the new place turns up halfway through a stride.

| From → to | Seam |
|---|---|
| School → Kitchen | A school corridor door opens onto the kitchen floor, at giant scale |
| Kitchen → Car | The back door opens onto the passenger seat |
| Car → Hospital | The windscreen becomes the hospital's automatic sliding doors |
| Hospital → Party | The corridor past the doors you never opened turns into the party's hallway |
| Party → House | The party stairs keep going down into the empty house's hall |
| House → Bedroom | The last island is the landing outside their bedroom door |
| Bedroom → School | The light-door: a white flash, mid-stride in the first corridor (spec §3) |
