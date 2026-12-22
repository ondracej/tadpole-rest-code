function out = scoreEvents(videos, varargin)
%SCOREEVENTS  Blind manual scoring of animals around sound playbacks and
%matched control times (for recordings where automatic detection fails,
%e.g. large animals in the dark).
%
%   1) SCORE (opens a window; progress is saved after every clip, so you
%      can quit with Q and continue later with the same call):
%      scoreEvents(videoFolder, 'PlaybackLog', 'Playbacks.txt', ...
%                  'StartTime', datenum(2019,8,5,17,42,46), 'ROI', [339 292 232])
%
%   0) Before a visibility control (see 'Degrade'): choose how strongly to
%      degrade, by comparing real dark frames with degraded light frames:
%      scoreEvents(videoFolder, 'Mode', 'degradepreview', 'ROI', [339 292 232])
%      Pick the column (contrast level) where the animals are as hard to see
%      as in the real dark column, then score with 'DegradeContrast', <level>.
%
%   2) ANALYSE one or more scored nights:
%      R = scoreEvents([], 'Mode', 'analyze', 'Files', {'night1/scores.mat', 'night2/scores.mat'})
%
%   For every sound in the chosen phase ('Phase', default dark) the program
%   picks 'NControls' control times: same phase, within 'MatchWin' s of that
%   sound, at least 'MinDistance' s from any sound. All clips are shown in
%   random order and look the same: you are not told which are sounds.
%
%   Three states: QUIET (no movement at all), FIDGET (back and forth,
%   bumping, tail flicks in place) and SWIM (moves to a new spot). Use the
%   same rule in every clip and phase.
%
%   Each clip has two steps:
%     BEFORE  loops -Before ... 0 s. Click every animal you can see, where
%             it is at the END of the loop:
%               left click                 = quiet (green)
%               middle click or shift+click = fidget (yellow)
%               right click (or ctrl+click) = swim (magenta)
%             Click an existing marker to cycle quiet -> fidget -> swim.
%     AFTER   loops 0 ... RespWin s, markers stay where you put them. Every
%             animal starts as QUIET (no ring). Click a marker (or press its
%             number) to cycle what it did in this loop:
%             quiet -> fidget (yellow ring) -> swim (red ring) -> quiet.
%   Keys:  Space = next step / next clip    B = back to BEFORE
%          V = view: contrast-boosted / background-subtracted / motion
%          + / - = brightness               P = pause / play, <- / -> = step
%          R = replay this step from its start
%          U = undo last marker             S = skip clip (cannot be scored)
%          Backspace = previous clip (markers loaded; correct, then Space)
%          G = show / hide a circle of radius 'SwimRadius' around every
%              marker: an animal that leaves its circle at any time in the
%              loop counts as SWIM; inside it = quiet or fidget
%          M = measure a distance (then two clicks), e.g. a body length
%          Q or closing the window = save and stop
%
%   The views: 'boosted' = the video with stretched contrast. 'background-
%   subtracted' = darker than the long-term background (+-'BgWin' s, 90th
%   percentile) shows bright, averaged over 2 frames: resting animals stand
%   out, fixed reflections vanish. 'motion' = change over the last 'MotionLag'
%   s: anything that moved lights up.
%
%   Analysis (per phase, sound vs control; Fisher exact tests):
%     arousal   quiet before -> any movement after; quiet -> swim after
%     escalation fidget before -> swim after
%     freezing  fidget or swim before -> quiet after
%     states before: share of quiet / fidget / swim per phase (all clips)
%     visibility: animals marked per clip (should not differ by type)
%   Older two-state scores (resting / moving) are still read: moving counts
%   as 'active' and the fidget/swim rows stay empty for them.
%
%   Options
%     'Mode'        'score' (default) or 'analyze'
%     'PlaybackLog' log file(s) with "Sound at time hh:mm:ss.fff"
%     'StartTime'   datenum of the first frame of the first video
%     'ROI'         [cx cy r]: the clip is cropped to this circle (+ margin)
%     'Phase'       'dark' (default), 'light' or 'both'
%     'PhaseThreshold'  brightness separating dark and light (default: auto)
%     'NControls'   control clips per sound (default 2)
%     'MinDistance' min. s between a control and any sound (default 120)
%     'MatchWin'    controls within this many s of their sound (default 1800)
%     'Before'      s shown before the event (default 10)
%     'RespWin'     s shown after the event (default 5)
%     'BgWin'       s before/after used for the background (default 600)
%     'BgStep'      s between background frames (default 10)
%     'MotionLag'   s for the motion view (default 1)
%     'Speed'       playback speed factor (default 4: 2 real frames/s -> 8/s)
%     'Degrade'     n > 0: VISIBILITY CONTROL. Adds n clips from random light-
%                   phase times (away from sounds), degraded to look like the
%                   dark phase of the same night: the night's dark/light
%                   illumination pattern, lower animal contrast
%                   ('DegradeContrast', default 0.45 = dark/light animal
%                   contrast), blur ('DegradeBlur', 0.7 px), added noise
%                   matched to the measured dark-frame noise, rounding to the
%                   few dark grey levels and JPEG compression
%                   ('DegradeQuality', 75; lower = blockier). Choose
%                   'DegradeContrast' first with Mode 'degradepreview'. Scored like any other clip, mixed
%                   in at random. If degraded light clips come out 'quiet' as
%                   often as real dark clips, a dark/light difference in
%                   quiet rest is a visibility artefact; if they stay at the
%                   light level, it is behaviour. Best together with
%                   'Phase','dark', so all clips look dark.
%     'Scan'        [nDark nLight]: adds clips at random dark / light times
%                   (away from sounds and other clips), scored like all
%                   others. For rest without sounds: spreads clips evenly
%                   over the night. Works without a playback log (then
%                   leave 'PlaybackLog' empty).
%     'SwimRadius'  radius of the swim circles in pixels (default 30; set it
%                   to about half a body length, measured with M). Fixed when
%                   a scoring folder is set up and stored with the scores.
%     'Review'      true: open the window even when all clips are scored, at
%                   the last clip; go back with Backspace to correct
%     'Loop'        true (default): each step loops; false: plays once and
%                   stops on the last frame (R = replay)
%     'Seed'        random seed for controls and order (default 1)
%     'OutFolder'   default 'scoreEvents_results' (setup + scores.mat)
%     'Files'       analyze mode: scores.mat files to pool
%     'LightsOff', 'LightsOn'  analyze mode: clock times ('hh:mm:ss'); adds
%                   a table of QUIET animals by hours after lights-off
%                   ('BinH' h bins, default 3), per file and pooled, real
%                   dark clips only, with a trend test

    p = inputParser;
    p.addParameter('Mode', 'score');
    p.addParameter('PlaybackLog', '');
    p.addParameter('StartTime', []);
    p.addParameter('ROI', []);
    p.addParameter('Phase', 'dark');
    p.addParameter('PhaseThreshold', []);
    p.addParameter('NControls', 2);
    p.addParameter('MinDistance', 120);
    p.addParameter('MatchWin', 1800);
    p.addParameter('Before', 10);
    p.addParameter('RespWin', 5);
    p.addParameter('BgWin', 600);
    p.addParameter('BgStep', 10);
    p.addParameter('MotionLag', 1);
    p.addParameter('Speed', 4);
    p.addParameter('Loop', true);
    p.addParameter('Review', false);
    p.addParameter('Degrade', 0);
    p.addParameter('DegradeContrast', 0.45);
    p.addParameter('DegradeBlur', 0.7);
    p.addParameter('DegradeQuality', 75);
    p.addParameter('Levels', [0.45 0.3 0.2 0.12]);
    p.addParameter('SwimRadius', 30);
    p.addParameter('Scan', [0 0]);
    p.addParameter('LightsOff', '');
    p.addParameter('LightsOn', '');
    p.addParameter('BinH', 3);
    p.addParameter('Seed', 1);
    p.addParameter('OutFolder', 'scoreEvents_results');
    p.addParameter('Files', {});
    p.parse(varargin{:});
    opt = p.Results;

    if strcmpi(opt.Mode, 'degradepreview')
        out = degradePreview(listVideos(videos), opt);
        return
    end
    if strcmpi(opt.Mode, 'analyze')
        files = opt.Files;
        if isempty(files), files = {fullfile(opt.OutFolder, 'scores.mat')}; end
        if ischar(files), files = {files}; end
        out = analyzeScores(files, opt);
        return
    end

    % ---------------------------------------------------------------- setup
    if ~exist(opt.OutFolder, 'dir'), mkdir(opt.OutFolder); end
    setupFile = fullfile(opt.OutFolder, 'score_setup.mat');
    scoreFile = fullfile(opt.OutFolder, 'scores.mat');
    vids = listVideos(videos);
    if exist(setupFile, 'file')
        tmp = load(setupFile);
        if isempty(tmp.E) || ~isfield(tmp.E, 'order')      % left over from a run without events
            delete(setupFile);
            if exist(scoreFile, 'file'), delete(scoreFile); end
        end
    end
    if exist(setupFile, 'file')
        tmp = load(setupFile); E = tmp.E; info = tmp.info;
        if ~isequal(info.videos(:), vids(:))
            error('scoreEvents:setup', ['%s was made for other videos. Use another ''OutFolder'' ', ...
                  'or delete it.'], setupFile);
        end
        fprintf('Continuing: %s\n', setupFile);
    else
        if (isempty(opt.PlaybackLog) && ~any(opt.Scan)) || isempty(opt.StartTime) || isempty(opt.ROI)
            error('scoreEvents:input', 'Give ''PlaybackLog'' (or ''Scan''), ''StartTime'' and ''ROI''.');
        end
        [E, info] = makeEvents(vids, opt);
        if isempty(E)
            error('scoreEvents:none', ['No clip to score: no sound of this log falls in the %s phase of ', ...
                  'these videos and no ''Scan'' clips (check the log, StartTime and ''Phase''). Nothing was saved.'], opt.Phase);
        end
        save(setupFile, 'E', 'info');
    end
    if exist(scoreFile, 'file')
        tmp = load(scoreFile); S = tmp.S;
    else
        S = repmat(struct('id', [], 'done', false, 'skipped', false, 'pos', zeros(0, 2), ...
                          'before', zeros(0, 1), 'after', zeros(0, 1), 'moved', false(0, 1), ...
                          'scale', 3, 'swimRadius', [], 'when', []), numel(E), 1);
        for k = 1:numel(E), S(k).id = E(k).id; end
    end
    todo = find(~[S([E.order]).done]);
    fprintf('%d clips (%d sounds, %d controls, %d scan, %d degraded light), %d still to score.\n', numel(E), ...
            sum(strcmp({E.type}, 'sound')), sum(strcmp({E.type}, 'control')), sum(strcmp({E.type}, 'scan')), ...
            sum(strcmp({E.type}, 'degraded')), numel(todo));
    if isempty(todo) && ~opt.Review
        fprintf('All clips are scored. Analyse with scoreEvents([], ''Mode'', ''analyze'', ''Files'', {''%s''})\n', scoreFile);
        out = S; return
    end
    S = runGUI(E, S, info, opt, scoreFile);
    out = S;
