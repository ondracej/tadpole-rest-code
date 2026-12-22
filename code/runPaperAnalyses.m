%% runPaperAnalyses.m - analyses and figures of
%  Yeow, Otba and Ondracek: "Rest, darkness and disturbance by neighbors in group-living
%  Xenopus laevis tadpoles" (Journal of Experimental Biology, [year]).
%
%  This is the lab's command collection (TadpoleSessionRun.m) reduced to the sections used
%  in the paper. Run it section by section (Ctrl+Enter), not as a whole: several sections
%  ask for clicks or typed time stamps once, and the long analyses save their results.
%  Folder names in section 0 point to the data deposit; change DATA_ROOT to your copy.
%  See README.md for what each section produces and which table or figure uses it.
%  Table and figure numbers in the comments follow the submitted manuscript (Dec 2026).
%
%  To reproduce the numbers in the paper, run (with diary on) the sections marked RERUN,
%  then sections 2b2, 2d2-2d3, 2g, 4c2, 14, 15 and 16. Skip the sections marked "once"
%  (video recovery, start times, outline clicks, blind scoring): their results are saved
%  and are read by the later sections.
%
%  Group labels in the paper vs. folder names used here:
%    10-A = 10-2 (10Tadpoles_Grp2)   10-B = 10-5 (10Tadpoles_Grp5)   10-C = 10-4 (10Tadpoles_Grp4-Perturbation)
%    6-A  = 6-1  (6Tadpoles_Grp1)    5-A = 5-1, 5-B = 5-2, 5-C = 5-4 (5Tadpoles_Grp1/2/4)
%    3-A  = 3-1  (3Tadpoles_perturbation). Group 10-1 is not in the paper (one animal died).
%  Paper figures vs. paperFigures numbers: paper Fig. 2 = code Fig. 1 (+ Table 4 panels),
%    Fig. 3 = code Fig. 2, Fig. 4 = code Fig. 3, Fig. 5 = code Fig. 5, Fig. 6 = code Fig. 6,
%    Fig. 7 = code Fig. 4. Paper Fig. 1 is a photograph.
%
%% TADPOLE REST-ACTIVITY ANALYSIS - command collection (reorganised 4 Dec 2026)
% Run one section at a time (Ctrl+Enter). Within a group the sections are in
% the order the steps are done. Superseded commands are in the archive (14).
%
%   0. Settings (scale and thresholds)
%   1. Scale from the jar
%   2. 6-animal group 1      (6-1)  - SLEAP identities, main group
%   3. 3-animal group        (3-1)  - earphone; SLEAP
%   4. 10-animal group 4     (10-4) - earphone placed 31 Jul 16:12; SLEAP, playbacks
%   5. 10-animal group 1     (10-1)
%   6. 10-animal group 2     (10-2) - recovered Matrox + Basler 10 fps
%   7. 10-animal group 5     (10-5) - Matrox + stamped still frames, 72 h
%   8. 5-animal group 1      (5-1)  - DeepLabCut day 1
%   9. 5-animal group 2      (5-2)  - stamped still frames, Basler, DeepLabCut
%  10. 5-animal group 4      (5-4)  - Basler 10 fps, DeepLabCut 25 Jul 12:08
%  11. 5-animal group 3      (5-3)  - DeepLabCut only; dead animal in jar: NOT in the paper
%  12. Checks across groups (joins, light schedule)
%  13. Diagnostics
%  14. Archive (do not run)
%
% Light schedule default in runSessions: off 20:38, on 08:31.
% After changing a session's start time or phase in a sheet: rerun that session
% with 'Only', {...}, 'Redo', true (the sheet phase is applied when drift.mat is
% computed, not in the summary), then the group once without 'Only'.
%
% SCALE (4 Dec 2026): the animals swim on the jar BOTTOM. Reference (setting A): 4.97 px/mm
% from the grid under the jar bottom, confirmed by the 62-mm moulded ring on the bottom
% (4.955 / 4.948 px/mm). Camera changes from the clicked jar RIM (jarMeasure): the rim is nearer
% the camera and changes size more; bottom change = 0.54 x rim change (sessionPxPerMm), fitted to
% the ring clicked at 3 more camera positions (all within 0.7%). Settings: A 4.97, B ~5.04-5.06,
% C ~5.13 px/mm.
% runSessions/groupActivity work in pixels and are NOT affected.


%% 0. SETTINGS ===============================================================
DATA_ROOT = 'G:\Tadpoles\';   % folder that holds the group folders (5Tadpoles_Grp2, 6Tadpoles_Grp1, ...)
addpath(fileparts(which('runPaperAnalyses')));                % this code folder (run from it once, or add it to the path)

JAR_MM = 88.3;           % physical outer rim diameter (used by sessionPxPerMm; 'JarMm' in speakerWall
                         % switches on the per-session scale)

REST_MM   = 2.5;         % rest: speed below this, mm/s
WALL_MM   = 5;           % wall zone, mm
CENTRE_MM = 15;          % centre zone, mm
OBJ_MM    = 10;          % object zone in sleapWall, mm
GAP_MM    = 3;           % earphone: inner edge of near zone, mm
ZONE_MM   = 12;          % earphone: outer edge of near zone, mm
CABLE_MM  = 5;           % earphone cable zone, mm
WAKE_MM   = 5;           % playback: moved more than this = woke
SAME_MM   = 2;           % playback: stayed within this

xls3T  = [DATA_ROOT '3Tadpoles_perturbation\3Tadpoles_Grp1_sessions_template.xlsx'];
xls51  = [DATA_ROOT '5Tadpoles_Grp1\5Tadpoles_Grp1_sessions_template.xlsx'];
xls52  = [DATA_ROOT '5Tadpoles_Grp2\5Tadpoles_Grp2_sessions.xlsx'];
xls54  = [DATA_ROOT '5Tadpoles_Grp4\5Tadpoles_Grp4_sessions.xlsx'];
xls61  = [DATA_ROOT '6Tadpoles_Grp1\6Tadpoles_Grp1_sessions_template.xlsx'];
xls101 = [DATA_ROOT '10Tadpoles_Grp1\10Tadpoles_Grp1_sessions_template.xlsx'];
xls102 = [DATA_ROOT '10Tadpoles_Grp2\10Tadpoles_Grp2_sessions.xlsx'];
xls104 = [DATA_ROOT '10Tadpoles_Grp4-Perturbation\10Tadpoles_Grp4-Perturbation_sessions_template.xlsx'];
xls105 = [DATA_ROOT '10Tadpoles_Grp5\10Tadpoles_Grp5_sessions.xlsx'];


%% 1. SCALE FROM THE JAR =====================================================

%% 1a. Outer jar edge of every session (click 4-8 points on the OUTER edge, Enter;
%      sessions already measured are skipped; N/P = other frame, C = contrast)
refJar = [DATA_ROOT '6Tadpoles_Grp1\Results\6-1_20190722_17-10'];     % radius 308.3 px
J = jarScaleAll({xls61, xls52, xls101, xls102, xls104, xls51, xls3T, xls105, xls54}, refJar, 4.97, ...
                'Names', {'6-1','5-2','10-1','10-2','10-4','5-1','3-1','10-5','5-4'}, ...
                'Out', [DATA_ROOT 'check\jar_scale.xlsx']);
% only collect, no clicking: add 'Measure', false
% CHECK rows: camera setting B/C (+3 / +6% at the rim) is real; column pxPerMmBottom = scale used

