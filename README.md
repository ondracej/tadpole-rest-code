# Rest, darkness and disturbance by neighbors in group-living *Xenopus laevis* tadpoles: analysis code

MATLAB code for all analyses, tables and figures of

> Yeow, I. H. W., Otba, K. and Ondracek, J. M. ([year]). Rest, darkness and disturbance by neighbors in group-living *Xenopus laevis* tadpoles. *J. Exp. Biol.* [volume, article number]. doi:[DOI]

Code: https://github.com/ondracej/tadpole-rest-code, archived at https://doi.org/10.5281/zenodo.25530540 · Data: G-Node GIN, https://doi.org/[GIN DOI]

## Requirements

- MATLAB R2024b (earlier releases from R2022a should work; `tiledlayout`, `exportgraphics` and `clim` are needed for the figures).
- Image Processing Toolbox and Statistics and Machine Learning Toolbox.
- To check that nothing else is needed, run `checkBundle.m` in a fresh MATLAB session from the `code` folder: it lists every required file and toolbox.

SLEAP (1.6.1; 1.6.3 with sleap-nn for the night of 3-4 August in group 3-A), DeepLabCut (3.0.0rc13) and FFmpeg were used to produce the pose-estimation files in the data deposit; they are **not** needed to rerun the analyses from those files.

Two short Python 3 scripts are in `python/`: `run_sleap_overnight.py` (brightening and SLEAP tracking of the 3-A night; needs a SLEAP 1.6.3 environment and FFmpeg) and `figswim.py` (Fig. S2; needs pandas, openpyxl and matplotlib).

## Group labels and figure numbers

The paper uses short group labels; the folders and the run script use the lab's names:

| Paper | Folder | Run script |
|---|---|---|
| 10-A | `10Tadpoles_Grp2` | 10-2 |
| 10-B | `10Tadpoles_Grp5` | 10-5 |
| 10-C | `10Tadpoles_Grp4-Perturbation` | 10-4 |
| 6-A | `6Tadpoles_Grp1` | 6-1 |
| 5-A, 5-B, 5-C | `5Tadpoles_Grp1`, `_Grp2`, `_Grp4` | 5-1, 5-2, 5-4 |
| 3-A | `3Tadpoles_perturbation` | 3-1 |

`paperFigures` numbers its figures as they were first drafted: paper Fig. 2 = code Fig. 1 (with panels from section 16b), Fig. 3 = code Fig. 2, Fig. 4 = code Fig. 3, Fig. 5 = code Fig. 5, Fig. 6 = code Fig. 6, Fig. 7 = code Fig. 4. Paper Fig. 1 is a photograph. The final figures were assembled and sized for the journal by hand from these outputs.

## Quick start

1. Download the data deposit and note the folder that contains the group folders (`5Tadpoles_Grp2`, `6Tadpoles_Grp1`, ...).
2. Open `code/runPaperAnalyses.m`, set `DATA_ROOT` in section 0 to that folder, and add the `code` folder to the MATLAB path.
3. Run the script **section by section** (Ctrl+Enter), not as a whole. Sections marked *once* rebuild videos or ask for clicks and typed time stamps; their results (start-time lists, jar edges, earphone outlines, manual scores) are already in the data deposit, so these sections can be skipped.
4. Figures: section 14 (`paperFigures`). It saves the structs it uses in `paperStructs.mat`, so the figures can be remade without rerunning the analyses.

## Which section gives which result

