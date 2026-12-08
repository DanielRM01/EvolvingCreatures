# Evolving Virtual Creatures in Godot 4

A reimplementation of Karl Sims, *Evolving Virtual Creatures* (SIGGRAPH 1994), in the
Godot 4.7 game engine. It has two additions of our own: muscles that drive joints to target
angles, and an optional **symmetric gene** that grows mirrored pairs of limbs.

The source code has no comments on purpose. This README explains how every part of the
code works.

## Acknowledgements

This project builds on the work of others, and we could not have got this far without it.

- **Karl Sims.** Everything here starts from his paper: the directed-graph genotype,
  nested neural graphs, how a creature grows from its genotype, the two environments and
  the genetic algorithm.
  > K. Sims. *Evolving Virtual Creatures.* Proceedings of SIGGRAPH '94, pp. 15–22, 1994.
- **Georgios H. Kavousanos.** His Unity implementation was a major inspiration for
  building this in Godot. He did not reproduce Sims exactly, but he showed several ways to
  use a game engine for this problem. We follow his overall structure: an evolution manager,
  environments that own their fitness function, and a sped-up simulation clock.
  ```bibtex
  @mastersthesis{kavousanos2020synthesizing,
    author  = {Kavousanos, Georgios H.},
    title   = {Synthesizing Morphologically Varied Artificial Life using Evolutionary Algorithms},
    school  = {Technical University of Denmark, Department of Applied Mathematics and Computer Science (DTU Compute)},
    address = {Kongens Lyngby, Denmark},
    year    = {2020},
    month   = jun,
    type    = {{M.Sc.} thesis}
  }
  ```
