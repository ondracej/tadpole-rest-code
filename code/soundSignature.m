function S = soundSignature(videos, varargin)
%SOUNDSIGNATURE  Find a visible signature of the underwater sound playbacks
%(speaker / cable vibration, surface ripples, reflection flicker) and use
%it to verify or recover sound times.
%
%   1) CHECK on a recording with a playback log:
%      S = soundSignature(videoFolder, 'Mode', 'check', ...
%             'PlaybackLog', 'Playback.txt', 'StartTime', datenum(...), ...
%             'ROI', [cx cy r])
%      For every logged sound and as many control times (no sound), four
%      candidate signals are measured from -Win(1) to +Win(2) s, every real
%      frame. Each event is scored against its own quiet period before
%      (-Win(1) ... -2 s), so slow differences (light / dark) do not matter.
%      Reports which signal peaks at the sound times, how well single sounds
%      are recognised (vs. control times) and where the peak lies relative
%      to the logged time (= timing check).
%
%   2) SCAN a whole recording:
%      S = soundSignature(videoFolder, 'Mode', 'scan', 'Signal', 'speakerEdge', ...
%             'StartTime', datenum(...), 'ROI', [cx cy r])
%      Computes the chosen signal for every real frame, scores it against
%      the preceding 'Baseline' seconds and lists peaks above 'Threshold'
%      (at least 'MinGap' s apart) with their clock times, and writes them as
%      RecoveredPlayback.txt ("Sound at time hh:mm:ss.fff", needs 'StartTime')
%      for groupActivity 'Events' / playbackAnalysis. Detections at light
%      switches are listed separately and dropped. With a
%      'PlaybackLog' it also reports hits, misses and false alarms.
%
%   Candidate signals (per real frame, change vs. the previous real frame;
%   brightness normalised per frame):
%     speakerEdge  mean change in a band along the edge of the speaker and
%                  cable (vibration, sway)
%     speakerAll   median over 12 sectors of that band: only high when the
%                  whole speaker / cable moves, not when one animal sits at it
%     speakerBlur  drop in edge sharpness of speaker / cable (vibration
%                  during the exposure blurs the edge)
%     dishMedian   MEDIAN change over the dish, speaker excluded (ripples
%                  change everything a little; single animals do not move
%                  the median)
%     highlights   mean change in the brightest 2% of dish pixels
%                  (reflections flicker when the surface ripples)
%
%   Options
%     'Mode'        'check' (default) or 'scan'
%     'PlaybackLog' log file(s) with "Sound at time hh:mm:ss.fff"
%     'StartTime'   datenum of the first frame of the first video
%     'ROI'         [cx cy r] analysis circle; default: roi.mat in OutFolder
%     'Win'         [before after] s around events in check mode ([10 10])
%     'NControls'   control times per sound in check mode (1)
%     'CtrlGap'     min. s between a control time and any sound (60)
%     'Signal'      signal for scan mode (default: best from the last check)
%     'Threshold'   z-score for a detection in scan mode (6)
%     'Baseline'    s of preceding frames for the scan baseline (20)
%     'MinGap'      min. s between detections (60)
%     'DupTol'      max. pixel difference for a duplicate frame (0)
%     'OutFolder'   default 'soundSignature_results'
%     'Plot'        default true

    p = inputParser;
    p.addParameter('Mode', 'check');
    p.addParameter('PlaybackLog', '');
    p.addParameter('StartTime', []);
    p.addParameter('ROI', []);
    p.addParameter('Win', [10 10]);
    p.addParameter('NControls', 1);
    p.addParameter('CtrlGap', 60);
    p.addParameter('Signal', '');
    p.addParameter('Threshold', 6);
    p.addParameter('Baseline', 20);
    p.addParameter('MinGap', 60);
    p.addParameter('DupTol', 0);
    p.addParameter('Seed', 1);
    p.addParameter('OutFolder', 'soundSignature_results');
    p.addParameter('Plot', true);
    p.parse(varargin{:});
    opt = p.Results;
    if ~exist(opt.OutFolder, 'dir'), mkdir(opt.OutFolder); end
    if isempty(opt.ROI)
        f = fullfile(opt.OutFolder, 'roi.mat');
        if ~exist(f, 'file')
            error('soundSignature:roi', 'Give ''ROI'', [cx cy r] (e.g. R.roi from groupActivity).');
        end
        tmp = load(f); opt.ROI = tmp.roi;
    end

    vids = listVideos(videos);
    nV = numel(vids); nF = zeros(nV, 1); fps = nF;
    for k = 1:nV
        v = VideoReader(vids{k});
        try, nF(k) = v.NumFrames; catch, nF(k) = v.NumberOfFrames; end
        fps(k) = v.FrameRate;
    end
    tOff = [0; cumsum(nF(1:end - 1) ./ fps(1:end - 1))];
    M = makeMasks(vids, nF, opt);
    fprintf('%d video(s), %.1f h. Speaker/cable edge band %d px, dish %d px.\n', nV, ...
            (tOff(end) + nF(end) / fps(end)) / 3600, sum(M.band(:)), sum(M.dish(:)));

    switch lower(opt.Mode)
        case 'check'
            S = checkMode(vids, nF, fps, tOff, M, opt);
        case 'scan'
            S = scanMode(vids, nF, fps, tOff, M, opt);
        otherwise
            error('soundSignature:mode', 'Mode must be ''check'' or ''scan''.');
    end