| Result in the paper | Sections of `runPaperAnalyses.m` | Main functions |
|---|---|---|
| Scale (Methods) | 1a-1d | `jarMeasure`, `jarScale`, `sessionPxPerMm`, `calibrateGrid` |
| Clock time of every frame, recovered videos (Methods) | 6a-6c, 7a-7b, 8a, 9a-9b, 10a, 12a | `recoverAvi`, `estimateVideoStarts`, `readStamps`, `dedupAvi`, `matchTiffToAvi`, `batchJoinCheck` |
| Tracking-free analysis: Tables 2-4, Fig. 2, rest across nights and days | 2a, 3a, 4a, 6d, 7c-7d, 8b, 9c, 10a, 12b | `prepSessions`, `runSessions`, `nightProfile`, `dayProfile` |
| Validation against SLEAP (Table 3) | 2a (SLEAP check inside `runSessions`) | `runSessions`, `sleapPositions` |
| Individual animals, Table 6, Figs 4 and 7, Fig. S6 | 2b-2d3 | `sleapIndividuals`, `sleapWall`, `sleapPool`, `wallRestCheck` |
| Neighbours interrupt rest (Fig. 6) | 2g, 3b, 4c2, 9d | `sleapInteractions`, `sleapLeaders`, `sleapBoutHazards`, `sleapRebound`, `groupInteractionsFree` |
| Identity-free rest (Table 7, Fig. 5), body sizes (Table S1) | 2e, 8c, 9d, 10b | `dlcGroupRest`, `groupSizes` |
| Earphone in light and dark (Tables 9-10), novel object | 3c-3e, 4b-4f | `speakerWall`, `speakerWallSleap`, `sleapWall` ('SplitAt'), `novelObjectDrift` |
| Playbacks and blind manual scoring (Table 5, Fig. 3) | 3f, 4d | `scoreEvents`, `playbackAnalysis`, `sleapEventResponse`, `soundSignature` |
| Night-by-night still and swimming fractions, trends across the night (Table 4, Fig. 2A,B) | 16b | `nightProfile`, `nightTables`, `python/figswim.py` |
| Group 3-A in the light: coupling, initiators, rest-bout starts and ends | 16a | `sleapLeaders`, `sleapBoutHazards` |
| Time near the wall in all groups (Table S3, Fig. 7C) | 16c | `wallShare` |
| Table 8 without the two poorly detected dark phases | 16d | (reads the output of `speakerWall`) |
| Group 3-A, night of 3-4 August: SLEAP rest, earphone filter, Fig. S5 | 16e | `python/run_sleap_overnight.py`, `cleanEarphoneDetections`, `sleapIndividuals`, `figEarphoneFrame` |
| Robustness checks (detection, timing of the dip, passes through the night, infrared) | 15 | `finalChecks`, `groupInteractionsFree`, `speakerWallSleap` |
| Body size by hand (Table S1, groups without usable automatic sizes) | - | `clickEyeSizes` |
| Figures 2-7 | 14 | `paperFigures` |

Each function has a help text (`help sleapIndividuals`) that describes its inputs, options and output tables. Most functions also write their tables as Excel files next to the data.

## Files

### Run script

| File | Purpose |
|---|---|
| `runPaperAnalyses.m` | Runs every analysis and figure of the paper, section by section (see below). |

### Videos, timing and scale (Methods: video recording, clock time, scale)

| File | Purpose |
|---|---|
| `recoverAvi.m` | Rebuild AVI files whose header was never written (recording not closed properly). |
| `estimateVideoStarts.m` | Putative start time of every video from the time its file was last written (= when recording of that video stopped) minus its duration, checked against the light switches seen in the images. |
| `readStamps.m` | Read the time stamp burned into the frames (Matrox still-frame recordings). |
| `dedupAvi.m` | Keep only the new images of a video in which images were saved several times (e.g. every image five times). |
| `splitDedupVideos.m` | Cut the true-rate videos made by dedupAvi at given frames of the ORIGINAL videos, and write the start time of every piece. |
| `matchTiffToAvi.m` | Find which video frame each raw camera image became. |
| `realFrameRate.m` | Estimate the real frame rate of a TIFF image sequence that contains duplicated frames. |
| `batchJoinCheck.m` | Check all 10-fps (duplicate-frame) sessions of one or more sessions sheets for joins, without writing new videos. |
| `joinBoundaries.m` | Per video of one checked session (batchJoinCheck / dedupAvi log) |
| `checkLightSchedule.m` | Rerun the summaries of several groups (runSessions, reusing every drift.mat, so it is fast) and collect the light switches seen in the images against the schedule, in one table. |
| `aviDir.m` | The videos of one session, from the 'videos' column of the sheet. |
| `aviInfo.m` | Frame count and frame rate straight from an AVI file's header, without VideoReader (which can take very long, or stall, counting the frames of a multi-GB file). |
| `videoFrames.m` | Number of frames that can really be read from a video. |
| `jpegFrames.m` | Read Motion-JPEG frames directly from a video file, for videos VideoReader cannot decode. |
| `readFrameSafe.m` | Read frame i of a video, or the nearest readable frame if it is damaged. |
| `calibrateGrid.m` | Pixels per mm from still images of the jar over a calibration grid. |
| `jarMeasure.m` | Measure the OUTER edge of the jar in every session, for the scale (jarScale). |
| `jarScale.m` | Pixels per mm for every session from the size of the jar |
| `jarScaleAll.m` | Jar-edge scale for several groups in one go |
| `sessionPxPerMm.m` | Scale (px per mm) in the plane of the jar bottom, where the animals swim, for one session. |