end


% =========================================================================
function [E, info] = makeEvents(vids, opt)
    nV = numel(vids); nF = zeros(nV, 1); fps = nF;
    for k = 1:nV
        v = VideoReader(vids{k});
        try, nF(k) = v.NumFrames; catch, nF(k) = v.NumberOfFrames; end
        fps(k) = v.FrameRate;
    end
    tOff = [0; cumsum(nF(1:end - 1) ./ fps(1:end - 1))];
    tEnd = tOff(end) + nF(end) / fps(end);
    roi = opt.ROI;
    % phase threshold
    thr = opt.PhaseThreshold;
    if isempty(thr)
        md = [];
        for k = 1:nV
            for i = round(linspace(1, nF(k), 8))
                md(end + 1) = roiMedian(readGray(vids{k}, i), roi); %#ok<AGROW>
            end
        end
        thr = (min(md) + max(md)) / 2;
        if max(md) < 1.5 * min(md)                     % only one phase in these videos
            if median(md) < 60, thr = Inf; ph = 'dark'; else, thr = -Inf; ph = 'light'; end
            fprintf('Brightness hardly changes (%.0f-%.0f): treating all videos as %s.\n', min(md), max(md), ph);
        end
    end
    loc = @(t) locate(t, tOff, nF, fps);
    okWin = @(t) windowOK(t, loc, opt, nF, fps);
    phaseAt = @(t) phaseOf(t, loc, vids, roi, thr);
    if isempty(opt.PlaybackLog)
        tAll = zeros(0, 1);
    else
        if ischar(opt.PlaybackLog) && ~exist(opt.PlaybackLog, 'file')
            error('scoreEvents:log', 'Playback log not found: %s', opt.PlaybackLog);
        end
        tAll = logTimes(opt.PlaybackLog, opt.StartTime);
    end
    tS = tAll(tAll > opt.Before & tAll < tEnd - opt.RespWin);
    fprintf('%d sounds in the log, %d inside the videos (%.1f h from the start time).\n', ...
            numel(tAll), numel(tS), tEnd / 3600);
    want = phaseWanted(opt.Phase);
    E = struct('id', {}, 'type', {}, 't', {}, 'video', {}, 'frame', {}, 'phase', {}, 'sound', {});
    keep = [];
    for j = 1:numel(tS)
        if ~okWin(tS(j)), continue; end
        ph = phaseAt(tS(j));
        if ~ismember(ph, want), continue; end
        keep(end + 1) = j; %#ok<AGROW>
        [k, i] = loc(tS(j));
        E(end + 1) = struct('id', 0, 'type', 'sound', 't', tS(j), 'video', k, 'frame', i, ...
                            'phase', ph, 'sound', j); %#ok<AGROW>
    end
    fprintf('%d of %d logged sounds fall in the chosen phase with a full clip.\n', numel(keep), numel(tS));
    setSeed(opt.Seed);
    for j = keep
        got = 0; tries = 0;
        while got < opt.NControls && tries < 2000
            tries = tries + 1;
            tc = tS(j) + (2 * rand - 1) * opt.MatchWin;
            if tc < opt.Before || tc > tEnd - opt.RespWin, continue; end
            if min(abs(tS - tc)) < opt.MinDistance, continue; end
            tc0 = [E.t];
            if any(abs(tc0(~strcmp({E.type}, 'sound')) - tc) < opt.Before + opt.RespWin), continue; end
            if ~okWin(tc) || phaseAt(tc) ~= phaseAt(tS(j)), continue; end
            [k, i] = loc(tc);
            E(end + 1) = struct('id', 0, 'type', 'control', 't', tc, 'video', k, 'frame', i, ...
                                'phase', phaseAt(tc), 'sound', j); %#ok<AGROW>
            got = got + 1;
        end
        if got < opt.NControls
            warning('scoreEvents:ctrl', 'Sound %d: only %d control(s) found.', j, got);
        end
    end
    % random scan clips in the dark and light (no sound)
    sc = [opt.Scan(:)' 0 0]; sc = sc(1:2);
    tUsed = [tS(:); [E.t]'];
    for ph = [0 1]
        got = 0; tries = 0;
        while got < sc(ph + 1) && tries < 20000
            tries = tries + 1;
            tc = opt.Before + rand * (tEnd - opt.Before - opt.RespWin);
            if ~isempty(tS) && min(abs(tS - tc)) < opt.MinDistance, continue; end
            if any(abs(tUsed - tc) < opt.Before + opt.RespWin), continue; end
            if ~okWin(tc) || phaseAt(tc) ~= ph, continue; end
            [k, i] = loc(tc);
            E(end + 1) = struct('id', 0, 'type', 'scan', 't', tc, 'video', k, 'frame', i, ...
                                'phase', ph, 'sound', 0); %#ok<AGROW>
            tUsed(end + 1) = tc; got = got + 1; %#ok<AGROW>
        end
        if sc(ph + 1) > 0
            fprintf('%d of %d %s scan clips found.\n', got, sc(ph + 1), ternary(ph == 0, 'dark', 'light'));
        end
    end
    deg = [];
    if opt.Degrade > 0
        deg = degradeSetup(vids, nF, fps, roi, thr, opt);
        tAll2 = [tS(:); [E.t]'];
        got = 0; tries = 0;
        while got < opt.Degrade && tries < 20000
            tries = tries + 1;
            tc = opt.Before + rand * (tEnd - opt.Before - opt.RespWin);
            if ~isempty(tS) && min(abs(tS - tc)) < opt.MinDistance, continue; end
            if any(abs(tAll2 - tc) < opt.Before + opt.RespWin), continue; end
            if ~okWin(tc) || phaseAt(tc) ~= 1, continue; end
            [k, i] = loc(tc);
            E(end + 1) = struct('id', 0, 'type', 'degraded', 't', tc, 'video', k, 'frame', i, ...
                                'phase', 2, 'sound', 0); %#ok<AGROW>
            tAll2(end + 1) = tc; got = got + 1; %#ok<AGROW>
        end
        fprintf('%d degraded light clips added (dark-like: noise +%.2f grey levels, contrast x%.2f).\n', ...
                got, deg.noise, deg.contrast);
    end
    for k = 1:numel(E), E(k).id = k; end
    ord = randperm(numel(E));
    for k = 1:numel(E), E(k).order = ord(k); end           % k-th clip shown = E(ord(k))
    info = struct('videos', {vids}, 'nF', nF, 'fps', fps, 'tOff', tOff, 'roi', roi, ...
                  'phaseThreshold', thr, 'options', opt, 'created', datestr(now), 'degrade', deg);
end


function out = degradePreview(vids, opt)
% Real dark frames next to degraded light frames at several contrast levels.
    if isempty(opt.ROI), error('scoreEvents:roi', 'Give ''ROI''.'); end
    roi = opt.ROI; nV = numel(vids); nF = zeros(nV, 1); fps = nF;
    for k = 1:nV
        v = VideoReader(vids{k}); nF(k) = numFramesOf(v); fps(k) = v.FrameRate;
    end
    md = []; pos = zeros(0, 2);
    for k = 1:nV
        for i = round(linspace(1, max(1, nF(k) - 20), 12))
            md(end + 1) = roiMedian(readGray(vids{k}, i), roi); pos(end + 1, :) = [k i]; %#ok<AGROW>
        end
    end
    thr = opt.PhaseThreshold; if isempty(thr), thr = (min(md) + max(md)) / 2; end
    D = degradeSetup(vids, nF, fps, roi, thr, opt);
    dk = pos(md < thr, :); lt = pos(md >= thr, :);
    setSeed(opt.Seed);
    m = round(roi(3) + 12); [H, W] = size(readGray(vids{1}, 1));
    ys = max(1, round(roi(2)) - m):min(H, round(roi(2)) + m);
    xs = max(1, round(roi(1)) - m):min(W, round(roi(1)) + m);
    lev = opt.Levels; nRow = 3;
    fig = figure('Name', 'Degrade preview', 'Color', 'k', 'Position', [40 40 300 * (numel(lev) + 1) 300 * nRow]);
    colormap(fig, gray(256));
    for r = 1:nRow
        pd = dk(randi(size(dk, 1)), :); pl = lt(randi(size(lt, 1)), :);
        fd = double(readGray(vids{pd(1)}, pd(2))); fl = double(readGray(vids{pl(1)}, pl(2)));
        tiles = {fd(ys, xs)};
        for c = 1:numel(lev)
            D2 = D; D2.contrast = lev(c);
            tiles{end + 1} = degradeFrame(fl(ys, xs), D2, ys, xs); %#ok<AGROW>
        end
        for c = 1:numel(tiles)
            a = tiles{c}; v = sort(a(:)); lo = v(max(1, round(0.01 * end))); hi = v(round(0.997 * end));
            ax = subplot(nRow, numel(tiles), (r - 1) * numel(tiles) + c);
            image(ax, uint8(255 * min(max((a - lo) / max(hi - lo, 1), 0), 1))); axis(ax, 'image', 'off');
            if r == 1
                if c == 1, t = 'REAL DARK'; else, t = sprintf('degraded light, contrast %.2f', lev(c - 1)); end
                title(ax, t, 'Color', 'w');
            end
        end
    end
    fprintf(['Each row: a random real dark frame (left) and a random light frame degraded at\n', ...
             'contrast levels %s. Choose the level where the animals are as hard to\n', ...
             'see as in the real dark frames (not easier), then score with ''DegradeContrast'', <level>.\n', ...
             'Lower ''DegradeQuality'' (e.g. 60) makes the degraded frames blockier, like real dark.\n'], mat2str(lev));
    out = D;
end


function D = degradeSetup(vids, nF, fps, roi, thr, opt)
% Parameters that make light frames look like this night's dark frames.
    dk = {}; lt = {};
    for k = 1:numel(vids)
        for i = round(linspace(1, max(1, nF(k) - 20), 12))
            f = double(readGray(vids{k}, i));
            if roiMedian(f, roi) >= thr, lt{end + 1} = [k i]; else, dk{end + 1} = [k i]; end %#ok<AGROW>
        end
    end
    if numel(dk) < 3 || numel(lt) < 3
        error('scoreEvents:degrade', 'Degrade needs both dark and light frames in these videos.');
    end
    [H, W] = size(readGray(vids{1}, 1));
    [xx, yy] = meshgrid(1:W, 1:H);
    inR = hypot(xx - roi(1), yy - roi(2)) <= roi(3);
    stackOf = @(L) cell2mat(reshape(cellfun(@(p) double(readGray(vids{p(1)}, p(2))), L, ...
                                            'UniformOutput', false), 1, 1, []));
    mD = median(stackOf(dk), 3); mL = median(stackOf(lt), 3);
    D.gain = imgaussfilt(mD, 4) ./ max(imgaussfilt(mL, 4), 1);
    D.contrast = opt.DegradeContrast; D.blur = opt.DegradeBlur; D.quality = opt.DegradeQuality;
    % noise of real dark frames (consecutive real frames), relative to brightness
    rD = [];
    for q = 1:min(8, numel(dk))
        [a, b] = realPair(vids{dk{q}(1)}, dk{q}(2), fps(dk{q}(1)));
        if ~isempty(a), rD(end + 1) = pairNoise(a, b, inR) / median(a(inR)); end %#ok<AGROW>
    end
    % added noise that reproduces it on degraded light frames
    pairs = {};
    for q = 1:min(6, numel(lt))
        [a, b] = realPair(vids{lt{q}(1)}, lt{q}(2), fps(lt{q}(1)));
        if ~isempty(a), pairs{end + 1} = {a, b}; end %#ok<AGROW>
    end
    pairs = pairs(1:min(4, numel(pairs)));
    cand = [0 0.5 1 1.5 2 3 4]; rel = nan(size(cand));
    for c = 1:numel(cand)                              % relative noise grows with the added noise
        D.noise = cand(c); setSeed(7); r = [];
        for q = 1:numel(pairs)
            a = degradeFrame(pairs{q}{1}, D, 1:H, 1:W); b = degradeFrame(pairs{q}{2}, D, 1:H, 1:W);
            r(end + 1) = pairNoise(a, b, inR) / max(median(a(inR)), 1); %#ok<AGROW>
        end
        rel(c) = median(r);
        if rel(c) > median(rD), break; end
    end
    ok = isfinite(rel);
    if median(rD) <= rel(1), D.noise = 0;
    elseif median(rD) >= max(rel(ok)), D.noise = cand(find(ok, 1, 'last'));
    else
        c = find(rel >= median(rD), 1);                % first candidate above the target
        w = (median(rD) - rel(c - 1)) / max(rel(c) - rel(c - 1), eps);
        D.noise = cand(c - 1) + w * (cand(c) - cand(c - 1));
    end
    D.noise = round(D.noise * 10) / 10;
    D.darkRelNoise = median(rD);
    fprintf('Dark frames: relative noise %.3f; degraded light frames matched with %.1f grey levels added noise.\n', ...
            D.darkRelNoise, D.noise);
end


function [a, b] = realPair(file, i, fr)
% two consecutive REAL frames (the file repeats frames) starting at i
    v = VideoReader(file);
    n = min(i + ceil(2 * fr), numFramesOf(v));
    F = read(v, [i n]); F = squeeze(F(:, :, 1, :));
    a = []; b = [];
    for j = 2:size(F, 3)
        if ~isequal(F(:, :, j), F(:, :, 1)), a = double(F(:, :, 1)); b = double(F(:, :, j)); return; end
    end
end


function n = numFramesOf(v)
    try, n = v.NumFrames; catch, n = v.NumberOfFrames; end
end


function s = pairNoise(a, b, inR)
    d = b(inR) - a(inR); d = d(abs(d) < 12);
    s = std(d) / sqrt(2);
end


function g = degradeFrame(f, D, ys, xs)
% light frame (double, cropped to ys/xs) -> dark-like frame
    bg = imgaussfilt(f, 24);
    g = (bg + (f - bg) * D.contrast) .* D.gain(ys, xs);
    if D.blur > 0, g = imgaussfilt(g, D.blur); end
    g = g + D.noise * randn(size(g));
    g = uint8(min(max(round(g), 0), 255));
    tmp = [tempname '.jpg'];
    imwrite(g, tmp, 'jpg', 'Quality', D.quality);
    g = double(imread(tmp)); delete(tmp);
end


function [k, i] = locate(t, tOff, nF, fps)
    k = find(tOff <= t, 1, 'last');
    i = round((t - tOff(k)) * fps(k)) + 1;
    i = min(max(i, 1), nF(k));
end


function ok = windowOK(t, loc, opt, nF, fps)
    [k, i] = loc(t);
    ok = i - ceil(opt.Before * fps(k)) - 2 >= 1 && i + ceil(opt.RespWin * fps(k)) <= nF(k);
end


function ph = phaseOf(t, loc, vids, roi, thr)
    [k, i] = loc(t);
    ph = double(roiMedian(readGray(vids{k}, i), roi) >= thr);   % 0 dark, 1 light
end


function w = phaseWanted(s)
    switch lower(s)
        case 'dark', w = 0;
        case 'light', w = 1;
        otherwise, w = [0 1];
    end
end


function m = roiMedian(f, roi)
    [H, W] = size(f);
    [xx, yy] = meshgrid(1:W, 1:H);
    in = hypot(xx - roi(1), yy - roi(2)) <= roi(3);
    m = median(double(f(in)));
end


% =========================================================================
function C = loadClip(e, info, opt)
% Real frames (duplicates dropped) from -Before to +RespWin, cropped, in
% three views.
    v = VideoReader(info.videos{e.video});
    fr = info.fps(e.video); n = info.nF(e.video);
    i1 = max(1, e.frame - ceil(opt.Before * fr) - ceil(opt.MotionLag * fr));
    i2 = min(n, e.frame + ceil(opt.RespWin * fr));
    F = read(v, [i1 i2]);
    F = squeeze(F(:, :, 1, :));
    roi = info.roi; m = round(roi(3) + 12);
    [H, W, ~] = size(F);
    ys = max(1, round(roi(2)) - m):min(H, round(roi(2)) + m);
    xs = max(1, round(roi(1)) - m):min(W, round(roi(1)) + m);
    keep = true(1, size(F, 3));
    for j = 2:size(F, 3), keep(j) = ~isequal(F(:, :, j), F(:, :, j - 1)); end
    idx = find(keep);
    rel = (i1 - 1 + idx - e.frame) / fr;
    G = double(F(ys, xs, idx));
    isDeg = isfield(e, 'type') && strcmp(e.type, 'degraded');
    if isDeg
        for j = 1:size(G, 3), G(:, :, j) = degradeFrame(G(:, :, j), info.degrade, ys, xs); end
    end
    % background: 90th percentile of frames around the event (same video)
    bi = unique(min(max(e.frame + round((-opt.BgWin:opt.BgStep:opt.BgWin) * fr), 1), n));
    B = zeros(numel(ys), numel(xs), numel(bi));
    for q = 1:numel(bi)
        f = read(v, bi(q)); B(:, :, q) = double(f(ys, xs, 1));
        if isDeg, B(:, :, q) = degradeFrame(B(:, :, q), info.degrade, ys, xs); end
    end
    B = sort(B, 3); bg = B(:, :, max(1, round(0.9 * size(B, 3))));
    [gx, gy] = meshgrid(xs, ys);
    inC = hypot(gx - roi(1), gy - roi(2)) <= roi(3);
    % view 1: contrast-boosted
    lo = pct(G(repmat(inC, 1, 1, size(G, 3))), 1); hi = pct(G(repmat(inC, 1, 1, size(G, 3))), 99.7);
    V1 = uint8(255 * min(max((G - lo) / max(hi - lo, 1), 0), 1));
    % view 2: darker than background, 2-frame average, smoothed
    D = zeros(size(G));
    for j = 1:size(G, 3)
        a = bg - G(:, :, j);
        if j > 1, a = (a + bg - G(:, :, j - 1)) / 2; end
        D(:, :, j) = imgaussfilt(a, 2);
    end
    dv = D(repmat(inC, 1, 1, size(D, 3)));
    dlo = pct(dv, 50); dhi = pct(dv, 99.8);
    V2 = uint8(255 * min(max((D - dlo) / max(dhi - dlo, eps), 0), 1));
    % view 3: motion over MotionLag s
    lag = max(1, round(opt.MotionLag * 2));               % real frames are ~0.5 s apart
    M = zeros(size(G));
    for j = 1:size(G, 3)
        jj = max(1, j - lag);
        M(:, :, j) = imgaussfilt(abs(G(:, :, j) - G(:, :, jj)), 2);
    end
    mv = M(repmat(inC, 1, 1, size(M, 3)));
    mhi = pct(mv, 99.9);
    V3 = uint8(255 * min(M / max(mhi, eps), 1));
    sel = rel >= -opt.Before - 1e-9;
    C.rel = rel(sel); C.views = {V1(:, :, sel), V2(:, :, sel), V3(:, :, sel)};
    C.names = {'boosted', 'background-subtracted', 'motion'};
    C.x0 = xs(1) - 1; C.y0 = ys(1) - 1; C.mask = inC;
end


% =========================================================================
function S = runGUI(E, S, info, opt, scoreFile)
    order = [E.order];                                  % k-th clip shown = E(order(k))
    N = numel(order);
    first = find(~[S(order).done], 1);
    if isempty(first), first = N; end                  % 'Review': everything scored, start at the last clip
    st = struct('k', first, 'stage', 'before', 'view', 2, 'gain', 1, 'frame', 1, 'paused', false, ...
                'pos', zeros(0, 2), 'before', zeros(0, 1), 'after', zeros(0, 1), 'quit', false, ...
                'circles', true, 'measuring', false, 'mpts', zeros(0, 2), 'msg', '');
    % swim-circle radius: fixed per scoring folder
    if isfield(info.options, 'SwimRadius') && ~isempty(info.options.SwimRadius)
        R0 = info.options.SwimRadius;
        if R0 ~= opt.SwimRadius
            warning('scoreEvents:radius', ['This folder was set up with SwimRadius %g px; using that ', ...
                    '(a new radius needs a new OutFolder).'], R0);
        end
    else
        R0 = opt.SwimRadius; info.options.SwimRadius = R0;     % older folder: store it now
    end
    fprintf('Swim circle radius: %g px (G = show/hide).\n', R0);
    hCirc = gobjects(0); hMeas = gobjects(0);
    C = [];
    fig = figure('Name', 'scoreEvents', 'NumberTitle', 'off', 'MenuBar', 'none', 'ToolBar', 'none', ...
                 'Color', [0.1 0.1 0.1], 'KeyPressFcn', @onKey, 'WindowButtonDownFcn', @onClick, ...
                 'CloseRequestFcn', @onClose, 'Position', [100 60 820 900]);
    ax = axes('Parent', fig, 'Position', [0.03 0.12 0.94 0.83]);
    hImg = image(ax, zeros(10, 10, 'uint8')); colormap(ax, gray(256)); axis(ax, 'image', 'off');
    set(hImg, 'HitTest', 'off'); hold(ax, 'on');
    hMark = gobjects(0); hTxt = gobjects(0); hRing = gobjects(0);
    hTitle = title(ax, '', 'Color', 'w', 'FontSize', 12);
    uicontrol(fig, 'Style', 'text', 'Units', 'normalized', 'Position', [0.02 0.005 0.96 0.1], ...
        'BackgroundColor', [0.1 0.1 0.1], 'ForegroundColor', [0.85 0.85 0.85], 'FontSize', 10, ...
        'HorizontalAlignment', 'left', 'String', { ...
        'BEFORE (position at the end): left = QUIET, middle/shift+click = FIDGET, right = SWIM; click a marker = cycle.', ...
        'AFTER: all start QUIET; click a marker (or its number) to cycle: fidget (yellow) -> swim (red) -> quiet.   Space = next,  B = back', ...
        'V = view,  +/- = brightness,  P = pause/play,  R = replay,  <-/-> = step,  U = undo,  S = skip,  Q = save and stop', ...
        'Backspace = previous clip (your markers are loaded; correct them and press Space to save again)', ...
        'G = swim circles on/off (leaving the circle at any time = SWIM),  M = measure a distance (two clicks)'});
    tm = timer('ExecutionMode', 'fixedRate', 'Period', round(1000 / (2 * opt.Speed)) / 1000, ...
               'TimerFcn', @(~, ~) tick(), 'BusyMode', 'drop');
    loadCurrent();
    start(tm);
    uiwait(fig);
    if isvalid(tm), stop(tm); delete(tm); end
    if isvalid(fig), delete(fig); end
    fprintf('Saved %d of %d clips to %s\n', sum([S.done]), numel(S), scoreFile);

    % ---------------------------------------------------------------------
    function loadCurrent()
        if isempty(st.k) || st.k > N
            fprintf('All clips scored.\n'); st.quit = true; uiresume(fig); return
        end
        c = order(st.k); e = E(c);
        set(hTitle, 'String', sprintf('Clip %d of %d: loading ...', st.k, N));
        drawnow;
        C = loadClip(e, info, opt);
        st.stage = 'before'; st.frame = 1; st.paused = false; st.msg = ''; st.measuring = false;
        delete(hMeas(isgraphics(hMeas)));
        st.pos = zeros(0, 2); st.before = zeros(0, 1); st.after = zeros(0, 1);
        if S(c).done && ~S(c).skipped && ~isempty(S(c).pos)    % scored before: load it for editing
            st.pos = S(c).pos - [C.x0 C.y0];
            if isfield(S, 'scale') && isequal(S(c).scale, 3)
                st.before = S(c).before(:); st.after = S(c).after(:);
            else
                st.before = 2 * double(S(c).before(:) > 0); st.after = 2 * double(S(c).moved(:));
            end
        end
        redrawMarks(); showFrame();
    end

    function k = nextUndone(k0)
        k = find(~[S(order(k0 + 1:end)).done], 1) + k0;
        if isempty(k), k = find(~[S(order).done], 1); end   % any left earlier on?
        if isempty(k) && k0 < N, k = k0 + 1; end           % all scored (review): just the next one
    end

    function idx = stageFrames()
        if strcmp(st.stage, 'before'), idx = find(C.rel < 0);
        else, idx = find(C.rel >= 0 & C.rel <= opt.RespWin); end
        if isempty(idx), idx = 1; end
    end

    function tick()
        if ~isvalid(fig) || isempty(C) || st.paused, return; end
        idx = stageFrames();
        st.frame = st.frame + 1;
        if st.frame > numel(idx)
            if opt.Loop, st.frame = 1;
            else, st.frame = numel(idx); st.paused = true; end
        end
        showFrame();
    end

    function showFrame()
        idx = stageFrames();
        st.frame = min(max(st.frame, 1), numel(idx));
        j = idx(st.frame);
        V = C.views{st.view}(:, :, j);
        set(hImg, 'CData', uint8(min(double(V) * st.gain, 255)));
        stageName = upper(st.stage);
        if st.measuring, ask = 'MEASURING: click two points';
        elseif ~isempty(st.msg), ask = st.msg;
        elseif strcmp(st.stage, 'before'), ask = 'click every animal (left quiet / middle fidget / right swim)';
        else, ask = 'click animals that moved (once fidget, twice swim)'; end
        again = ternary(S(order(st.k)).done, '  (scored before: editing)', '');
        set(hTitle, 'String', sprintf('Clip %d of %d%s  |  %s  t = %+.1f s  |  %s  |  view: %s%s', ...
            st.k, N, again, stageName, C.rel(j), ask, C.names{st.view}, ...
            ternary(st.paused, '  (paused)', '')));
        drawnow limitrate;
    end

    function redrawMarks()
        delete(hMark(isgraphics(hMark))); delete(hTxt(isgraphics(hTxt))); delete(hRing(isgraphics(hRing)));
        delete(hCirc(isgraphics(hCirc)));
        hMark = gobjects(0); hTxt = gobjects(0); hRing = gobjects(0); hCirc = gobjects(0);
        tc = linspace(0, 2 * pi, 64);
        for a = 1:size(st.pos, 1)
            cols = {[0.2 0.9 0.3], [1 0.85 0.1], [1 0.3 1]};      % quiet, fidget, swim
            col = cols{st.before(a) + 1};
            hMark(end + 1) = plot(ax, st.pos(a, 1), st.pos(a, 2), 'o', 'MarkerSize', 14, ...
                                  'LineWidth', 2, 'Color', col, 'HitTest', 'off'); %#ok<AGROW>
            if st.circles
                hCirc(end + 1) = plot(ax, st.pos(a, 1) + R0 * cos(tc), st.pos(a, 2) + R0 * sin(tc), ':', ...
                                      'LineWidth', 1.2, 'Color', [0.6 0.85 1], 'HitTest', 'off'); %#ok<AGROW>
            end
            hTxt(end + 1) = text(ax, st.pos(a, 1) + 12, st.pos(a, 2) - 12, sprintf('%d', a), ...
                                 'Color', col, 'FontSize', 12, 'FontWeight', 'bold', 'HitTest', 'off'); %#ok<AGROW>
            if strcmp(st.stage, 'after') && st.after(a) > 0
                rc = ternary(st.after(a) == 1, [1 0.85 0.1], [1 0.2 0.2]);
                hRing(end + 1) = plot(ax, st.pos(a, 1), st.pos(a, 2), 'o', 'MarkerSize', 24, ...
                                      'LineWidth', 3, 'Color', rc, 'HitTest', 'off'); %#ok<AGROW>
            end
        end
    end

    function onClick(~, ~)
        if isempty(C), return; end
        cp = get(ax, 'CurrentPoint'); x = cp(1, 1); y = cp(1, 2);
        sz = size(C.views{1});
        if x < 1 || y < 1 || x > sz(2) || y > sz(1), return; end
        if st.measuring
            st.mpts(end + 1, :) = [x y];
            delete(hMeas(isgraphics(hMeas)));
            hMeas = plot(ax, st.mpts(:, 1), st.mpts(:, 2), 'c-+', 'LineWidth', 1.5, 'HitTest', 'off');
            if size(st.mpts, 1) == 2
                d = hypot(diff(st.mpts(:, 1)), diff(st.mpts(:, 2)));
                st.msg = sprintf('distance %.0f px (swim radius %g px)', d, R0);
                fprintf('Measured: %.1f px\n', d);
                st.measuring = false;
            end
            showFrame(); return
        end
        near = [];
        if ~isempty(st.pos)
            d = hypot(st.pos(:, 1) - x, st.pos(:, 2) - y);
            [dm, near] = min(d); if dm > 12, near = []; end
        end
        if strcmp(st.stage, 'before')
            if ~isempty(near)
                st.before(near) = mod(st.before(near) + 1, 3);
            else
                switch get(fig, 'SelectionType')
                    case 'extend', b = 1;                   % middle click / shift+click
                    case 'alt', b = 2;                      % right click / ctrl+click
                    otherwise, b = 0;
                end
                st.pos(end + 1, :) = [x y];
                st.before(end + 1, 1) = b;
                st.after(end + 1, 1) = 0;
            end
        elseif ~isempty(near)
            st.after(near) = mod(st.after(near) + 1, 3);
        end
        redrawMarks();
    end

    function onKey(~, ev)
        if isempty(C), return; end
        k = ev.Key;
        switch k
            case 'space'
                if strcmp(st.stage, 'before')
                    st.stage = 'after'; st.frame = 1; st.paused = false;
                else
                    saveClip(false); return
                end
            case 'b', st.stage = 'before'; st.frame = 1; st.paused = false;
            case 'v', st.view = mod(st.view, 3) + 1;
            case {'add', 'equal', 'plus'}, st.gain = min(st.gain * 1.25, 8);
            case {'subtract', 'hyphen', 'minus'}, st.gain = max(st.gain / 1.25, 0.25);
            case 'p', st.paused = ~st.paused;
            case 'r', st.frame = 1; st.paused = false;
            case 'leftarrow', st.paused = true; st.frame = st.frame - 1;
            case 'rightarrow', st.paused = true; st.frame = st.frame + 1;
            case 'u'
                if ~isempty(st.pos)
                    st.pos(end, :) = []; st.before(end) = []; st.after(end) = [];
                end
            case 's', saveClip(true); return
            case 'backspace'
                if st.k > 1, st.k = st.k - 1; loadCurrent(); end
                return
            case 'q', onClose(); return
            case 'g', st.circles = ~st.circles;
            case 'm'
                st.measuring = true; st.mpts = zeros(0, 2); st.msg = '';
                delete(hMeas(isgraphics(hMeas)));
            otherwise
                d = str2double(ev.Character);
                if strcmp(st.stage, 'after') && isfinite(d) && d >= 1 && d <= size(st.pos, 1)
                    st.after(d) = mod(st.after(d) + 1, 3);
                end
        end
        redrawMarks(); showFrame();
    end

    function saveClip(skipped)
        c = order(st.k);
        S(c).done = true; S(c).skipped = skipped;
        S(c).pos = st.pos + [C.x0 C.y0];                  % back to full-frame pixels
        S(c).before = st.before; S(c).after = st.after; S(c).moved = st.after > 0;
        S(c).scale = 3; S(c).swimRadius = R0; S(c).when = datestr(now);
        saveScores();
        st.k = nextUndone(st.k);
        loadCurrent();
    end

    function saveScores()
        info2 = info; E2 = E; %#ok<NASGU>
        save(scoreFile, 'S', 'E2', 'info2');
    end

    function onClose(~, ~)
        saveScores();
        st.quit = true;
        if isvalid(tm), stop(tm); end
        uiresume(fig);
    end
end


% =========================================================================
function R = analyzeScores(files, opt)
    rows = struct('file', {}, 'type', {}, 'phase', {}, 'before', {}, 'after', {}, 'three', {}, 'clip', {}, 'clock', {});
    vis = struct('file', {}, 'type', {}, 'phase', {}, 'n', {});
    nSkip = 0; radii = [];
    for f = 1:numel(files)
        tmp = load(files{f});
        S = tmp.S; E = tmp.E2;
        t0 = NaN;
        if isfield(tmp, 'info2') && isfield(tmp.info2.options, 'StartTime') && ~isempty(tmp.info2.options.StartTime)
            t0 = tmp.info2.options.StartTime;
        end
        if isfield(S, 'swimRadius'), radii = [radii, S([S.done]).swimRadius]; end %#ok<AGROW>
        for c = 1:numel(S)
            if ~S(c).done, continue; end
            if S(c).skipped, nSkip = nSkip + 1; continue; end
            e = E([E.id] == S(c).id);
            vis(end + 1) = struct('file', f, 'type', e.type, 'phase', e.phase, 'n', size(S(c).pos, 1)); %#ok<AGROW>
            three = isfield(S, 'scale') && isequal(S(c).scale, 3);
            for a = 1:size(S(c).pos, 1)
                if three
                    b = S(c).before(a); af = S(c).after(a);
                else                                        % old two-state scores: 1 = active
                    b = double(S(c).before(a) > 0); af = double(S(c).moved(a));
                end
                rows(end + 1) = struct('file', f, 'type', e.type, 'phase', e.phase, ...
                    'before', b, 'after', af, 'three', three, 'clip', c, ...
                    'clock', mod((t0 + e.t / 86400) * 24, 24)); %#ok<AGROW>
            end
        end
    end
    names = {'dark', 'light', 'light, degraded'};
    nS = sum(strcmp({vis.type}, 'sound')); nC = sum(strcmp({vis.type}, 'control'));
    nD = sum(strcmp({vis.type}, 'degraded')); nSc = sum(strcmp({vis.type}, 'scan'));
    fprintf('\n%d scored clips (%d sounds, %d controls, %d scan, %d degraded light) from %d file(s); %d skipped.\n', ...
            numel(vis), nS, nC, nSc, nD, numel(files), nSkip);
    if ~isempty(radii)
        u = unique(radii);
        fprintf('Swim circle radius: %s px%s\n', mat2str(u), ternary(numel(u) > 1, ...
                '  (DIFFERENT radii pooled: the swim threshold is not the same in all files!)', ''));
    end
    if isempty(rows), R = struct(); fprintf('No animals marked.\n'); return; end
    T = {rows.type}; P = [rows.phase]; Bf = [rows.before]; Af = [rows.after]; Th = [rows.three];
    Mv = Af > 0;
    if any(Th) && any(~Th)
        fprintf('   Note: mixing three-state and older two-state scores; fidget/swim rows use the three-state files only.\n');
    end
    isS = strcmp(T, 'sound'); isCtl = strcmp(T, 'control');   % scan / degraded clips are neither
    R.rows = rows; R.visibility = vis;
    fprintf('\n   %-5s %-28s %20s %20s %8s\n', 'Phase', 'Measure', 'after sound', 'at control', 'p');
    R.table = struct('phase', {}, 'measure', {}, 'kS', {}, 'nS', {}, 'kC', {}, 'nC', {}, 'p', {});
    for q = [0 1]
        if ~any(P == q), continue; end
        % arousal: quiet before -> any movement / swimming after
        m = P == q & Bf == 0;
        addRow(names{q + 1}, 'arousal: quiet -> any move', m & isS, m & isCtl, Mv);
        m3 = m & Th;
        if any(m3), addRow(names{q + 1}, 'arousal: quiet -> swim', m3 & isS, m3 & isCtl, Af == 2); end
        % escalation: fidget before -> swim after
        m = P == q & Th & Bf == 1;
        if any(m), addRow(names{q + 1}, 'escalation: fidget -> swim', m & isS, m & isCtl, Af == 2); end
        % freezing: active before -> quiet after
        m = P == q & Bf > 0;
        addRow(names{q + 1}, 'freezing: active -> quiet', m & isS, m & isCtl, ~Mv);
        % visibility
        vq = [vis.phase] == q; vs = strcmp({vis.type}, 'sound'); vc = strcmp({vis.type}, 'control');
        fprintf('   %-5s %-28s %14.1f /clip %14.1f /clip %8.2g\n', names{q + 1}, 'animals marked', ...
                mean([vis(vq & vs).n]), mean([vis(vq & vc).n]), rankSumP([vis(vq & vs).n], [vis(vq & vc).n]));
    end
    % states before the event (sounds and controls together; describes the phase)
    fprintf('\n   States BEFORE the event (all clips)    quiet   fidget    swim   animals  per clip\n');
    R.states = struct('phase', {}, 'quiet', {}, 'fidget', {}, 'swim', {}, 'n', {}, 'perClip', {});
    for q = [0 1 2]
        m = P == q & Th;
        if ~any(m), continue; end
        pc = mean([vis([vis.phase] == q).n]);
        fprintf('   %-18s %18.0f%% %7.0f%% %7.0f%% %8d %9.1f\n', names{q + 1}, 100 * mean(Bf(m) == 0), ...
                100 * mean(Bf(m) == 1), 100 * mean(Bf(m) == 2), sum(m), pc);
        R.states(end + 1) = struct('phase', names{q + 1}, 'quiet', mean(Bf(m) == 0), ...
            'fidget', mean(Bf(m) == 1), 'swim', mean(Bf(m) == 2), 'n', sum(m), 'perClip', pc);
    end
    if any(P == 2 & Th)
        md = P == 2 & Th;
        fprintf('   Visibility control, share QUIET (Fisher):\n');
        for q = [0 1]
            m = P == q & Th;
            if ~any(m), continue; end
            pv = fisherP(sum(Bf(md) == 0), sum(md), sum(Bf(m) == 0), sum(m));
            fprintf('     degraded light %.0f%% vs %s %.0f%%: p = %.2g\n', 100 * mean(Bf(md) == 0), ...
                    names{q + 1}, 100 * mean(Bf(m) == 0), pv);
        end
        fprintf(['     Degraded light like real light -> the dark/light difference is behaviour;\n', ...
                 '     degraded light like real dark -> it comes from poorer visibility in the dark.\n']);
    end
    if numel(files) > 1 && any(Th)
        fprintf('\n   Share QUIET before the event, per file (quiet / animals):        dark            light         degraded\n');
        for f = 1:numel(files)
            cells = cell(1, 3);
            for q = [0 1 2]
                m = [rows.file] == f & P == q & Th;
                if any(m), cells{q + 1} = sprintf('%3.0f%% (%d/%d)', 100 * mean(Bf(m) == 0), sum(Bf(m) == 0), sum(m));
                else, cells{q + 1} = '      -'; end
            end
            fprintf('   %-55s %-15s %-15s %-15s\n', shortName(files{f}), cells{:});
        end
    end
    if numel(files) > 1
        isC = strcmp(T, 'control');                    % degraded clips are neither
        fprintf('\n   Per file (arousal, quiet animals, dark and light): moved after sound / after control\n');
        for f = 1:numel(files)
            m = [rows.file] == f & Bf == 0;
            fprintf('   %-55s %3d/%-3d  %3d/%-3d\n', shortName(files{f}), sum(Mv(m & isS)), sum(m & isS), ...
                    sum(Mv(m & isC)), sum(m & isC));
        end
    end
    if ~isempty(opt.LightsOff)
        offH = clockH(opt.LightsOff); dLen = 24;
        if ~isempty(opt.LightsOn), dLen = mod(clockH(opt.LightsOn) - offH, 24); end
        hA = mod([rows.clock] - offH, 24);
        ed = 0:opt.BinH:ceil(dLen / opt.BinH) * opt.BinH; nb = numel(ed) - 1;
        Kq = zeros(numel(files), nb); Nq = Kq;
        for f = 1:numel(files)
            for b = 1:nb
                m = [rows.file] == f & P == 0 & Th & hA >= ed(b) & hA < ed(b + 1);
                Kq(f, b) = sum(Bf(m) == 0); Nq(f, b) = sum(m);
            end
        end
        fprintf('\n   QUIET by hours after lights-off (%s), real dark clips:\n   %-8s', opt.LightsOff, 'hours');
        for f = 1:numel(files), fprintf(' %15s', sprintf('file %d', f)); end
        fprintf(' %15s\n', 'pooled');
        for b = 1:nb
            if sum(Nq(:, b)) == 0, continue; end
            fprintf('   %2g-%-5g', ed(b), ed(b + 1));
            for f = 1:numel(files)
                if Nq(f, b) > 0, fprintf(' %15s', sprintf('%.0f%% (%d/%d)', 100 * Kq(f, b) / Nq(f, b), Kq(f, b), Nq(f, b)));
                else, fprintf(' %15s', '-'); end
            end
            fprintf(' %15s\n', sprintf('%.0f%% (%d/%d)', 100 * sum(Kq(:, b)) / sum(Nq(:, b)), sum(Kq(:, b)), sum(Nq(:, b))));
        end
        ok = sum(Nq, 1) > 0;
        if sum(ok) >= 3
            [z, pT] = trendTest(sum(Kq(:, ok), 1), sum(Nq(:, ok), 1));
            fprintf('   Trend across the night (pooled): z = %+.2f, p = %.2g (approximate)\n', z, pT);
        end
        for f = 1:numel(files), fprintf('   file %d = %s\n', f, shortName(files{f})); end
        R.byHour = struct('edges', ed, 'quiet', Kq, 'n', Nq);
    end
    fprintf(['   Animals are counted per clip; the same animal appears in several clips, so treat\n', ...
             '   p-values as approximate. Scoring was blind to clip type.\n']);

    function addRow(ph, lab, ms, mc, hit)
        kS = sum(hit(ms)); nS2 = sum(ms); kC = sum(hit(mc)); nC2 = sum(mc);
        if nS2 == 0 || nC2 == 0
            fprintf('   %-5s %-28s %20s %20s\n', ph, lab, sprintf('%d/%d', kS, nS2), sprintf('%d/%d', kC, nC2));
            pv = NaN;
        else
            pv = fisherP(kS, nS2, kC, nC2);
            fprintf('   %-5s %-28s %8.0f%% (%3d/%3d) %8.0f%% (%3d/%3d) %8.2g\n', ph, lab, 100 * kS / nS2, ...
                    kS, nS2, 100 * kC / nC2, kC, nC2, pv);
        end
        R.table(end + 1) = struct('phase', ph, 'measure', lab, 'kS', kS, 'nS', nS2, 'kC', kC, ...
                                  'nC', nC2, 'p', pv);
    end
end


% =========================================================================
function p = fisherP(k1, n1, k2, n2)
% Two-sided Fisher exact test for k1/n1 vs k2/n2.
    K = k1 + k2; N = n1 + n2;
    lp = @(k) gammaln(K + 1) - gammaln(k + 1) - gammaln(K - k + 1) + ...
              gammaln(N - K + 1) - gammaln(n1 - k + 1) - gammaln(N - K - n1 + k + 1) - ...
              (gammaln(N + 1) - gammaln(n1 + 1) - gammaln(N - n1 + 1));
    ks = max(0, K - n2):min(K, n1);
    pr = exp(arrayfun(lp, ks));
    p0 = exp(lp(k1));
    p = min(1, sum(pr(pr <= p0 * (1 + 1e-7))));
end


function h = clockH(x)
    if ischar(x) || isstring(x)
        v = sscanf(char(x), '%d:%d:%d'); v(end + 1:3) = 0; h = v(1) + v(2) / 60 + v(3) / 3600;
    else
        h = x;
    end
end


function [z, p] = trendTest(k, n)
% Cochran-Armitage trend test, scores 0, 1, 2, ...
    k = k(:); n = n(:); x = (0:numel(k) - 1)';
    pp = sum(k) / sum(n);
    V = pp * (1 - pp) * (sum(n .* x .^ 2) - sum(n .* x) ^ 2 / sum(n));
    if V <= 0, z = 0; p = 1; return; end
    z = sum(x .* (k - n * pp)) / sqrt(V); p = erfc(abs(z) / sqrt(2));
end


function p = rankSumP(a, b)
% Normal approximation of the Wilcoxon rank-sum test (ties averaged).
    a = a(:); b = b(:);
    if numel(a) < 2 || numel(b) < 2, p = NaN; return; end
    x = [a; b]; [~, o] = sort(x); r = zeros(size(x)); r(o) = 1:numel(x);
    [u, ~, g] = unique(x);
    for k = 1:numel(u), r(g == k) = mean(r(g == k)); end
    n1 = numel(a); n2 = numel(b);
    W = sum(r(1:n1)); mu = n1 * (n1 + n2 + 1) / 2;
    sd = sqrt(n1 * n2 * (n1 + n2 + 1) / 12);
    if sd == 0, p = 1; return; end
    p = erfc(abs((W - mu) / sd) / sqrt(2));
end


function t = logTimes(logs, startTime)
    if ischar(logs), logs = {logs}; end
    t = [];
    for q = 1:numel(logs)
        txt = fileread(logs{q});
        tk = regexp(txt, 'Sound at time\s+(\d{1,2}):(\d{2}):(\d{2}(?:\.\d+)?)', 'tokens');
        day = floor(startTime); prev = startTime - 1 / 24;
        for k = 1:numel(tk)
            tod = (str2double(tk{k}{1}) + str2double(tk{k}{2}) / 60 + str2double(tk{k}{3}) / 3600) / 24;
            c = day + tod;
            while c < prev, day = day + 1; c = day + tod; end
            t(end + 1, 1) = (c - startTime) * 86400; prev = c; %#ok<AGROW>
        end
    end
    t = sort(t);
end


function vids = listVideos(videos)
    if isstring(videos), videos = cellstr(videos); if isscalar(videos), videos = videos{1}; end, end
    if ischar(videos) && exist(videos, 'dir')
        L = dir(fullfile(videos, '*.avi'));
        names = {L.name}; names = names(~strncmp(names, '._', 2));
        nums = nan(numel(names), 1);
        for i = 1:numel(names)
            tok = regexp(names{i}, '\d+', 'match');
            if ~isempty(tok), nums(i) = str2double(tok{end}); end
        end
        if any(isnan(nums)), [~, o] = sort(names); else, [~, o] = sort(nums); end
        vids = fullfile(videos, names(o));
    elseif ischar(videos)
        vids = {videos};
    else
        vids = cellstr(videos);
    end
    vids = vids(:)';
    vids = vids(~cellfun(@(f) exist(f, 'dir') == 7, vids));
    if isempty(vids)
        error('scoreEvents:videos', ['No .avi videos found in "%s". Give the folder that holds ', ...
              'the videos, or a cell array of video files.'], char(strjoin(cellstr(videos), ', ')));
    end
    fprintf('%d video(s): %s ... %s\n', numel(vids), shortName(vids{1}), shortName(vids{end}));
end


function g = readGray(file, i)
    v = VideoReader(file); f = read(v, i); g = f(:, :, 1);
end


function q = pct(x, p)
    x = sort(x(:)); if isempty(x), q = 0; return; end
    q = x(max(1, min(numel(x), round(p / 100 * numel(x)))));
end


function setSeed(sd)
    if exist('rng', 'file') || exist('rng', 'builtin'), rng(sd, 'twister');
    else, rand('seed', sd); end %#ok<RAND>
end


function out = ternary(c, a, b)
    if c, out = a; else, out = b; end
end


function s = shortName(f)
% the two folders above the file, e.g. analysis_3T_0807_21-08/scoring_both
    parts = regexp(f, '[\\/]', 'split');
    parts = parts(~cellfun(@isempty, parts));
    if numel(parts) >= 3, s = [parts{end - 2} '/' parts{end - 1}];
    elseif numel(parts) == 2, s = parts{1};
    else, [~, s] = fileparts(f); end
end