- **Silliang Song**, [Evolved_Virtual_Creatures](https://github.com/song88180/Evolved_Virtual_Creatures)
  (Python). GDScript's syntax is close to Python's, so his code was an especially useful
  reference when turning Sims's description into working code.
- **Claude (Anthropic)** helped us set up the implementation for the Godot engine
  specifically: Jolt physics, joints and motors, headless batch runs, and the audit
  scripts.

## Requirements

- [Godot 4.7.2](https://godotengine.org/download) (standard build, no .NET needed). The
  project uses the built-in **Jolt Physics** engine.
- Works on Windows, macOS and Linux.

## Running it (GUI)

1. Open Godot. In the Project Manager choose **Import**, select
   `EvolvingCreatures/project.godot`, then click **Import & Edit**.
2. Press **F5** (Run Project). A land evolution with 100 creatures starts automatically.
3. Use the panel on the right:
   - **Environment**: Land or Water.
   - **Genome → symmetric gene (mirrored twins)**: off reproduces Sims (1994); on enables
     our symmetric gene (see [The symmetric gene](#the-symmetric-gene)).
   - Population size, trial length and seed, then **Start new evolution**.
   - **Speed** slider: 1× to 40× (default 4×). The simulated time step stays 1/60 s at
     every speed, so results don't depend on this setting.
   - **Pause**, **Watch best** (shows the best creature so far on its own; click again to
     go back to the evolution), **Save best** (saves its genome as JSON) and **Load…**
     (replays a saved genome).
   - **Show best genotype graph** prints the best genome as a readable node and
     connection list.
   - A live plot shows best (gold) and mean (teal) fitness per generation.
4. Camera: drag to orbit, mouse wheel to zoom, middle-drag to pan, `F` to follow the
   creature that is furthest ahead, `Space` to pause, `R` to watch the best.

You can also pass arguments to a GUI run after `--`, for example
`-- --env=water --symmetry --seed=3 --pop=200 --speed=10`. To save a screenshot after
N seconds, add `--screenshot=user://shot.png --shot_after=20`.

## Headless batch runs (for experiments)

Run from a terminal inside the project folder. The Godot binary is
`Godot_v4.7.2-stable_win64_console.exe` on Windows and
`/Applications/Godot.app/Contents/MacOS/Godot` on macOS:

```bash
godot --headless --path . -- --run --env=land  --pop=100 --gens=50 --seed=1
godot --headless --path . -- --run --env=water --pop=100 --gens=50 --seed=1 --symmetry
```

| Flag | Default | Meaning |
|---|---|---|
| `--run` | – | Required: start a headless evolution |
| `--env=land\|water` | `land` | Environment |
| `--symmetry` | off | Enable the symmetric gene |
| `--pop=N` | 100 | Population size |
| `--gens=N` | 30 | Generations to run |
| `--seed=N` | random | Random seed (same seed and settings give the same run) |
| `--trial=S` | 10 | Simulated seconds per fitness test |
| `--batch=N` | 30 | Creatures simulated at once (max 31) |
| `--out=DIR` | see below | Output folder |

Headless runs go as fast as the CPU allows. By default each run writes to
`user://runs/<env>[_sym]_<date-time>/`, which is:

- Windows: `%APPDATA%\Godot\app_userdata\Evolving Virtual Creatures\runs\`
- macOS: `~/Library/Application Support/Godot/app_userdata/Evolving Virtual Creatures/runs/`
- Linux: `~/.local/share/godot/app_userdata/Evolving Virtual Creatures/runs/`

Each run folder contains:

- `evolution_log.csv`: one row per generation with best, mean and median fitness, the
  number of viable creatures, and complexity.
- `best_gen_###.json`: the best genome of each generation. **Load…** in the GUI replays
  any of them.
- `best_ever.json`: the best genome of the whole run.

## How it works

### Genotype (`scripts/genome/`)

A creature's genotype is a directed graph, and the graph can be recurrent
(Sims §2–3).

- **`genome.gd`**: the graph itself. `nodes[0]` is the root. The genome also holds a
  small set of *global neurons* that belong to no part and are copied only once into
  the creature. It can create a random genome, remove nodes the root can't reach
  (keeping node order so crossover stays meaningful), and repair references that
  mating made invalid by reassigning them at random, as Sims does. It also saves genomes
  to and loads them from JSON. Genomes saved before the symmetric gene existed still
  load.
- **`morph_node.gd`**: one kind of rigid part. It has box dimensions, a joint type,
  a ± limit for each degree of freedom, a recursive limit, its own local neurons, one
  effector per degree of freedom, and its outgoing connections. Joint types are rigid,
  revolute, twist, universal, bend-twist, twist-bend and spherical. In the joint frame,
  Z points along the child, X and Y are bend axes, and Z is the twist axis. New nodes are
  never rigid.
- **`morph_connection.gd`**: an edge from parent to child. It holds the parent face
  (±X/±Y/±Z), the position on that face (each coordinate in [-1, 1]), the orientation
  (pitch, yaw, roll) relative to the face normal, a scale for the whole child sub-tree,
  a `reflect` flag, a `terminal_only` flag, and our `symmetric` flag.
- **`neuron_gene.gd`**: a neuron with one of 23 functions: sum, product, divide,
  sum-threshold, greater-than, sign-of, min, max, abs, if, interpolate, sin, cos, atan,
  log, expt, sigmoid, integrate, differentiate, smooth, memory, osc-wave and osc-saw.
  Each function takes one to three inputs (Sims §3.2). New neurons are slightly more
  likely to be oscillators, since rhythm usually comes from them.
- **`neural_input.gd`**: one input wire. It reads either a constant or a weighted
  value from a neuron or sensor in the same part, the parent part, a child part (chosen
  by connection index) or a global neuron. Global neurons can also read from any of the
  first 16 part instances directly.
- **`gene_params.gd`**: legal bounds for every gene, the shared random number
  generator, the global `symmetry_enabled` switch, and Sims's rule for mutating scalars:
  add several random numbers so small changes are more likely than large ones, scale
  the change to the current value, sometimes flip the sign, then clamp to the bounds.

### Development: genotype → phenotype (`scripts/phenotype/phenotype_builder.gd`)

Starting from the root, the builder follows connections and creates one part per visit
(Sims §2):

- The **recursive limit** caps how many times a node can appear along the current path.
  This is how a single node can grow a chain of segments.
- **Terminal-only** connections apply only at the end of such a chain, for example a
  hand at the end of an arm.
- The child is attached to a point on the parent's face. The joint frame's Z axis
  follows the face normal, and the connection's orientation tilts it.
- **Reflection** mirrors the attachment across the parent's local X. The whole sub-tree
  inherits the mirroring, so a reflected limb is an exact mirror image.
- **Symmetric** connections also grow a mirrored twin (see below).

The output is plain data with no physics yet, so viability can be checked cheaply
first. A creature is discarded with fitness 0 if it has more than `max_parts` (20)
parts, or if two parts that are not directly connected overlap deeply. That check is an
oriented-box separating-axis test. Small overlaps are allowed because the physics
engine pushes them apart at the start, which matches Sims's short repel phase.

### Brain (`scripts/phenotype/brain.gd`)

The brain connects the neural graphs of every part that was actually built (Sims
§3.2–3.4). Each input becomes a (kind, reference, weight) triple: a constant, a neuron
output or a sensor value. An input that points at something this creature doesn't
have, such as the root's parent or a child that was never built, reads as 0. The brain
runs **two steps per physics step**, as in Sims. Effectors output values in [-1, 1],
one per degree of freedom of every non-root part.

Each part has 9 sensor slots: 3 joint angles and 6 face contacts. A contact reads +1
when the face touches something and -1 when it doesn't (`creature_part.gd`). Contact
sensors are on only on land, as in Sims. Photosensors are not implemented because the
distance fitness doesn't need them.

### Physical creature (`scripts/phenotype/creature.gd`)

Each part is a `RigidBody3D` box with density 100 kg/m³. Each non-root part connects to
its parent with a `Generic6DOFJoint3D`. Axes outside the joint type are locked. The
others are free within their ± limits.

#### Joints and muscles ("better joints")

Sims applied effector output directly as torque. That mode is still in the code
(`MUSCLE_MODE = TORQUE`), but the default is **SERVO**, which is more physically
plausible and much harder for evolution to exploit:

- **Effector → target angle.** The effector output `u` sets a target angle of
  `u × 0.9 × limit`, which always lies inside the joint's range.
- **Activation lag.** `u` reaches the muscle through a first-order lag of 0.05 s,
  starting from rest. Without the lag, evolution found brains whose outputs flipped
  every step, so the limbs buzzed at about 30 Hz and the creature vibrated along the
  ground instead of walking.
- **Muscles are Jolt joint motors.** Each free axis has a velocity motor with a torque
  cap. Jolt solves the motor together with contacts and the other joints, so the torque
  is equal and opposite on the two parts, like a real muscle. It stays stable for any
  limb size.
- **Speed and strength.** The motor turns the joint towards its target at
  `3 Hz × error`, never faster than `MAX_JOINT_SPEED` (8 rad/s, a muscle's maximum
  contraction speed). Maximum torque is proportional to the part's cross-section area,
  as in Sims (`STRENGTH_K` = 120 N·m per m²), so a limb that is too heavy for its
  muscle can't reach its target.
- **Springy muscles.** The torque cap grows with the error. It reaches full strength at
  0.25 rad and falls to 5 % at the target. A fin or leg therefore gives a little under
  outside forces and bends differently on the power stroke than on the recovery stroke.
  With Sims's water drag, a limb that moves rigidly back and forth along one path gets
  no net thrust, so swimmers need this give.
- **Pose error is a rotation vector.** The error is the rotation from the current pose
  to the target (axis × angle), not a difference of Euler angles, so it stays correct
  when a joint bends about several axes at once. It is expressed in the **child's**
  joint axes, because those are the axes Jolt's motors turn about. On the parent's axes
  the motors pushed slightly the wrong way once a joint bent about two axes, and the
  leftover "phantom" velocity turned into fake thrust in water.
- **Joint limits are enforced by the motors**, not by Jolt's built-in limits. A joint
  held against built-in limits on several axes keeps a large phantom velocity, which
  turns into sliding wherever parts touch the ground. A joint past its limit is turned
  back at `3 Hz × error` with up to 5× muscle strength, capped at `MAX_JOINT_SPEED`.
  Without the cap, joints chattered at 60 Hz and swimmers used the chatter as thrust.
  It turns back towards the muscle's target if the muscle is active, because aiming at
  the limit itself would leave the joint just past it and the muscle would never get
  control back. Otherwise it turns towards the nearest pose inside the limits.
- **Inactive muscle.** When no muscle is active, the motor is off and the joint swings
  freely.
- **Jolt sign.** Jolt turns motors the opposite way to Godot's angle convention, so
  motor speeds are negated (`MOTOR_SIGN`).
- **Solver accuracy.** `project.godot` raises Jolt's solver iterations to 20 velocity
  steps and 4 position steps for accurate joints.

#### Water drag

Following Sims §4, every outward-moving face gets a force against its normal velocity.
The force is proportional to the face area and to that velocity, with viscosity 25 and
no gravity. The velocity is measured from **how far the face actually moved** during the
last physics step, not from the velocity Jolt reports. Normally the two are the same.
When a joint constraint creates phantom velocity and then undoes it with position
corrections, the reported velocity would push on the water for motion that never
happened, and evolution would swim on that free thrust.

#### Exploit guards

Sims warns that evolution finds any energy leak in a simulation. The guards are:

- A creature is disqualified with fitness 0 if any part moves faster than 30 m/s or any
  joint comes more than 0.3 m apart.
- Muscles can't turn a joint faster than `MAX_JOINT_SPEED` (8 rad/s). Without this cap,
  evolution found tiny, very strong flippers that spun at about 47 rad/s, hit their
  limits and threw the body around.
- Joint limits are enforced softly with capped speed (see above).
- Water drag is measured from real motion (see above).
- All bodies have slight linear and angular damping (0.05, set in `project.godot`).
- In `TORQUE` mode the same idea uses torque instead:
  - Torque fades out near a joint limit, because pushing against a hard limit pumps
    energy into the solver.
  - A Hill-type force–velocity limit stops a muscle from adding torque once its joint
    turns at `MAX_JOINT_SPEED`.
  - `JOINT_DAMPING` adds internal joint damping.

### The symmetric gene

This is our addition and is not in Sims. With the switch on (GUI checkbox or
`--symmetry`), a new connection gets `symmetric = true` with probability 0.5, and
mutation can flip the flag.

- **Growth.** A symmetric connection grows its child **twice**: once as written, and
  once mirrored across the parent's local YZ plane. One gene therefore gives a mirrored
  pair of limbs that always mutate together. The twin is skipped when the attachment
  point lies on the mirror plane itself, because it would land on top of the original.
- **Twin parts.** Every part grown as, or under, a twin is marked `twin`. Neural
  references by connection index ("my child via connection *i*") always mean the
  original copy. A twin is reached only through its own parent and child links.
- **Mirrored motion.** Mirroring a pose keeps the bend about the joint's X axis but
  reverses rotations about Y (bend) and Z (twist). For twin parts, the brain therefore
  flips the sign of the joint-angle sensors and the muscle commands on the Y and Z axes.
  The twin sees a mirrored world and moves as the exact mirror image of the original,
  in sync with it.
- **Same results when off.** With the switch off, no random number is drawn for the
  flag, so a run with a given seed matches pure Sims mode exactly. Runs with the switch
  on are saved under `<env>_sym_…`, and the genome graph lists the gene as "symmetric".

### Environments (`scripts/environment/sim_environment.gd`)

Each environment owns its fitness function, as in Kavousanos §2.3.

- **Land** (Sims §5.2): gravity and a ground plane with friction. Before the trial, each
  batch first **settles** with no friction and no muscles until nothing moves (at most
  3 s). This stops creatures from gaining distance just by falling over. Fitness is the
  horizontal distance travelled by the centre of mass; vertical motion is ignored.
- **Water** (Sims §5.1): no gravity, viscous drag, and the trial starts at once.
  Fitness is the 3D distance travelled by the centre of mass. Floating plankton markers
  and a visual-only seabed make the motion visible.
- `final_phase_weight` (default 0) can add Sims's bonus for distance covered in the last
  30 % of the trial, which rewards continued movement over a single initial push.

### Genetic algorithm (`scripts/evolution/`)

- **`evolution_manager.gd`** follows Sims §6:
  - The best 20 % survive and stay in the population. Their offspring fill the other
    slots, in numbers proportional to fitness (with largest-remainder rounding).
  - Each child is made 40 % asexually (mutation), 30 % by crossover and 30 % by
    grafting. Children from mating are sometimes mutated afterwards at a reduced rate.
  - If generation 0 has fewer viable creatures than should survive, new random genomes
    replace the zero-fitness ones.
  - Creatures are evaluated in **batches** of up to 30. Each creature has its own
    collision layer, so creatures only collide with themselves and the ground.
- **`mutation.gd`** follows Sims's five steps (§6.1):
  1. Change node parameters.
  2. Add a random node.
  3. Change connection parameters and occasionally move a connection's target.
  4. Add or remove connections, while making sure the root keeps at least one.
  5. Garbage-collect anything that became unreachable.

  Mutation rates scale inversely with genome size, so each asexual child gets about
  1.5 mutations on average. The morphology graph is mutated first, then the neural
  graphs, because which neural sources are legal depends on the morphology. A new
  neuron that ends up with nothing reading from it is removed.
- **`mating.gd`** implements Sims's two mating operations (§6.2, Fig. 5):
  - **Crossover**: line up both parents' nodes in order and switch the copy source at
    crossover points. Global neurons are crossed the same way.
  - **Grafting**: copy parent 1, point one of its connections at a random node of
    parent 2, and append that node and its descendants.

### Main scene and UI

- **`scripts/main.gd`**: the entry point. It starts the GUI or a headless run and reads
  the command-line flags. The speed slider raises the physics tick rate and
  `Engine.time_scale` by the same factor, so the time step stays 1/60 s.
- **`scripts/ui/hud.gd`**: the control panel.
- **`scripts/ui/fitness_plot.gd`**: the fitness plot.
- **`scripts/ui/orbit_camera.gd`**: the camera. It orbits, zooms and pans, and follows
  the creature that is furthest ahead when following is on.

## Tests and audits (`tests/`)

All tests run headless:

```bash
godot --headless --path . res://tests/<test>.tscn -- <flags>
```

| Test | What it checks | Flags |
|---|---|---|
| `joint_test` | One limb driven at maximum input. The joint must stay inside its limit, settle on its target angle (`u × 0.9 × limit`), and the creature must not travel. | `twist` or `spherical` (default revolute) |
| `symmetry_test` | One symmetric leg gene driven by two different oscillators. The twin must be an exact mirror (same angle about X, opposite about Y/Z) and the body must not drift sideways. | `--joint=universal\|spherical\|twist\|revolute` |
| `physics_audit` | Random viable creatures whose muscles hold one constant command. A creature that can't change its pose can't propel itself, so steady travel after settling means the physics gives free motion. It also reports phantom joint velocity, which should be about 0. | `--seed=1 --n=30 --env=water` |
| `gait_audit` | Replays a saved genome exactly as evolution scores it and prints fitness, distance, foot **slip** (well below 1 means planted feet, 1 or more means sliding), the fraction of time the body drags on the ground, joint reversals per second (a few is a gait, tens is buzzing), and phantom velocity. | `--genome=<file.json> --env=water` |
| `replay_test` | Replays a saved genome and prints its trajectory every second. | `--genome=<file.json> --env=water --noeff` |

Evolved creatures can be sensitive to their exact start. On land, `gait_audit`
evaluates one creature instead of a batch of 30, so its settle phase can end at a
slightly different moment and fitness can differ a little from the value seen in
evolution.

## Experiment: symmetric gene vs. Sims

`symmetry_vs_no_symmetry/` (land) and `symmetry_vs_no_symmetry_water/` (water) hold
5 seeds × 2 settings. Every run used population 300 and 100 generations (one symmetric
land run stopped at 97). Each folder contains:

- `<config>_seed<N>/evolution_log.csv`: per-generation statistics of each run.
- `best_creatures/<config>_seed<N>.json`: the best genome of each run.
- `summary.csv`: one row per run.
- A side-by-side comparison video.

To reproduce a run, use the commands below. Run seeds 1–5, use `--env=water` for the
water folder, and change `--out` to match the run's folder name:

```bash
godot --headless --path . -- --run --env=land --pop=300 --gens=100 --seed=1 --out=symmetry_vs_no_symmetry/sims_seed1
godot --headless --path . -- --run --env=land --pop=300 --gens=100 --seed=1 --symmetry --out=symmetry_vs_no_symmetry/symmetric_seed1
```

| Best fitness after 100 gens (m) | Sims, mean of 5 seeds | Symmetric, mean of 5 seeds |
|---|---|---|
| Land | 17.4 | 28.3 |
| Water | 10.9 | 9.9 |

On land, the symmetric gene won on every seed. In water the result is mixed: the
symmetric gene won on 3 of 5 seeds but with a slightly lower mean. Load any
`best_creatures/*.json` with **Load…** to watch them.

## Tuning knobs

| Constant | File | Meaning |
|---|---|---|
| `MUSCLE_MODE` | `creature.gd` | `SERVO` (default) or `TORQUE` (Sims's original direct torque) |
| `STRENGTH_K`, `DENSITY`, `JOINT_DAMPING` | `creature.gd` | Muscle strength per m² of cross-section, body density, joint damping (TORQUE mode) |
| `SERVO_TARGET_RANGE`, `SERVO_RESPONSE_HZ`, `MAX_JOINT_SPEED` | `creature.gd` | Target range, muscle response, maximum joint speed |
| `MUSCLE_ACTIVATION_TIME`, `MUSCLE_FULL_ERROR`, `MUSCLE_MIN_STRENGTH` | `creature.gd` | Activation lag, muscle springiness |
| `LIMIT_RESPONSE_HZ`, `LIMIT_STRENGTH_K` | `creature.gd` | How hard joint limits push back |
| `MAX_SPEED`, `MAX_JOINT_GAP` | `creature.gd` | Blow-up detection |
| `viscosity`, `final_phase_weight` | `sim_environment.gd` | Water drag, late-trial bonus |
| `DIM_*`, `JOINT_LIMIT_*`, `MAX_NODES`, `MAX_CONNECTIONS`, `MAX_NEURONS_PER_NODE`, … | `gene_params.gd` | Gene bounds and genotype size caps |
| `population_size`, `survival_ratio`, `trial_time`, `max_parts`, `expected_mutations`, `settle_max` | `evolution_manager.gd` | GA settings |

## Project layout

```
project.godot, main.tscn       Godot project and main scene
scripts/genome/                genotype: graph, nodes, connections, neurons, gene bounds
scripts/phenotype/             development, brain, physical creature and parts
scripts/environment/           land / water and their fitness functions
scripts/evolution/             GA loop, mutation, crossover and grafting
scripts/ui/                    control panel, fitness plot, camera
tests/                         headless tests and audits
symmetry_vs_no_symmetry*/      experiment data (ignored by Godot via .gdignore)
```