### Tracking-free analysis (Tables 2-4, Fig. 2; rest across the night and days)

| File | Purpose |
|---|---|
| `prepSessions.m` | Set up all sessions of sessions.xlsx before runSessions |
| `runSessions.m` | Drift analysis of all sessions, SLEAP check, then the by-hour (nightProfile) and by-day (dayProfile) summaries. |
| `groupActivity.m` | Group activity, number of animals moving, and clustering from overhead videos of many tadpoles, without identity tracking. |
| `nightProfile.m` | Behaviour by hour after lights-off, pooled over nights. |
| `nightTables.m` | Per-night still and swimming fractions in dark and light, and the trend of the still fraction across each night, for all groups (Table 4). |
| `wallShare.m` | Time near the container wall, without identities, for every group (Table S3, Fig. 7C). |
| `dayProfile.m` | Behaviour per light and dark period across days in the setup. |

### Identity tracks, SLEAP (Table 6, Figs 4 and 7, Fig. S6; Neighbours interrupt rest)

| File | Purpose |
|---|---|
| `sleapPositions.m` | SLEAP animal positions (no identities needed) on the frame axis of the ORIGINAL videos, for checking the tracking-free analysis. |
| `h5Inventory.m` | Which video each SLEAP .h5 file belongs to. |
| `sleapIndividuals.m` | Per-animal analysis of identity-tracked SLEAP data |
| `sleapWall.m` | Wall-following (thigmotaxis) and circling from the per-animal SLEAP tracks returned by sleapIndividuals. |
| `sleapPool.m` | Pool the wall-following / position results (sleapWall) and, optionally, the rest results (sleapIndividuals) of several sessions of the same group. |
| `wallRestCheck.m` | Two checks on a SLEAP session (output of sleapIndividuals) |
| `sleapInteractions.m` | Interactions between identity-tracked animals (output of sleapIndividuals) |
| `sleapLeaders.m` | Coupling of activity between identity-tracked animals and who starts group activity (output of sleapIndividuals). |
| `sleapBoutHazards.m` | Does neighbour disturbance explain why the 6-animal group rests less in the dark? Splits each animal's rest into how often rest bouts START (per hour awake) and how often they END (per hour at rest), counts the bout ends caused by approaching neighbours, and recomputes rest without them. |
| `sleapRebound.m` | A natural test of homeostatic regulation |
| `finalChecks.m` | Robustness of identity-free rest to detection, timing of the drop and recovery of rest across the night, passes through the night, rest place vs. infrared light. |
| `cleanEarphoneDetections.m` | Remove low-score SLEAP detections on the earphone (group 3-A, night of 3-4 August); earphone outlined once per video. |
| `figEarphoneFrame.m` | Fig. S5: one dark frame as recorded, brightened, and with the SLEAP points and removed detections. |

### Pose estimation without identities (Tables 7-8; identity-free tests)