end


% =========================================================================
function M = makeMasks(vids, nF, opt)
% Speaker + cable (large dark object near the dish), an edge band around it,
% and the dish without the speaker.
    f0 = double(gray(readOne(vids{1}, 1)));
    [H, W] = size(f0);
    [xx, yy] = meshgrid(1:W, 1:H);
    rr = hypot(xx - opt.ROI(1), yy - opt.ROI(2)) / opt.ROI(3);
    roi = rr <= 1;
    acc = [];
    for k = 1:numel(vids)
        for i = round(linspace(1, nF(k), 4))
            f = double(gray(readOne(vids{k}, i)));
            acc = cat(3, acc, f / max(median(f(roi)), 1));
        end
    end
    md = median(acc, 3);
    dark = md < 0.45 & rr <= 1.3;
    dark = bwareaopen(dark, 800);
    if ~any(dark(:))
        warning('soundSignature:speaker', 'No speaker/cable found; edge signals will be empty.');
    end
    M.speaker = dark;
    M.band = imdilate(dark, strel('disk', 6, 0)) & ~imerode(dark, strel('disk', 2, 0)) & rr <= 1.3;
    M.dish = roi & ~imdilate(dark, strel('disk', 15, 0));
    % sectors of the edge band (angle around the speaker centre): the
    % 'speakerAll' signal needs the WHOLE edge to change, which an animal
    % sitting at one spot of the speaker or cable cannot do
    [sy, sx] = find(dark);
    ang = atan2(yy - mean(sy), xx - mean(sx));
    sec = min(12, floor((ang + pi) / (2 * pi) * 12) + 1);
    M.sector = zeros(H, W); M.sector(M.band) = sec(M.band);
    cnt = accumarray(M.sector(M.band), 1, [12 1]);
    M.sectors = find(cnt >= 50)';
    M.bandIdx = find(M.band); M.bandSec = M.sector(M.bandIdx); M.secCnt = cnt;
    M.roi = roi;
    M.md = md;
end


function m = signals(cur, prev, M)
% Four candidate signals for one real frame vs. the previous real frame.
    c = cur / max(median(cur(M.roi)), 1);
    p = prev / max(median(prev(M.roi)), 1);
    d = abs(c - p);
    m.speakerEdge = mean(d(M.band));
    q = accumarray(M.bandSec, d(M.bandIdx), [12 1]) ./ max(M.secCnt, 1);
    m.speakerAll = median(q(M.sectors));
    [gx, gy] = gradient(c); [hx, hy] = gradient(p);
    m.speakerBlur = mean(hypot(hx(M.band), hy(M.band))) - mean(hypot(gx(M.band), gy(M.band)));
    m.dishMedian = median(d(M.dish));
    v = c(M.dish);
    hiT = prctile_(v, 98);
    hi = M.dish & c >= hiT;
    m.highlights = mean(d(hi));
end


