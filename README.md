# Evolving Virtual Creatures in Godot 4

This project reimplements Karl Sims, *Evolving Virtual Creatures* (SIGGRAPH 1994) in the
Godot 4.7 game engine. It does what Kavousanos (2020) did in Unity, and the overall
structure follows his design: an evolution manager, environments that own their own
fitness function, and a sped-up simulation clock. The genotype, development and
reproduction follow Sims's paper.

## Running it

1. Start `Godot_v4.7.2-stable_win64.exe`. In the Project Manager choose **Import**,
   select `EvolvingCreatures/project.godot`, then **Import & Edit**.
2. Press **F5** (Run Project). A land evolution with 100 creatures starts automatically.
3. In the panel you can choose **Land** or **Water**, set the population size, trial
   length and seed, then click **Start new evolution**. The speed slider runs the
   simulation up to 40× faster.
   - **Watch best** shows the best creature so far on its own. Click it again to go
     back to the evolution.
   - **Save best** saves that creature's genome as JSON. **Load…** opens a saved
     genome and replays it.
   - Controls: drag to orbit, mouse wheel to zoom, middle-drag to pan, `F` to follow
     the creature that is furthest ahead, `Space` to pause, `R` to watch the best.

### Headless batch runs (for the report's experiments)

Run from a terminal (PowerShell) inside the project folder:

```
Godot_v4.7.2-stable_win64_console.exe --headless --path . -- --run --env=land --pop=100 --gens=50 --seed=1
Godot_v4.7.2-stable_win64_console.exe --headless --path . -- --run --env=water --pop=100 --gens=50 --seed=1
```

Optional flags: `--trial=10` (simulated seconds per test), `--batch=30`,
`--out=C:/some/folder`. These runs go as fast as the CPU allows. Each run writes the
following to `%APPDATA%/Godot/app_userdata/Evolving Virtual Creatures/runs/<env>_<time>/`
(or to the folder given with `--out`):

- `evolution_log.csv`: one row per generation with best, mean and median fitness, the
  number of viable creatures, and complexity.
- `best_gen_###.json`: the best genome of each generation. You can load these in the
  GUI and replay them.
- `best_ever.json`

## How the code maps to the papers

| Paper concept | Where |
|---|---|
| Directed-graph genotype. Each node is a part with dimensions, joint type, joint limits, recursive limit, local neurons and connections (Sims §2) | `scripts/genome/morph_node.gd`, `genome.gd` |
| Connection with position on the parent surface, orientation, scale, reflection and a terminal-only flag (Sims §2) | `scripts/genome/morph_connection.gd` |
| Nested neural graphs: sensors, 23 neuron functions, effectors, plus global neurons not tied to a part (Sims §3) | `scripts/genome/neuron_gene.gd`, `neural_input.gd`, `scripts/phenotype/brain.gd` |
| Growing the phenotype: trace the graph from the root, with recursive limits, terminal-only connections and mirrored sub-trees (Sims §2) | `scripts/phenotype/phenotype_builder.gd` |
| Joint-angle and per-face contact sensors; effector strength proportional to cross-section area; two brain steps per physics step (Sims §3) | `scripts/phenotype/creature.gd`, `creature_part.gd` |
| Water: no gravity and viscous drag on each moving face. Land: gravity, ground with friction, and a frictionless settling phase before the trial (Sims §4–5) | `scripts/environment/sim_environment.gd`, `creature.gd` |
| Fitness = distance travelled by the centre of mass. Vertical motion is ignored on land. The fitness function belongs to the environment (Kavousanos §2.3) | `SimEnvironment.fitness()` |
| Viability checks: too many parts or interpenetrating parts → fitness 0 (Sims §5) | `PhenotypeBuilder`, `EvolutionManager._next_batch()` |
| Survival ratio 1/5; survivors are kept; offspring count proportional to fitness; children made 40% asexually, 30% by crossover, 30% by grafting; matings sometimes mutated at a reduced rate; gen-0 reseeding (Sims §6) | `scripts/evolution/evolution_manager.gd` |
| Five-step graph mutation, with frequencies scaled inversely to graph size; outer graph mutated before inner graphs (Sims §6.1) | `scripts/evolution/mutation.gd` |
| Crossover and grafting of directed graphs (Sims §6.2, Fig. 5) | `scripts/evolution/mating.gd` |

### Deliberate simplifications and engineering choices (mention these in the report)

- **Physics.** Sims used Featherstone articulated bodies with RK4-Fehlberg
  integration. Here Godot's Jolt rigid-body solver runs at a fixed 60 Hz, and each
  joint is a `Generic6DOFJoint3D` with angular limits. The 1× to 40× speed slider
  raises the physics tick rate and the time scale together, so the simulated time
  step stays 1/60 s. The results therefore don't depend on the speed setting.
- **Exploit guards.** Sims warns that evolution will find any energy leak in the
  simulation. Three guards are in place:
  - A creature whose parts move faster than 30 m/s, or whose joints come apart, is
    disqualified with fitness 0.
  - Effector torque fades out as a joint nears its limit. Pushing against a hard
    limit pumps energy into the solver.
  - A Hill-type force–velocity limit: a muscle stops adding torque once its joint
    turns at `MAX_JOINT_SPEED` (8 rad/s). Without it, evolution found tiny, very
    strong flippers that spun at 47 rad/s, hit their joint limits, and threw the
    body around at about 4 m/s.
  - Every joint has a small amount of internal damping.
- **Parallel evaluation.** Up to 30 creatures are simulated at once. Each one has its
  own collision layer, so creatures only collide with themselves and the ground.
- **Reflection** mirrors the attachment and its whole sub-tree across the parent's
  local X axis.
- **Sensors.** Photosensors are not implemented because they aren't needed for the
  distance fitness. Contact sensors are switched on only on land, as in Sims.
- **Neural garbage collection.** A newly added neuron that ends up unconnected is
  removed. Sims says this is the minimum that must be done.

## Tuning knobs

| Constant | File | Meaning |
|---|---|---|
| `STRENGTH_K`, `DENSITY`, `JOINT_DAMPING` | `creature.gd` | Muscle strength, body density, joint damping |
| `viscosity` | `sim_environment.gd` | Water drag |
| `final_phase_weight` | `sim_environment.gd` | Sims's bonus for movement late in the trial (0 = plain distance) |
| `DIM_*`, `MAX_NODES`, … | `gene_params.gd` | Gene bounds |
| `population_size`, `survival_ratio`, `trial_time`, `max_parts`, `expected_mutations` | `evolution_manager.gd` | GA settings |

## Example results (`examples/`)

These come from 30-generation runs with seed 2 and population 100, and take about
2–3 minutes each on a laptop CPU:

- **Land:** best fitness went from 1.4 m (gen 0) to 8.4 m in 10 s. The winner is a
  flat body that pushes itself along with one flipper.
- **Water:** best fitness went from 0.4 m to 1.2 m. The winner is an 8-part paddler.

Load the `*_best_seed2.json` files with **Load…** to watch these creatures. The
`*_log_seed2.csv` files are ready to plot.

`tests/replay_test.tscn -- --genome=<file>` prints a saved creature's trajectory
headless. `tests/joint_test.tscn` is a physics sanity check. It drives a single joint with a
constant maximum torque; the angle should stay at its limit and the creature should
not travel.