| File | Purpose |
|---|---|
| `dlcToSleap.m` | Convert multi-animal DeepLabCut .csv results into SLEAP-style analysis .h5 files, so sleapIndividuals, sleapWall and sleapPool (and the SLEAP check in runSessions) can use them unchanged. |
| `dlcInventory.m` | List the DeepLabCut result files (.csv) in a folder |
| `dlcProvenance.m` | Which DeepLabCut model (project, iteration, number of training frames) produced each analysed video file - for the Methods. |
| `dlcLabelCount.m` | Count the hand-labelled frames of a DeepLabCut project, for the Methods ("the network was trained on N frames from M videos"). |
| `dlcGroupRest.m` | Group rest without identities, from DeepLabCut (or SLEAP) positions |
| `groupSizes.m` | Size of the animals of a group without identities |
| `clickEyeSizes.m` | Size of the animals by hand: click both eyes of every animal in a few frames (same summary as groupSizes). |
| `groupInteractionsFree.m` | Do passing neighbours wake resting animals, and more so in the dark? Identity-free version of sleapInteractions, for positions whose labels are not reliable (DeepLabCut, unproofread SLEAP). |

### Earphone, novel object and playbacks (Tables 5, 9-10)

| File | Purpose |
|---|---|
| `speakerWall.m` | Does the position of the speaker in the jar change where the animals are? For every session (drift.mat of runSessions) the speaker is outlined by hand, video by video (it drifts), and the drift samples are related to it |
| `speakerWallSleap.m` | The earphone test of speakerWall on SLEAP positions |
| `novelObjectDrift.m` | Novel-object test without identities |
| `playbackFrames.m` | Map logged playback times to frame numbers of a recording. |
| `playbackEvents.m` | Event table (playbacks + matched control times) in video frame coordinates, for peri-event analysis of SLEAP tracks. |
| `playbackAnalysis.m` | Responses to sound playbacks, pooled over recordings. |
| `scoreEvents.m` | Blind manual scoring of animals around sound playbacks and matched control times (for recordings where automatic detection fails). |
| `soundSignature.m` | Find a visible signature of the underwater sound playbacks (speaker / cable vibration, surface ripples, reflection flicker) and use it to verify or recover sound times. |
| `eventTracks.m` | Cut SLEAP tracks into windows around events (playbacks and controls), on the REAL time axis of the recording. |
| `sleapEventResponse.m` | Responses to playbacks from SLEAP (or DeepLabCut) positions WITHOUT identities |

### Figures

| File | Purpose |
|---|---|
| `paperFigures.m` | Figures of the paper (see the numbering above), made from the structs made by runPaperAnalyses.m (section 14). |

### Python (`python/`)

| File | Purpose |
|---|---|
| `run_sleap_overnight.py` | Brighten the dark videos of the 3-A night with FFmpeg, track them with SLEAP (both models, 3 tracks, peak threshold 0.1) and export analysis .h5 files; restartable, with a log. |
| `figswim.py` | Fig. 2A,B: still and swimming fractions per night, dark vs. following light, from `table4_allGroups.xlsx`. |

## Version history

- 1.1.1 (22 December 2026): fixed random seed (rng(1)) in sleapWall, sleapPool, novelObjectDrift and sleapEventResponse, as already in the other functions with shuffles, so that permutation and rotation P values are reproducible; section 16c uses the group-median wall radius and leaves out the earphone handling; table and figure numbers in README and runPaperAnalyses follow the submitted manuscript; note on which sections reproduce the paper. New collectDeposit.m lists and zips the files for the data deposit.
- 1.1.0 (December 2026): final version for submission. Adds sections 15-16 (3-A night with SLEAP, Table 4, Table S3, Table 8 without the poorly detected nights, robustness checks), the functions listed above, the Python scripts, and a fix in `sleapBoutHazards` (bout starts were counted after untracked samples).
- 1.0.0: first deposit.

## Licence

MIT (see `LICENSE`).

## Contact

Janie M. Ondracek, Chair of Zoology, TUM School of Life Sciences, Technical University of Munich ([email]).