% =========================================================================
function S = checkMode(vids, nF, fps, tOff, M, opt)
    if isempty(opt.PlaybackLog) || isempty(opt.StartTime)
        error('soundSignature:log', 'Check mode needs ''PlaybackLog'' and ''StartTime''.');
    end
    tEnd = tOff(end) + nF(end) / fps(end);
    tS = logTimes(opt.PlaybackLog, opt.StartTime);
    tS = tS(tS >= opt.Win(1) & tS <= tEnd - opt.Win(2));
    seedRandom(opt.Seed);
    tC = [];
    tries = 0;
    while numel(tC) < opt.NControls * numel(tS) && tries < 10000
        tries = tries + 1;
        tc = opt.Win(1) + rand * (tEnd - sum(opt.Win));
        if min(abs([tS; tC] - tc)) > opt.CtrlGap, tC(end + 1, 1) = tc; end %#ok<AGROW>
    end
    if numel(tC) < numel(tS)
        warning('soundSignature:ctrl', 'Only %d control times fit (reduce ''CtrlGap'').', numel(tC));
    end
    names = {'speakerEdge', 'speakerAll', 'speakerBlur', 'dishMedian', 'highlights'};
    fprintf('Check: %d sounds, %d control times, %g s before to %g s after\n', ...
            numel(tS), numel(tC), opt.Win(1), opt.Win(2));
    times = [tS; tC]; isS = [true(numel(tS), 1); false(numel(tC), 1)];
    bins = -opt.Win(1):0.5:opt.Win(2);
    Z = nan(numel(times), numel(bins), numel(names));
    for e = 1:numel(times)
        [rel, mm] = eventSignals(vids, nF, fps, tOff, times(e), opt, M, names);
        if isempty(rel), continue; end
        pre = rel >= -opt.Win(1) & rel <= -2;
        for s = 1:numel(names)
            x = mm(:, s);
            mu = median(x(pre)); sd = 1.4826 * median(abs(x(pre) - mu)) + eps;
            z = (x - mu) / sd;
            for b = 1:numel(bins)
                in = rel >= bins(b) - 0.25 & rel < bins(b) + 0.25;
                if any(in), Z(e, b, s) = max(z(in)); end
            end
        end
        if mod(e, 10) == 0, fprintf('  %d / %d events\n', e, numel(times)); end
    end
    % peak per event in the window around the logged time
    pk = bins >= -1 & bins <= 3;
    fprintf('\n   %-12s %14s %14s %22s %18s\n', 'Signal', 'peak z sound', 'peak z ctrl', ...
            'sounds found (5% FA)', 'peak time (s)');
    S.signals = names; S.bins = bins; S.Z = Z; S.isSound = isS; S.times = times;
    best = ''; bestHit = -1;
    for s = 1:numel(names)
        P = max(Z(:, pk, s), [], 2);
        thr = prctile_(P(~isS & isfinite(P)), 95);
        hit = mean(P(isS) > thr);
        avg = meanCols(Z(isS, :, s));
        [~, ib] = max(avg .* pk);
        fprintf('   %-12s %14.1f %14.1f %21.0f%% %18.1f\n', names{s}, medianF(P(isS)), ...
                medianF(P(~isS)), 100 * hit, bins(ib));
        S.result.(names{s}) = struct('peakSound', medianF(P(isS)), 'peakControl', medianF(P(~isS)), ...
                                     'hitRate', hit, 'threshold', thr, 'peakTime', bins(ib));
        if hit > bestHit, bestHit = hit; best = names{s}; end
    end
    S.best = best;
    fprintf(['\n   Best signal: %s (%.0f%% of sounds stand out more than 95%% of control times).\n', ...
             '   Peak time = where the signal peaks relative to the logged time (timing check).\n'], ...
            best, 100 * bestHit);
    save(fullfile(opt.OutFolder, 'soundSignature_check.mat'), 'S');
    if opt.Plot, plotCheck(S); end
end