%% 1b. Redo single sessions with poor clicks
jarMeasure(xls51, 'Only', {'5-1_20190711_1'})          % points scattered 10 px (r 298.9)
% to look at: 3-1_20190803_11-05 (r 297.7) and 10-1_20190702_14-33_dark (r 320.0)

%% 1c. Check of the scale on the bottom: moulded ring, 62 mm (done 4 Dec: A 4.955/4.948,
%      6-1 B 5.035, 10-4 B 5.026, 3-1 C 5.122; 3-1 3 Aug 11-05 overexposed - try another video)
% pxA = jarPxPerMm([DATA_ROOT '6Tadpoles_Grp1\6Tadpoles_grp1_20190722_17-10\Videos'], 62)
% pxB = jarPxPerMm([DATA_ROOT '6Tadpoles_Grp1\6Tadpoles_grp1_20190724_19-17\Videos'], 62)

% Grid calibration (scale on the jar bottom, 4.97 px/mm; image in the data deposit):
% cal = calibrateGrid([DATA_ROOT 'Tadpole_Calibration\TapoleArena_20mmCalibration_bottom_jar\Basler_acA1300-60gmNIR__23037905__20190807_155838544_0001.tiff'], 'SquareMm', 20);

%% 1d. One session's scale (used in the sections below)
% pxmm = sessionPxPerMm(xls61, '6-1_20190723_11-09');
% single video without a sheet: pxmm = jarPxPerMm('<video or folder>');   % rim = 124.1 bottom-plane mm


