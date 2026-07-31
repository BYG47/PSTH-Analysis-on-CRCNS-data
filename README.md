# Head-direction tuning from CRCNS recordings

A single MATLAB script (`PSTH.m`) that batch-processes electrophysiology sessions and
produces occupancy-normalized **head-direction tuning curves** for sorted units, along
with a quality-control plot of behavioral coverage.

For each session it answers: *how does each unit's firing rate vary with the animal's
head direction, once you correct for how much time the animal actually spent facing
each direction?*

## Example output

| Occupancy QC | Linear tuning (units 1–5) | Polar tuning (one unit) |
|---|---|---|
| ![occupancy](occupancy_QC.png) | ![tuning](tuning_units_1to5.png) | ![polar](unit_001_polar.png) |

The figures committed here are real output from one session.

## What it computes

1. **Occupancy** — head direction is binned into 60 bins of 6° across [−180°, 180°].
   Each bin's occupancy is its sample count times the median tracking interval `dt`,
   giving **seconds spent per direction**.
2. **Spike direction** — every spike time is mapped to a head direction by
   nearest-neighbour interpolation of the tracking signal, with spikes outside the
   tracking window discarded.
3. **Tuning curve** — binned spike counts divided by per-bin occupancy, giving firing
   rate in **Hz per direction** rather than a raw count that would just mirror how long
   the animal faced each way.
4. **Plots** — a linear tuning panel for the selected units, and one polar plot per unit
   with 0° at east, increasing counter-clockwise.

## Requirements

- **MATLAB** (uses `readmatrix`, `histcounts`, `tiledlayout`, `polarplot`,
  `exportgraphics` — R2020a or newer).
- **TStoolbox** on the path, for the `tsdArray` spike container and its `Range()`
  accessor.

## Expected data layout

The script scans one root folder for session subfolders **whose names begin with `A`**,
and expects each to contain:

```
<root>/<session>/Data/Tracking_data.csv    % col 1 = timestamps, col 4 = head direction (deg)
<root>/<session>/Data/SpikeData.mat        % variable `S`: tsdArray, one entry per unit
```

A session missing either file is skipped with a message rather than aborting the batch.

## Configuration

Both paths are read from environment variables, so the script runs unmodified on any
machine:

| Variable | Meaning | Fallback if unset |
|---|---|---|
| `DATASET_ROOT` | Folder holding the session subfolders | `Dataset_3` beside the script |
| `TSTOOLBOX_PATH` | TStoolbox location | `Dependencies/TStoolbox` beside the script |

`TSTOOLBOX_PATH` is ignored when TStoolbox is already on your MATLAB path. Set them
before launching MATLAB:

```sh
export DATASET_ROOT=/path/to/your/dataset
export TSTOOLBOX_PATH=/path/to/TStoolbox
```

or from inside MATLAB:

```matlab
setenv('DATASET_ROOT', '/path/to/your/dataset')
```

Three analysis knobs sit at the top of the script:

```matlab
nbins         = 60;    % 6° bins across [-180,180]
unitsToPlot   = 1:5;   % raise to 1:N for every unit
sessionPrefix = 'A';   % which session folders to process
```

## Running it

Point `DATASET_ROOT` at your data, open `PSTH.m` in MATLAB, and run it. If the root or
TStoolbox can't be found the script stops immediately with a message naming the path it
tried, rather than failing partway through a batch. Results are written to
`<root>/_results/<session>/`:

```
occupancy_QC.png          % occupancy (s/bin) vs head direction
tuning_units_1to5.png     % linear tuning, one row per unit
unit_001_polar.png        % polar tuning, one file per unit
```

Progress prints per session (`PROCESS` / `SKIP` / `ERROR`), and a failure in one session
is caught and logged so the rest of the batch still completes.

## Notes and limitations

- Only units `1:5` are plotted by default; the list is clipped to the number of units
  actually present in a session.
- Sessions are discovered by a name prefix (`A` by default), so differently-named
  folders are ignored. Change `sessionPrefix` if yours are named otherwise — the script
  warns when the prefix matches nothing.
- Occupancy assumes a roughly constant tracking sample rate, since it scales bin counts
  by the *median* `dt`.
- Tuning curves are raw firing rates: no smoothing, no minimum-occupancy mask, and no
  tuning statistics (mean vector length, Rayleigh test) are computed.