function [rel, mm] = eventSignals(vids, nF, fps, tOff, t0, opt, M, names)
% Signals for every real frame from t0-Win(1) to t0+Win(2).
    rel = []; mm = [];
    k = find(tOff <= t0, 1, 'last');
    i0 = round((t0 - tOff(k)) * fps(k)) + 1;
    i1 = i0 - round(opt.Win(1) * fps(k)) - 10; i2 = i0 + round(opt.Win(2) * fps(k));
    if i1 < 1 || i2 > nF(k), return; end
    v = VideoReader(vids{k});
    F = read(v, [i1 i2]);
    prev = []; prevRaw = [];
    for j = 1:size(F, 4)
        raw = F(:, :, 1, j);
        if ~isempty(prevRaw) && isDup(raw, prevRaw, opt.DupTol), continue; end
        cur = double(raw);
        if ~isempty(prev)
            m = signals(cur, prev, M);
            rel(end + 1, 1) = (i1 + j - 1 - i0) / fps(k); %#ok<AGROW>
            mm(end + 1, :) = cellfun(@(n) m.(n), names); %#ok<AGROW>
        end
        prev = cur; prevRaw = raw;
    end
end


% =========================================================================
function S = scanMode(vids, nF, fps, tOff, M, opt)
    sig = opt.Signal;
    if isempty(sig)
        f = fullfile(opt.OutFolder, 'soundSignature_check.mat');
        if exist(f, 'file'), tmp = load(f); sig = tmp.S.best; else, sig = 'speakerEdge'; end
    end
    fprintf('Scan with signal ''%s'', threshold z = %g, baseline %g s\n', sig, opt.Threshold, opt.Baseline);
    T = []; X = []; L = [];
    t0 = tic;
    for k = 1:numel(vids)
        v = VideoReader(vids{k});
        prev = []; prevRaw = []; i = 0;
        while hasFrame(v)
            raw = readFrame(v); i = i + 1;
            if size(raw, 3) == 3, raw = raw(:, :, 1); end
            if ~isempty(prevRaw) && isDup(raw, prevRaw, opt.DupTol), continue; end
            cur = double(raw);
            if ~isempty(prev)
                m = signals(cur, prev, M);
                T(end + 1, 1) = tOff(k) + (i - 1) / fps(k); %#ok<AGROW>
                X(end + 1, 1) = m.(sig); %#ok<AGROW>
                L(end + 1, 1) = median(cur(M.roi)) / max(median(prev(M.roi)), 1); %#ok<AGROW>
            end
            prev = cur; prevRaw = raw;
        end
        fprintf('  [%d/%d] %s (%.0f s)\n', k, numel(vids), shortName(vids{k}), toc(t0));
    end
    % robust z-score vs. the preceding baseline window
    Z = nan(size(X));
    dt = median(diff(T));
    nb = max(10, round(opt.Baseline / dt));
    for j = nb + 1:numel(X)
        b = X(j - nb:j - 2);                       % leave out the frame just before
        mu = median(b); sd = 1.4826 * median(abs(b - mu)) + eps;
        Z(j) = (X(j) - mu) / sd;
    end
    % peaks above threshold, at least MinGap apart (strongest first)
    cand = find(Z > opt.Threshold);
    [~, o] = sort(Z(cand), 'descend'); cand = cand(o);
    det = [];
    for c = cand'
        if isempty(det) || all(abs(T(det) - T(c)) >= opt.MinGap), det(end + 1) = c; end %#ok<AGROW>
    end
    det = sort(det);
    % light switches change the whole image: report them separately
    sw = false(size(det));
    for j = 1:numel(det)
        w = abs(T - T(det(j))) <= 2;
        sw(j) = any(abs(L(w) - 1) > 0.2);
    end
    if any(sw)
        fprintf('\n%d detection(s) at light switches, not counted:', sum(sw));
        fprintf(' %.1f', T(det(sw))); fprintf(' s\n');
    end
    S.lightSwitch = T(det(sw));
    det = det(~sw);
    S.signal = sig; S.t = T; S.value = X; S.z = Z;
    S.detected = T(det); S.detectedZ = Z(det);
    fprintf('\n%d candidate sound times (z > %g):\n', numel(det), opt.Threshold);
    for j = 1:numel(det)
        if isempty(opt.StartTime)
            fprintf('   %8.1f s  (z = %.1f)\n', T(det(j)), Z(det(j)));
        else
            fprintf('   %8.1f s  %s  (z = %.1f)\n', T(det(j)), ...
                    datestr(opt.StartTime + T(det(j)) / 86400, 'yyyy-mm-dd HH:MM:SS'), Z(det(j)));
        end
    end
    if ~isempty(opt.PlaybackLog) && ~isempty(opt.StartTime)
        tS = logTimes(opt.PlaybackLog, opt.StartTime);
        tS = tS(tS >= T(1) & tS <= T(end));
        hit = false(size(tS)); used = false(size(det));
        for j = 1:numel(tS)
            dd = abs(T(det) - tS(j));
            [m, q] = min(dd);
            if ~isempty(m) && m <= 3, hit(j) = true; used(q) = true; end
        end
        S.hits = sum(hit); S.misses = sum(~hit); S.falseAlarms = sum(~used);
        fprintf('\nAgainst the log: %d of %d sounds found (within 3 s), %d false alarms\n', ...
                S.hits, numel(tS), S.falseAlarms);
        if any(hit)
            off = arrayfun(@(x) nearestDiff(T(det), x), tS(hit));
            S.offsets = off;
            fprintf('Detected minus logged time: median %+.2f s (range %+.2f to %+.2f)\n', ...
                    median(off), min(off), max(off));
        end
    end
    if ~isempty(opt.StartTime) && ~isempty(det)
        f = fullfile(opt.OutFolder, 'RecoveredPlayback.txt');
        fid = fopen(f, 'w');
        for j = 1:numel(det)
            fprintf(fid, 'Sound at time %s\n', datestr(opt.StartTime + T(det(j)) / 86400, 'HH:MM:SS.FFF'));
        end
        fclose(fid);
        fprintf('Detected times written in log format to %s\n', f);
    end
    save(fullfile(opt.OutFolder, 'soundSignature_scan.mat'), 'S');
    if opt.Plot
        figure('Color', 'w', 'Name', 'Sound scan');
        plot(T / 3600, Z, 'k'); hold on
        plot(T(det) / 3600, Z(det), 'ro');
        yline(opt.Threshold, 'r:');
        xlabel('Time (h)'); ylabel(['z (' sig ')']); title('Candidate sound times');
    end