%% 2. 6-ANIMAL GROUP 1 (6-1) =================================================
d61  = [DATA_ROOT '6Tadpoles_Grp1\'];
vs61 = [d61 '6-1_20190723_video_starts.xlsx'];   % 23 Jul: real start 11:55, video 001 = 30.2 min
px61a = sessionPxPerMm(xls61, '6-1_20190723_11-09');   % setting A, ~4.97
px61b = sessionPxPerMm(xls61, '6-1_20190724_19-17');   % setting B, ~5.04

%% 2a. Automatic analysis (pixels; not affected by the scale)
% prepSessions(xls61)   % once: setups, dish circles, seeds, calibration clicks (saved; not needed to reproduce)
runSessions(xls61, 'VideoStarts', vs61)
% runSessions(xls61, 'Only', {'6-1_20190723_11-09'}, 'Redo', true, 'VideoStarts', vs61)   % one session

%% 2b. SLEAP individuals (proofread identities)                        RERUN
% Session 1: StartTime 12:01:14 makes videos 002-067 exact (video 001 ran 30.2 min).
% H5forAnalysis_11-09 holds inference.022_full.h5 (022a + 022b joined) and the joined 052;
% the cut pieces are in the subfolder not_used (skipped). Night videos 030-047: not tracked yet.
% Video 006: track names checked by eye (student, Dec 2026); 017 and 021: names correct, the
% size mismatch comes from track_2 tilting head-down (foreshortened) -> no size-based swaps.
ren61 = {'_006\.avi$', {'track_0','track_5'; 'track_1','track_2'; 'track_2','track_0'; ...
                         'track_3','track_1'; 'track_4','track_3'; 'track_5','track_4'}};
A1 = sleapIndividuals([d61 'H5forAnalysis_11-09'], [d61 '6Tadpoles_grp1_20190723_11-09\Videos'], ...
        [d61 '6Tadpoles_grp1_20190723_11-09\Videos'], 'StartTime', '2019-07-23 12:01:14', ...
        'LinkBy', 'names', 'MaxJumpPx', 150, 'PxPerMm', px61a, 'RestSpeedMm', REST_MM, ...
        'RenameTracks', ren61, 'FixSwaps', false);
A2 = sleapIndividuals([d61 'H5_19-17'], [d61 '6Tadpoles_grp1_20190724_19-17\Videos'], ...
        [d61 '6Tadpoles_grp1_20190724_19-17\Videos'], 'StartTime', '2019-07-24 19:17:00', ...
        'LinkBy', 'names', 'MaxJumpPx', 150, 'PxPerMm', px61b, 'RestSpeedMm', REST_MM, 'FixSwaps', false);
% add 'Plot', false for a quick run without figures

%% 2b2. Session 1, middle of the night (videos 030-047): identity-free only    NEW (Dec 2026)
% Not proofread: keep these .h5 files OUT of H5forAnalysis_11-09, whose proofread track names
% define the identities of A1. Put them in H5_11-09_night; check with h5Inventory first.
% T = h5Inventory([d61 'H5_11-09_night'], [d61 '6Tadpoles_grp1_20190723_11-09\Videos\*.avi'])
A1n = sleapIndividuals([d61 'H5_11-09_night'], [d61 '6Tadpoles_grp1_20190723_11-09\Videos'], ...
        [d61 '6Tadpoles_grp1_20190723_11-09\Videos'], 'StartTime', '2019-07-23 12:01:14', ...
        'MaxJumpPx', 150, 'PxPerMm', px61a, 'RestSpeedMm', REST_MM, 'Plot', false);
% use only its identity-free results (group rest, approach -> wake without labels); per-animal values are not valid
A2 = sleapIndividuals([d61 'H5_19-17'], [d61 '6Tadpoles_grp1_20190724_19-17\Videos'], ...
        [d61 '6Tadpoles_grp1_20190724_19-17\Videos'], 'StartTime', '2019-07-24 19:17:00', ...
        'LinkBy', 'names', 'MaxJumpPx', 150, 'PxPerMm', px61b, 'RestSpeedMm', REST_MM, 'FixSwaps', false);
% add 'Plot', false for a quick run without figures

%% 2c. Wall following, rest places, light along the wall; pooled (Table 6)   RERUN
W1 = sleapWall(A1, 'WallMm', WALL_MM, 'CentreMm', CENTRE_MM, 'ObjectZoneMm', OBJ_MM);
W2 = sleapWall(A2, 'WallMm', WALL_MM, 'CentreMm', CENTRE_MM, 'ObjectZoneMm', OBJ_MM);
P  = sleapPool({W1, W2}, 'A', {A1, A2}, 'Names', {'11-09', '19-17'}, 'MatchAnimals', true, ...
               'OutFile', [d61 'sleap_pooled.xlsx']);

%% 2d. Session 2 without the time in the room (aperture 20:50, IR 21:17)   RERUN
A2x = sleapIndividuals([d61 'H5_19-17'], [d61 '6Tadpoles_grp1_20190724_19-17\Videos'], ...
        [d61 '6Tadpoles_grp1_20190724_19-17\Videos'], 'StartTime', '2019-07-24 19:17:00', ...
        'LinkBy', 'names', 'MaxJumpPx', 150, 'PxPerMm', px61b, 'RestSpeedMm', REST_MM, 'FixSwaps', false, ...
        'Exclude', {'20:48', '21:50'});
W2x = sleapWall(A2x, 'WallMm', WALL_MM, 'CentreMm', CENTRE_MM, 'ObjectZoneMm', OBJ_MM);
Px  = sleapPool({W1, W2x}, 'A', {A1, A2x}, 'Names', {'11-09', '19-17'}, 'MatchAnimals', true, ...
               'OutFile', [d61 'sleap_pooled_excl.xlsx']);

%% 2d2. Session 2 in two parts: the jar/camera position differs between the evening videos (001-003)
%      and the morning videos (013-015; centre ~30 px apart), so the wall is fitted per part.   NEW
v2 = [d61 '6Tadpoles_grp1_20190724_19-17\Videos'];
a2 = {'StartTime', '2019-07-24 19:17:00', 'LinkBy', 'names', 'MaxJumpPx', 150, 'PxPerMm', px61b, ...
      'RestSpeedMm', REST_MM, 'FixSwaps', false, 'Plot', false};
A2e = sleapIndividuals([d61 'H5_19-17'], v2, v2, a2{:}, 'Exclude', {'20:48', '21:50'; '23:00', '12:00'});  % evening + early night
A2m = sleapIndividuals([d61 'H5_19-17'], v2, v2, a2{:}, 'Exclude', [0 9.7]);   % late night + morning (hours from 19:17; a clock window before the start time is read as the next day)
W2e = sleapWall(A2e, 'WallMm', WALL_MM, 'CentreMm', CENTRE_MM, 'ObjectZoneMm', OBJ_MM);
W2m = sleapWall(A2m, 'WallMm', WALL_MM, 'CentreMm', CENTRE_MM, 'ObjectZoneMm', OBJ_MM);
Pe  = sleapPool({W1, W2e, W2m}, 'A', {A1, A2e, A2m}, 'Names', {'11-09', '19-17 eve', '19-17 morn'}, ...
                'MatchAnimals', true, 'OutFile', [d61 'sleap_pooled_parts.xlsx']);

%% 2d3. Checks on the late-night/morning part (wall fit, shared rest spot)
C2m = wallRestCheck(A2m, 'Phase', 'dark');                 % late night: per-video wall fit + spot test + frames
C2ml = wallRestCheck(A2m, 'Phase', 'light', 'SpotDeg', C2m.spotDeg, 'NFrames', 1);   % morning, same spot
C2e = wallRestCheck(A2e, 'Phase', 'dark', 'SpotDeg', C2m.spotDeg, 'NFrames', 1);     % evening control, same spot
% Result: the jar did not move (per-video centres within 2 mm, ring 37 mm throughout); the morning
% wall was pulled outward by video 014. Use the evening wall for the whole session:
W2m = sleapWall(A2m, 'WallMm', WALL_MM, 'CentreMm', CENTRE_MM, 'ObjectZoneMm', OBJ_MM, 'Arena', [305 252 203]);
Pe  = sleapPool({W1, W2e, W2m}, 'A', {A1, A2e, A2m}, 'Names', {'11-09', '19-17 eve', '19-17 morn'}, ...
                'MatchAnimals', true, 'OutFile', [d61 'sleap_pooled_parts.xlsx']);

%% 2e. Body sizes (identity-free, eye distance; Table S1)                  RERUN
G61 = groupSizes([d61 'H5forAnalysis_11-09'], 'PxPerMm', px61a);

%% 2g. Interactions: are resting animals woken by neighbours (by rest duration,
%      light/dark, approacher size)? Does a start of swimming spread?      NEW
I61 = sleapInteractions({A1, A2x}, 'Names', {'11-09', '19-17'}, ...
                        'OutFile', [d61 'sleap_interactions.xlsx']);
% state coupling, number moving at once, lead index, initiators of group activity   NEW
L61 = sleapLeaders({A1, A2x}, 'Names', {'11-09', '19-17'}, 'OutFile', [d61 'sleap_leaders.xlsx']);
% fewer group-quiet periods than expected? -> 'QuietS', 5
% does neighbour disturbance explain the lower dark rest? bout starts vs ends, ends caused by approaches   NEW
H61 = sleapBoutHazards({A1, A2x}, 'Names', {'11-09', '19-17'}, 'OutFile', [d61 'sleap_bout_hazards.xlsx']);
% homeostasis: after being woken by a neighbour, back to rest sooner / longer next bout? more rest later?   NEW
Rb61 = sleapRebound({A1, A2x}, 'Names', {'11-09', '19-17'}, 'OutFile', [d61 'sleap_rebound.xlsx']);
% behavioural states and rest posture (needs A1/A2x from the updated sleapIndividuals: rerun 2b and 2d first)   NEW
% robustness: closer approach / larger wake distance
% I61b = sleapInteractions({A1, A2x}, 'Names', {'11-09', '19-17'}, 'ApproachMm', 3, 'WakeMm', 4, 'Plot', false);
I61c = sleapInteractions({A1, A2x}, 'Names', {'11-09', '19-17'}, 'ApproachMm', 10, 'Plot', false);   % 10-mm approach (rerun on corrected data, Dec 2026)

%% 2f. Helpers: inventory of h5 files, positions
T = h5Inventory([d61 'H5forAnalysis\'], [d61 '**\*.avi']);
S = sleapPositions([d61 'H5forAnalysis_11-09'], [d61 '6Tadpoles_grp1_20190723_11-09\Videos'], ...
                   [d61 '6Tadpoles_grp1_20190723_11-09\Videos']);


%% 3. 3-ANIMAL GROUP (3-1) ===================================================
d3  = [DATA_ROOT '3Tadpoles_perturbation\'];
exc = {'2019-08-02 14:54', '2019-08-02 15:17'};   % 2 Aug: image darker (earphone handling 14:50-15:50)
px3 = sessionPxPerMm(xls3T, '3-1_20190802_11-20');   % setting B, ~5.05

%% 3a. Automatic analysis (pixels)
% sheet: last session 2019-08-06 21:08 (date corrected); 4 Aug lights-on at 07:14 is real
% prepSessions(xls3T)   % once: setups, dish circles, seeds, calibration clicks (saved; not needed to reproduce)
R3 = runSessions(xls3T);

%% 3b. SLEAP, 2 Aug (earphone handling excluded)                           RERUN
% SLEAP videos: run keptFrames.bat first if SLEAP ran on decimated videos
A3 = sleapIndividuals([d3 'H5_11-20'], [d3 '3Tadpoles_20190802_11-20\Videos'], [d3 '3Tadpoles_20190802_11-20\Videos'], ...
        'StartTime', '2019-08-02 11:20:00', 'PxPerMm', px3, 'LinkBy', 'names', 'MaxJumpPx', 150, ...
        'RestSpeedMm', REST_MM, 'Exclude', {'14:50', '15:50'}, 'Plot', false);
W3 = sleapWall(A3, 'WallMm', WALL_MM, 'CentreMm', CENTRE_MM, 'ObjectZoneMm', OBJ_MM);
% new sessions (positions only, no proofreading needed): 'LinkBy', 'position'
% interactions (as 2g; identities not proofread -> check the 'without possible swaps' rows)
I3 = sleapInteractions({A3}, 'Names', {'2 Aug'}, 'OutFile', [d3 'sleap_interactions_3.xlsx']);

%% 3c. Earphone: near-earphone share light vs dark (Table 8)              RERUN (outlines kept)
% scale per session from its jar edge (3-1 spans settings B and C)
swArg = {'JarMm', JAR_MM, 'GapMm', GAP_MM, 'ZoneMm', ZONE_MM, 'CableMm', CABLE_MM, 'WallMm', WALL_MM};
R3s  = speakerWall(xls3T, 'Changes', {'2019-08-07 09:45:55'}, 'Exclude', exc, swArg{:}, ...
        'Out', [d3 'Results\speaker_wall_3-12mm.xlsx']);
R3s6 = speakerWall(xls3T, 'Changes', {'2019-08-07 09:45:55'}, 'Exclude', exc, 'JarMm', JAR_MM, ...
        'GapMm', 6, 'ZoneMm', 15, 'CableMm', CABLE_MM, 'WallMm', WALL_MM, 'Plot', false, ...
        'Out', [d3 'Results\speaker_wall_6-15mm.xlsx']);   % wider zone
% outlines are saved per session (speaker_outline.mat); 'Redo', true = outline again

%% 3d. Earphone on SLEAP positions (checks the detection mask)            RERUN
S3 = speakerWallSleap(A3, [d3 'Results\20190802_11-20\speaker_outline.mat'], 'GapMm', GAP_MM, 'ZoneMm', ZONE_MM);
% next: 3-4 Aug night (session 20190803_11-35) once tracked

%% 3e. Earphone removal 7 Aug 09:45 and placebo mornings (descriptive only)   RERUN
vid = [d3 '3Tadpoles_20190807_21-08\Videos\3Tadpoles_20190806_21-08_007.avi'];   % removal ~frame 22,700
f = readFrameSafe(vid, 20000); imshow(f); axis on
title('click the speaker centre, then a point on its edge'); [x, y] = ginput(2);
obj = [x(1), y(1), hypot(x(2) - x(1), y(2) - y(1))]
pxN  = sessionPxPerMm(xls3T, '3-1_20190806_21-08');   % setting C, ~5.13
pxNc = sessionPxPerMm(xls3T, '3-1_20190803_11-35');   % setting B
nArg = {'SettleMin', 5, 'BeforeMin', 60, 'AfterMin', 60, 'ObjectXY', obj, 'GapMm', GAP_MM, 'ZoneMm', ZONE_MM, 'WallMm', WALL_MM};
N   = novelObjectDrift([d3 'Results\20190806_21-08\drift.mat'], 'SplitAt', '09:46', 'StartTime', '2019-08-06 21:08:00', ...
        'PxPerMm', pxN, nArg{:});
Nc  = novelObjectDrift([d3 'Results\20190803_11-35\drift.mat'], 'SplitAt', '09:46', 'StartTime', '2019-08-03 11:35:00', ...
        'PxPerMm', pxNc, nArg{:});       % placebo, same clock time
Nc2 = novelObjectDrift([d3 'Results\20190803_11-35\drift.mat'], 'SplitAt', '08:30', 'StartTime', '2019-08-03 11:35:00', ...
        'PxPerMm', pxNc, nArg{:});       % placebo, same time after lights-on


%% 3f. Blind manual scoring around playbacks (Table 5, paper Fig. 3), automatic playback test   (done once)
% The scores used in the paper are in the data deposit ([session folder]\scores.mat). Reanalyse them:
dS = [DATA_ROOT 'PerturbationAnalysis\3Tadpole_FinalPerturbationAnalysis_JO\'];   % final blind scores (new radius, light and dark clips)
fs3 = strcat(dS, {'analysis_3T_0803_11-35_darkTest_radius', 'analysis_3T_0804_12-35_darkTest_radius', ...
                  'analysis_3T_0805_17-42_darkTest_radius', 'analysis_3T_0807_21-08_darkTest_radius'}, ...
             '\scoring_both_new_radius\scores.mat');   % sessions starting 3, 4, 5 and 6 Aug (the last folder is named 0807)
R3s = scoreEvents([], 'Mode', 'analyze', 'Files', fs3);   % 384 clips: Table 5, playback test, visibility control
% Score a session again (opens a window; progress is saved after every clip):
% scoreEvents([d3 '[session]\Videos'], 'PlaybackLog', [d3 '[session]\Playback.txt'], ...
%             'StartTime', datenum([y m d H M S]), 'ROI', [cx cy r]);
% Visibility control with light clips degraded to dark-phase quality: see 'Degrade' in help scoreEvents.
% Tracking-free playback test (10-animal group 4): groupActivity(..., 'Events', true) per session, then
P104 = playbackAnalysis({[d104 'Results\T10-G4_20190731_15-27\events.mat']});   % Results 'No measurable response to playbacks'
% Visible trace of the sound (session whose playback log was lost):
% S = soundSignature([d3 '[session]\Videos'], 'Mode', 'check', 'PlaybackLog', [d3 '[session]\Playback.txt'], ...
%                    'StartTime', datenum([y m d H M S]), 'ROI', [cx cy r]);

%% 4. 10-ANIMAL GROUP 4 (10-4, earphone placed 31 Jul 16:12) =================
d104  = [DATA_ROOT '10Tadpoles_Grp4-Perturbation\'];
px104 = sessionPxPerMm(xls104, '10-4P_20190731_15-27');   % setting B, ~5.06

%% 4a. Automatic analysis (pixels)
% prepSessions(xls104, 'Regroup', true)   % once: setups, dish circles, seeds, calibration clicks (saved; not needed to reproduce)
runSessions(xls104)

%% 4b. Earphone light vs dark, with phantom control before placement (Table 9)   RERUN
swArg = {'JarMm', JAR_MM, 'GapMm', GAP_MM, 'ZoneMm', ZONE_MM, 'CableMm', CABLE_MM, 'WallMm', WALL_MM};
R104  = speakerWall(xls104, 'Changes', {'2019-07-31 16:12:00'}, swArg{:});
R104p = speakerWall(xls104, 'Changes', {'2019-07-31 16:12:00'}, swArg{:}, ...
                    'Phantom', [d104 'Results\T10-G4_20190731_15-27'], 'Plot', false);

%% 4c. SLEAP 31 Jul (first 2 h + new h5 files from the student, Dec 2026)   RERUN
A10 = sleapIndividuals([d104 'H5_20190731_15-27'], [d104 '10-Tadpoles_20190731_15-27\Videos'], [d104 '10-Tadpoles_20190731_15-27\Videos'], ...
        'StartTime', '2019-07-31 15:27:16', 'PxPerMm', px104, 'RestSpeedMm', REST_MM, 'MaxJumpPx', 150, 'Plot', false);
W10 = sleapWall(A10, 'SplitAt', '16:14', 'WallMm', WALL_MM, 'CentreMm', CENTRE_MM, 'ObjectZoneMm', OBJ_MM);

%% 4c2. Interactions without identities (labels not proofread) - third group for the approach->wake test
I104f = groupInteractionsFree({A10}, 'Name', '10-4 labels ignored');

%% 4d. Playback responses (needs h5 for videos 002-008 and 011)            RERUN when h5 complete
R10e = sleapEventResponse([d104 '10-Tadpoles_20190731_15-27\Playback.txt'], [d104 'H5_20190731_15-27'], ...
        [d104 '10-Tadpoles_20190731_15-27\Videos'], 'StartTime', '2019-07-31 15:27:16', 'PxPerMm', px104, ...
        'RestSpeedMm', REST_MM, 'WakeMm', WAKE_MM, 'SameMm', SAME_MM, 'ControlsFromMin', 47);

%% 4e. Novelty without identities (drift samples)                          RERUN
N104 = novelObjectDrift([d104 'Results\T10-G4_20190731_15-27\drift.mat'], 'SplitAt', 0.75, ...
        'BeforeFile', [d104 'Results\T10-G4_20190731_10-01\drift.mat'], 'PxPerMm', px104, ...
        'GapMm', GAP_MM, 'ZoneMm', ZONE_MM, 'WallMm', WALL_MM);

%% 4f. Detection before / after placement (SLEAP, first h5 file)
f = dir(fullfile(d104, 'H5_20190731_15-27', '*.h5')); f = fullfile(f(1).folder, f(1).name);
tr = h5read(f, '/tracks'); n = sum(squeeze(any(isfinite(tr(:, :, 1, :)), 2)), 2);
nf = numel(n); t = ((1:nf)' - 1) / nf * 120; edges = [0 23 46.7 76.7 120];
for k = 1:4, w = t >= edges(k) & t < edges(k + 1); fprintf('%5.1f-%5.1f min: %.2f animals per frame\n', edges(k), edges(k + 1), mean(n(w))); end
% episodes of >= 30 s with two or more of the 10 animals missing, after placement (Results)
miss = n <= 8 & t >= 46.7; d = diff([0; miss; 0]); s0 = find(d == 1); e0 = find(d == -1) - 1;
len = (e0 - s0 + 1) / (nf / (120 * 60));               % seconds (frames per second from the video length)
fprintf('%d episodes of >= 30 s with two or more animals missing (longest %.0f s)\n', sum(len >= 30), max(len));


%% 4g. Novel object by period, positions pooled over animals (Results 'Animals avoided a novel object')   NEW
% Needs A10 (section 4c). Earphone centre and edge as found by sleapWall (W10, section 4c): (405, 291) px, radius 8.5 mm.
b = A10.blocks(1); th = b.t / 3600;            % hours from 15:27 (check: should run 0 to about 21)
fprintf('t runs %.1f-%.1f h\n', min(th), max(th));
d = hypot(b.X - 405, b.Y - 291) / A10.pxPerMm - 8.5;   % mm from the earphone's edge
ok = isfinite(d); inZ = d < 10 & ok;
per = {'before (15:27-16:14)',             th < 0.78; ...
       'after, 30-73 min (16:44-17:27)',   th >= 1.28 & th < 2.0; ...
       'after, day 1 (16:44-19:27)',       th >= 1.28 & th < 4.1; ...
       'before, 1st half (15:27-15:50)',   th < 0.39; ...
       'before, 2nd half (15:50-16:14)',   th >= 0.39 & th < 0.78; ...
       'next morning (09:27-12:47)',       th >= 17.9};
for k = 1:size(per, 1)
    m = per{k, 2} & ok;
    fprintf('%-32s %5.2f%% of positions in the zone (%d positions)\n', per{k, 1}, 100 * nnz(inZ & per{k, 2}) / nnz(m), nnz(m));
end


%% 6. 10-ANIMAL GROUP 2 (10-2) ===============================================
d102   = [DATA_ROOT '10Tadpoles_Grp2\'];
src102 = [d102 'RecoveredVideos\20190705_12-22_10tadpoles-grp2\Videos'];     % Basler 10 fps, 5-6 Jul
vs102  = {[d102 '10Tadpoles_Grp2_video_starts.xlsx'], [src102 '_2fps\video_starts_2fps.xlsx']};

%% 6a. Recover the damaged Matrox videos (once; skips files already done)
R = recoverAvi([d102 'RawVideos\*.avi'], 'FrameRate', 2, 'OutDir', [d102 'RecoveredVideosNew\'], 'Check', false)

%% 6b. Start times of the Matrox videos (file times of the originals, -6 h)
E = estimateVideoStarts([d102 'RecoveredVideos\Recovered\*_recovered.avi'], 'FrameRate', 2, ...
        'TimesFrom', [d102 'RawVideos'], 'ShiftHours', -6);
% result edited by hand -> 10Tadpoles_Grp2_video_starts.xlsx (00011 start 2019-07-08 20:21:00)

%% 6c. 5-6 July Basler: 2 fps without copies, raw-TIFF match, cut at join and lights-on
D = dedupAvi(src102, [src102 '_2fps'], 'Start', '2019-07-05 12:28:14', 'Expected', 172424)
M = matchTiffToAvi([d102 'RecoveredVideos\20190705_12-22_10tadpoles-grp2\RawTiff'], src102);
S = splitDedupVideos([src102 '_2fps'], [1 71457; 7 14157], ...
    {1, 1,     '2019-07-05 12:28:14.190';       % raw file 3504
     1, 71457, '2019-07-05 22:06:23.100'});     % first frame after the join

%% 6d. Automatic analysis (pixels)
% prepSessions(xls102)   % once: setups, dish circles, seeds, calibration clicks (saved; not needed to reproduce)
runSessions(xls102, 'VideoStarts', vs102)

%% 6e. Feeding check: still % per half hour, 7 vs 8 July (food added 8 Jul ~10:02)
L = load([d102 'Results\10-2_20190706_13-50\drift.mat']); S = L.D.samples;
t0 = L.D.options.StartTime; if ischar(t0), t0 = datenum(t0, 'yyyy-mm-dd HH:MM:SS'); end
tc = t0 + [S.t] / 86400; fol = [S.nStill] + [S.nInPlace] + [S.nDrift] + [S.nSwim];
fprintf('%-13s %14s %14s\n', 'clock', '7 Jul still', '8 Jul still');
for h = (8.5:0.5:15) / 24
    row = sprintf('%02d:%02d-%02d:%02d', floor(h*24), round(mod(h*24,1)*60), floor(h*24+0.5), round(mod(h*24+0.5,1)*60));
    for day = [datenum(2019,7,7), datenum(2019,7,8)]
        w = tc >= day + h & tc < day + h + 0.5/24;
        row = [row, sprintf('   %4.0f%% (n=%3d)', 100 * sum([S(w).nStill]) / max(sum(fol(w)), 1), sum(w))]; %#ok<AGROW>
    end
    disp(row)
end


%% 7. 10-ANIMAL GROUP 5 (10-5) ===============================================
% Matrox 12:23 (recovered, stamped), short recording 13:51 (folder says 13-31), 72 h from 14:24.
% All three carry burned-in time stamps -> video_starts_stamps.xlsx per folder.
d105   = [DATA_ROOT '10Tadpoles_Grp5\'];
rec105 = [d105 'Tadpole_Grp5_10_201907-14-12-23\RecoveredVideosNew'];
dir31  = [d105 'Tadpoles-20190714_13-31\Videos_2fps'];
dir72  = [d105 'Tadpoles_Grp5_10Tadpoles_20190714_14-24\Videos_2fps'];
vs105  = {[rec105 '\video_starts_stamps.xlsx'], [dir31 '\video_starts_stamps.xlsx'], [dir72 '\video_starts_stamps.xlsx']};

%% 7a. Recover the Matrox videos; 2-fps copies of the Basler recordings (once)
R = recoverAvi([d105 'Tadpole_Grp5_10_201907-14-12-23\RawVideo\*.avi'], 'FrameRate', 2, 'OutDir', [rec105 '\'], 'Check', false)
D = dedupAvi([d105 'Tadpoles-20190714_13-31\Videos'], dir31)
D = dedupAvi([d105 'Tadpoles_Grp5_10Tadpoles_20190714_14-24\Videos'], dir72)

%% 7b. Start times from the stamps (type 2-4 stamps when asked)
T105m = readStamps(rec105, 'Date', '2019-07-14');
T31   = readStamps(dir31,  'Date', '2019-07-14');
T72   = readStamps(dir72,  'Date', '2019-07-14');

%% 7c. Automatic analysis (pixels)
% prepSessions(xls105)   % once: setups, dish circles, seeds, calibration clicks (saved; not needed to reproduce)
runSessions(xls105, 'VideoStarts', vs105)

%% 7d. Weak dark detection in the 72-h session: analysis circle on the water (not the glass)
% check the far seed clicks (251-258 px); try 240 px, more if light detection drops below ~85%
% runSessions(xls105, 'VideoStarts', vs105, 'Only', {'10-5_20190714_14-24'}, 'Redo', true, ...
%             'GroupArgs', {'ROI', [343 264 240]})   % done once; drift.mat saved - do not rerun
% prepSessions(xls105, 'Steps', {'seeds'}, 'Only', {'10-5_20190714_14-24'}, 'Seed', 10)   % more dark seeds


%% 8. 5-ANIMAL GROUP 1 (5-1) =================================================
% Sheet fixes (Dec 2026):
%   5-1_20190712_2 startTime 2019-07-12 15:43:12 (file time + lights-off); name typo 2019072 -> 20190712
%   5-1_20190710_3 phase = dark (IR looks like daylight; fps must be 2)
%   5-1_20190711_2 phase = light (IR went off at 13:55, room light unchanged - not a lights-off)
% Open: det/smp 7.5-17 for 5 animals (split detections?) - check before using 5-1 fractions.

%% 8a. Recover / repair (once)
R = recoverAvi([DATA_ROOT '5Tadpoles_Grp1\OrigVideos\*.avi'], 'FrameRate', 2);
% start time of one original (file time -6 h; checked against a light switch):
E = estimateVideoStarts([DATA_ROOT '5Tadpoles_Grp1\OrigVideos\Tadpoles_20190712_00024.avi'], 'FrameRate', 2, 'ShiftHours', -6)

%% 8b. Automatic analysis (pixels)
% prepSessions(xls51)   % once: setups, dish circles, seeds, calibration clicks (saved; not needed to reproduce)
% runSessions(xls51, 'Only', {'5-1_20190711_2', '5-1_20190711_3'}, 'Redo', true)   % phase fix 11 Jul (done once; drift.mat saved - do not rerun)
runSessions(xls51)
% check: no "lights off seen at 11 Jul 13:55"; 10 Jul dark period ends at ~12 h (not 21.1)

%% 8c. DeepLabCut, 10 Jul 09:11-22:35 (day 1; dark not usable: 1.9 of 5 animals)   RERUN
dDLC3 = [DATA_ROOT 'DLC\5Tadpoles_Grp1_Grp3'];   % DeepLabCut output (25-fps copies); lab copy: G:\Khaled\Tadpole-Grp-2-Khaled-2026-01-26\vk_Viedos-Kopie_ 25-frams-pro-Sekunde (zum Anpassen)_5Tadpoles_Grp3 & Grp1
h3    = [dDLC3 '_h5'];
v3    = [DATA_ROOT '5Tadpoles_Grp1\20190710_1\'];
st3   = [h3 '_video_starts.xlsx'];
% (conversion and start file: once, see archive 14)
pxmm51 = sessionPxPerMm(xls51, '5-1_20190710_1');       % setting A, ~4.97
R51d = dlcGroupRest(h3, st3, 'Files', '00015', 'FrameRate', 2, 'PxPerMm', pxmm51, 'RestSpeedMm', REST_MM);
G51d = groupSizes(h3, 'PxPerMm', pxmm51);


%% 9. 5-ANIMAL GROUP 2 (5-2) =================================================
d52   = [DATA_ROOT '5Tadpoles_Grp2\'];
src52 = [d52 '20190720_14-34_Basler_acA1300-60gmNIR\Videos'];                 % Basler 10 fps, 20-21 Jul
dlc52 = [DATA_ROOT 'DLC\5Tadpoles_Grp2_Grp4'];   % DeepLabCut output (10-fps copies); lab copy: G:\Khaled\Tadpole-Grp-2-Khaled-2026-01-26 - Copy\vk_Viedos-Kopie_ 10-frams-pro-Sekunde (final)_5Tadpoles_Grp4 & Grp2-(20190719_18-55 & 20190720_09-30)
vs52  = {[d52 '20190717_10-54\Videos\video_starts_stamps.xlsx'], ...
         [d52 '20190717_21-55\Videos\video_starts_stamps.xlsx'], ...
         [d52 '20190718_10-49\Videos\video_starts_stamps.xlsx'], ...
         [d52 '20190719_18-55\Videos\video_starts_stamps.xlsx'], ...
         [d52 '20190720_09-30\Videos\video_starts_stamps.xlsx'], ...
         [src52 '_2fps\video_starts_2fps.xlsx']};
st52  = vs52(4:5);

%% 9a. Start times from the stamps (once per folder)
T = readStamps([d52 '20190717_10-54\Videos'], 'Date', '2019-07-17');   % 001 start edited to 10:59:06 (5-min pause)
T = readStamps([d52 '20190717_21-55\Videos'], 'Date', '2019-07-17');
T = readStamps([d52 '20190718_10-49\Videos'], 'Date', '2019-07-18');
T = readStamps([d52 '20190719_18-55\Videos'], 'Date', '2019-07-19');
T = readStamps([d52 '20190720_09-30\Videos'], 'Date', '2019-07-20');

%% 9b. Basler 20-21 July: 2 fps without copies, start time
D = dedupAvi(src52, [src52 '_2fps'])
S = splitDedupVideos([src52 '_2fps'], zeros(0, 2), {1, 1, '2019-07-20 14:35:10.000'});
% check: first row of video_starts_2fps.xlsx = 2019-07-20 14:35:10

%% 9c. Automatic analysis (pixels)
% prepSessions(xls52)   % once: setups, dish circles, seeds, calibration clicks (saved; not needed to reproduce)
% prepSessions(xls52, 'Steps', {'exclude'}, 'Only', {'5-2_20190717'})
runSessions(xls52, 'VideoStarts', vs52)

%% 9d. DeepLabCut: identity-free rest (Table 7), body sizes (Table S1)   RERUN
% T = dlcInventory(dlc52)   % lists the raw DeepLabCut .csv files (optional; not needed for any result)
% conversion (once): dlcToSleap(dlc52, [DATA_ROOT 'DLC_h5_unfiltered'], 'Filtered', false, ...
%     'Videos', {[d52 '20190719_18-55\Videos'], [d52 '20190720_09-30\Videos']});
px52 = sessionPxPerMm(xls52, '5-2_20190720');              % setting A, ~4.96
R52d = dlcGroupRest([DATA_ROOT 'DLC_h5_unfiltered'], st52, 'Files', '^2019', 'PxPerMm', px52, 'RestSpeedMm', REST_MM);
G52  = groupSizes([DATA_ROOT 'DLC_h5_unfiltered'], 'Files', '^2019', 'PxPerMm', px52);
% neighbour disturbance without identities (size-uniform group; compare with 6-1 below)   NEW
I52f = groupInteractionsFree([DATA_ROOT 'DLC_h5_unfiltered'], 'Starts', st52, 'Files', '^2019', ...
                             'PxPerMm', px52, 'Name', '5-2', 'OutFile', [DATA_ROOT 'DLC_h5_unfiltered\interactions_free.xlsx']);
% calibration: the same identity-free test on the 6-1 SLEAP sessions (labels ignored), to compare with I61
I61c = groupInteractionsFree({A1, A2x}, 'Name', '6-1 labels ignored');   % calibration only; I61f (with the middle of the night, section 15a) is the one used in Fig. 6


%% 10. 5-ANIMAL GROUP 4 (5-4) ================================================
% Basler 10 fps duplicate-frame files; start times from the folder names, confirmed by the
% switches (lights-off 20:38, lights-on 08:30 within 1 min in every session). 12:08 = 24-min files.
% Stretches without usable images (nothing detected there; check det/smp):
%   21-13: lights-on 26 Jul 08:30:44 -> image saturated (white) to the end (~1 h; video 007 empty)
%   17-39: 26 Jul 20:38-21:15 image black (IR off); IR switched on with flicker 21:14:39-21:15:16
%          -> possibly leave out ~30 min after 21:15 as handling (check the rest just after)
d54 = [DATA_ROOT '5Tadpoles_Grp4\'];
vs54 = [d54 '5Tadpoles_20190726_17-39\Videos\5-4_20190726_17-39_video_starts.xlsx'];   % 17-39: video 002 split at the dark part

%% 10a. Join check, automatic analysis (pixels)
R54 = batchJoinCheck({xls54}, [DATA_ROOT 'check']);      % done 4 Dec: no joins, switches on time
% prepSessions(xls54)   % once: setups, dish circles, seeds, calibration clicks (saved; not needed to reproduce)
runSessions(xls54, 'VideoStarts', vs54)

%% 10b. DeepLabCut 25 Jul 12:08-16:08 (from the Grp4 & Grp2 DLC folder)   RERUN
h54  = [DATA_ROOT 'DLC_h5_5-4'];
st54 = [h54 '_video_starts.xlsx'];
% (conversion and start file: once, see archive 14)
pxmm54 = sessionPxPerMm(xls54, '5-4_20190725_12-08');   % setting B, ~5.03
R54d = dlcGroupRest(h54, st54, 'Files', 'grp5', 'FrameRate', 10, 'PxPerMm', pxmm54, 'RestSpeedMm', REST_MM, 'BinMin', 30);
G54  = groupSizes(h54, 'Files', 'grp5', 'PxPerMm', pxmm54);


%% 14. FIGURES FOR THE PAPER (Figs 1-6) ======================================   NEW

%% 14a. Figs 1 and 2: tracking-free and manual scoring (independent of the SLEAP tracking)
% Code Fig. 1 (paper Fig. 2): still fraction by hour after lights-off, from the drift.mat of every session (section 2a / 4a).
% Check the printed nights: 10-animal group 4 = 29, 30, 31 Jul and 1 Aug; 6-animal group = 23 and 24 Jul.
% The pooled still fractions should match the Results (28% / 11% first 3 h of darkness, 30% / 13% last 3 h).
f104 = dir([d104 'Results\**\drift.mat']); f104 = fullfile({f104.folder}, {f104.name})'
f61  = dir([d61  'Results\**\drift.mat']); f61  = fullfile({f61.folder},  {f61.name})'
P104 = nightProfile(f104, [], 'LightsOff', '20:38:00', 'LightsOn', '08:31:00', 'Plot', false, 'OutFolder', [d104 'nightProfile']);
P61  = nightProfile(f61,  [], 'LightsOff', '20:38:00', 'LightsOn', '08:31:00', 'Plot', false, 'OutFolder', [d61 'nightProfile']);
% Code Fig. 2 (paper Fig. 3): blind manual scoring of the 3-animal group, quiet animals by 3 h after lights-off.
% Final blind scores (same files as section 3f): first scored night (1.4 days after placement) first, then the latest
% scored night (4.4 days; in the 7 Aug 21:08 folder). The 5 Aug folder holds only light clips.
dS = [DATA_ROOT 'PerturbationAnalysis\3Tadpole_FinalPerturbationAnalysis_JO\'];
q3 = strcat(dS, {'analysis_3T_0803_11-35_darkTest_radius', 'analysis_3T_0807_21-08_darkTest_radius'}, '\scoring_both_new_radius\scores.mat');
Q3 = scoreEvents([], 'Mode', 'analyze', 'Files', q3, 'LightsOff', '20:38:00', 'LightsOn', '08:31:00');
F12 = paperFigures(struct('P104', P104, 'P61', P61, 'Q3', Q3), 'Figs', [1 2], 'OutDir', [d61 'PaperFigures'], ...
                   'Fig2Names', {'First night (1.4 days in the jar)', 'Latest night (4.4 days)'});

%% 14b. Figs 3-6 (SLEAP / DeepLabCut structs)
% Needs the structs of sections 2b, 2c, 2d2, 2g, 4c2 and 9d (run those first). Saving them once
% lets the figures be remade later without rerunning the analyses.
S = struct('A1', A1, 'A1n', A1n, 'A2', A2, 'A10', A10, 'A2e', A2e, 'A2m', A2m, 'W1', W1, 'W2e', W2e, 'I61', I61, 'L61', L61, ...
           'R52d', R52d, 'I52f', I52f, 'I61f', I61f, 'I104f', I104f, ...
           'H61', H61, 'WS', readtable([DATA_ROOT 'check\wallShare_groupR.xlsx'], 'Sheet', 'summary'));   % H61: section 2g; WS: section 16c
save([d61 'paperStructs.mat'], '-struct', 'S', '-v7.3');
% S = load([d61 'paperStructs.mat']);                              % later sessions: start here
F = paperFigures(S, 'Figs', 3:6, 'OutDir', [d61 'PaperFigures']); % Fig3-6 as PDF (vector), colour EPS and PNG (300 dpi)
% F = paperFigures(S, 'Figs', 6);                                  % one figure, not saved
% Pass rates of Fig. 6D use the tracked hours and animals of each group:
% paperFigures(S, 'Figs', 6, 'PassHours', [17.6 5; 27.9 6; 20.6 10]);


%% 12. CHECKS ACROSS GROUPS ==================================================

%% 12a. Joins in converted 10-fps videos (writes no videos); details per session
R = batchJoinCheck({xls61, xls104, xls101, xls3T}, [DATA_ROOT 'check']);
T1 = joinBoundaries([DATA_ROOT 'check\6-1_20190723_11-09'], '2019-07-23 11:09:00');
T2 = joinBoundaries([DATA_ROOT 'check\3-1_20190803_11-35'], '2019-08-03 11:35:00');

%% 12b. Summaries of all groups + light switches against the schedule (reuses drift.mat)
% only groups whose runs have finished; CHECK rows = switch > 2 min off
% (known: 3-1 4 Aug lights-on 07:14 is real)
S11 = checkLightSchedule({xls61, xls104, xls101, xls102, xls51, xls52, xls3T, xls105, xls54}, ...
        'VideoStarts', {vs61, '', '', vs102, '', vs52, '', vs105, vs54}, ...
        'Names', {'6-1', '10-4', '10-1', '10-2', '5-1', '5-2', '3-1', '10-5', '5-4'}, ...
        'Out', [DATA_ROOT 'check\light_schedule.xlsx']);


%% 15. FINAL CHECKS ON THE EXISTING DATA (Dec 2026) ===========================
% Needs the structs of sections 2b-2d2
% (A1, A1n, A2, W1, W2e), 4c (A10, W10) and the new groupInteractionsFree.m (passes now carry
% their clock time). Shortcut: S = load([d61 'paperStructs.mat']); then use S.A1 etc.

%% 15a. Passes again, now with clock times (same numbers as before, plus a 'clock' column)
I61f  = groupInteractionsFree({A1, A1n, A2x}, 'Name', '6-1 labels ignored');
I104f = groupInteractionsFree({A10}, 'Name', '10-4 labels ignored');

%% 15b. Rest place vs infrared: rerun sleapWall so that every group has W.light.tests
W1  = sleapWall(A1,  'WallMm', WALL_MM, 'CentreMm', CENTRE_MM, 'ObjectZoneMm', OBJ_MM);
W2e = sleapWall(A2e, 'WallMm', WALL_MM, 'CentreMm', CENTRE_MM, 'ObjectZoneMm', OBJ_MM);
W10 = sleapWall(A10, 'SplitAt', '16:14', 'WallMm', WALL_MM, 'CentreMm', CENTRE_MM, 'ObjectZoneMm', OBJ_MM);

%% 15c. Detection robustness, timing of the drop and recovery, passes through the night, infrared
G = struct('name',  {'6-animal, 23-24 Jul', '6-animal, 24-25 Jul', '10-animal group 4, 31 Jul-1 Aug'}, ...
           'group', {'6-animal group', '6-animal group', '10-animal group 4'}, ...
           'A',     {{A1, A1n}, {A2}, {A10}}, ...
           'I',     {I61f, I61f, I104f}, ...
           'nAnimals', {6, 6, 10}, ...
           'K',     {4:6, 4:6, 7:10}, ...
           'W',     {{W1}, {W2e}, {W10}});
FC = finalChecks(G, 'OutFile', [d61 'PaperFigures\final_checks.xlsx']);

%% 15d. Earphone in the dark from SLEAP (group 4; outline drawn earlier by speakerWall)
%  If the file is not there: dir([d104 'Results\**\speaker_outline.mat'])
SW10 = speakerWallSleap(A10, [d104 'Results\T10-G4_20190731_15-27\speaker_outline.mat'], 'GapMm', GAP_MM, 'ZoneMm', ZONE_MM);

%% 15e. Numbers to check against the text (paste the printed output back)
% Fig 2 after merging night fragments (section 14a): the nightProfile lines for both nights
% Fig 3, light phase: rest % per group as printed by paperFigures(S, 'Figs', 3)
% Table S1: body sizes of 10-animal group 4 and the 3-animal group
G104 = groupSizes([d104 'H5_20190731_15-27'], 'PxPerMm', px104)
G3   = groupSizes([d3 'H5_11-20'], 'PxPerMm', px3)

%% 16. ADDITIONS FOR THE FINAL VERSION (Dec 2026) ===========================

%% 16a. Group 3-A in the light (2 Aug): coupling, who starts group activity, rest-bout starts and ends
% Needs A3 (section 3b). The 6-A versions are L61 and H61 in section 2g.
L3 = sleapLeaders({A3}, 'Names', {'2 Aug'}, 'OutFile', [d3 'sleap_leaders_3.xlsx']);
H3 = sleapBoutHazards({A3}, 'Names', {'2 Aug'}, 'OutFile', [d3 'sleap_bout_hazards_3.xlsx']);

%% 16b. Table 4 and Fig. 2A,B: still and swimming per night; trend across each night
% nightProfile of every group (as P104 and P61 in section 14a), then one table for all groups.
% Light vs. dark per night: nights with >= 2 h of both phases. Trend: nights with >= 3 dark hours.
d51 = [DATA_ROOT '5Tadpoles_Grp1\'];
G7 = {'10-A', d102; '10-B', d105; '10-C', d104; '6-A', d61; '5-A', d51; '5-B', d52; '5-C', d54};
Pg = cell(size(G7, 1), 1);
for g = 1:size(G7, 1)
    fg = dir([G7{g, 2} 'Results\**\drift.mat']); fg = fullfile({fg.folder}, {fg.name})';
    Pg{g} = nightProfile(fg, [], 'LightsOff', '20:38:00', 'LightsOn', '08:31:00', 'Plot', false, ...
                         'OutFolder', [G7{g, 2} 'nightProfile']);
end
[T4, TT] = nightTables(Pg, G7(:, 1), 'OutFolder', [DATA_ROOT 'check']);
% Fig. 2A,B (paired dark/light values per night), from the command line with Python 3:
%   python python/figswim.py <DATA_ROOT>/check/table4_allGroups.xlsx FigS_swim_dark_light.pdf

%% 16c. Time near the wall in all groups (Table S3, Fig. 7C), tracking-free positions
% The dark phases of 3-A on 3-4 and 4-5 Aug are skipped (detection below 40%).
WSall = wallShare({'10-A', d102; '10-B', d105; '10-C', d104; '6-A', d61; ...
                   '5-A', d51; '5-B', d52; '5-C', d54; '3-A', d3}, ...
                  'Skip', {'3-A', '20190803_11-35', 'dark'; '3-A', '20190804_12-35', 'dark'}, ...
                  'RadiusMm', 'group', 'Exclude', {'2019-07-24 20:48', '2019-07-24 21:50'; '2019-08-02 14:50', '2019-08-02 15:50'}, ...
                  'Out', [DATA_ROOT 'check\wallShare_groupR.xlsx']);   % wall radius = median of the group's session fits (Methods)

%% 16d. Table 8 without the dark phases of 3-4 and 4-5 Aug (detection below 40%)
% From the hourly output of section 3c (both zones); ratio = hours-weighted observed / expected share.
for zf = {'speaker_wall_3-12mm.xlsx', 'speaker_wall_6-15mm.xlsx'}
    X = readtable([d3 'Results\' zf{1}]); X = X(strcmp(X.speaker, 'yes'), :);
    X = X(~(strcmp(X.phase, 'dark') & ismember(X.session, {'20190803_11-35', '20190804_12-35'})), :);
    for ph = {'light', 'dark'}
        Y = X(strcmp(X.phase, ph{1}), :);
        fprintf('%s %-5s %5.1f h  observed %4.1f%%  expected %4.1f%%  ratio %.2f\n', zf{1}, ph{1}, sum(Y.hours), ...
            sum(Y.hours .* Y.nearSpeakerPct) / sum(Y.hours), sum(Y.hours .* Y.nearSpeakerRotatedPct) / sum(Y.hours), ...
            sum(Y.hours .* Y.nearSpeakerPct) / sum(Y.hours .* Y.nearSpeakerRotatedPct));
    end
end

%% 16e. Group 3-A, night of 3-4 Aug: SLEAP with a new model (Methods; Fig. S5)
% 1) Brighten the dark videos (005-010) and track them, from the SLEAP 1.6.3 environment:
%      python python/run_sleap_overnight.py --test        (first video only)
%      python python/run_sleap_overnight.py --thr 0.1     (all; peak threshold 0.1)
%    (set VIDEO_DIR and the two model folders at the top of the script; models in the data deposit)
% 2) Remove detections on the earphone (outline drawn once per video; kept in earphoneZones.mat)
d3n = [d3 '3Tadpoles_20190803_11-35\'];
TC = cleanEarphoneDetections([d3n 'Videos\Dark\H5_thr0.1'], [d3n 'Videos\Dark\H5_thr0.1_clean'], ...
        [d3n 'Videos\Dark\Brightened'], [d3n 'Videos\Dark\earphoneZones.mat']);   % paper: 6-34% removed per video
% 3) Identity-free rest of the whole night, of the best-detected videos (005, 009, 010) and of the middle (006-008)
A3n = sleapIndividuals([d3n 'Videos\Dark\H5_thr0.1_clean'], [d3n 'Videos'], [d3n 'Videos'], ...
        'StartTime', '2019-08-03 11:35:00', 'PxPerMm', px3, 'LinkBy', 'names', 'MaxJumpPx', 150, ...
        'RestSpeedMm', REST_MM, 'Plot', false);
sets = struct('name', {'good', 'middle'}, 'vids', {{'005', '009', '010'}, {'006', '007', '008'}});
A3sub = struct();
for s = sets
    outD = [d3n 'Videos\Dark\H5_clean_' s.name]; if ~isfolder(outD), mkdir(outD); end
    for v = s.vids
        f = dir(fullfile(d3n, 'Videos\Dark\H5_thr0.1_clean', ['*' v{1} '*.h5']));
        copyfile(fullfile(f.folder, f.name), outD);
    end
    A3sub.(s.name) = sleapIndividuals(outD, [d3n 'Videos'], [d3n 'Videos'], ...
        'StartTime', '2019-08-03 11:35:00', 'PxPerMm', px3, 'LinkBy', 'names', 'MaxJumpPx', 150, ...
        'RestSpeedMm', REST_MM, 'Plot', false);
end
% Read the line 'Identity-free group rest ... dark x%, light y%' of each run (paper: 54/67%, 59%, 48%).
% 4) Fig. S5: one frame (video 008, frame 50418) as recorded, brightened, and with the SLEAP points
%    run figEarphoneFrame.m (set its folders at the top)