end


% =========================================================================
function plotCheck(S)
    figure('Color', 'w', 'Name', 'Sound signature check', 'Position', [80 80 1000 600]);
    for s = 1:numel(S.signals)
        subplot(2, 3, s); hold on
        plot(S.bins, meanCols(S.Z(~S.isSound, :, s)), 'Color', [0.5 0.5 0.5], 'LineWidth', 1.5);
        plot(S.bins, meanCols(S.Z(S.isSound, :, s)), 'r', 'LineWidth', 1.5);
        xline(0, 'k:'); xlabel('Time from logged sound (s)'); ylabel('z (vs. own baseline)');
        r = S.result.(S.signals{s});
        title(sprintf('%s: %.0f%% of sounds found', S.signals{s}, 100 * r.hitRate));
        legend({'control', 'sound'});
    end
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
end


function f = readOne(file, i)
    v = VideoReader(file); f = read(v, i);
end


function g = gray(f)
    if size(f, 3) == 3, g = f(:, :, 1); else, g = f; end
end


function d = isDup(a, b, tol)
    if tol == 0, d = isequal(a, b); else, d = max(abs(double(a(:)) - double(b(:)))) <= tol; end
end


function q = prctile_(x, p)
    x = sort(x(isfinite(x(:))));
    if isempty(x), q = NaN; return; end
    q = x(max(1, min(numel(x), round(p / 100 * numel(x)))));
end


function m = meanCols(X)
    m = nan(1, size(X, 2));
    for j = 1:size(X, 2)
        x = X(isfinite(X(:, j)), j);
        if ~isempty(x), m(j) = mean(x); end
    end
end


function m = medianF(x)
    x = x(isfinite(x)); if isempty(x), m = NaN; else, m = median(x); end
end


function d = nearestDiff(T, x)
    [~, q] = min(abs(T - x)); d = T(q) - x;
end


function s = shortName(f)
    [~, s] = fileparts(f);
end


function seedRandom(sd)
    if exist('rng', 'file') || exist('rng', 'builtin')
        rng(sd, 'twister');
    else
        rand('seed', sd); %#ok<RAND>
    end
end
