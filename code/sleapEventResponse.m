function R = sleapEventResponse(E, h5Folder, videos, varargin)
%SLEAPEVENTRESPONSE  Responses to playbacks from SLEAP (or DeepLabCut)
%positions WITHOUT identities: label swaps do not matter.
%
%   R = sleapEventResponse('T10-G4_20190731_15-27_events.csv', ...
%           'G:\...\H5_20190731_15-27', 'G:\...\10-Tadpoles_20190731_15-27\Videos')
%
%   E        the events.mat of the session from the earlier automatic
%            playback analysis (groupActivity(..., 'Events', true)), or the
%            event table of playbackEvents (struct or CSV: type, minutesIn,
%            phase). Sounds and their matched control times are taken from it.
%            OR the playback log itself (.txt, "Sound at time hh:mm:ss.fff"; a
%            cell list for several logs) with 'StartTime' = clock time of the
%            first frame: then 'NControls' control times per sound are drawn
%            from the TRACKED time, in the same phase (by the light schedule
%            'LightsOff'/'LightsOn'), >= 'MinDistanceMin' from any sound,
%            and not before 'ControlsFromMin' minutes into the recording (e.g.
%            only after the earphone was placed, so that sounds and controls
%            both have the object in the jar).
%   h5Folder SLEAP analysis .h5 files, matched to the videos by the video
%            name stored inside them
%   videos   the session's videos in order (folder or pattern); frame counts
%            and frame rate place every SLEAP frame in time
%
%   1. GROUP MOVEMENT: every 0.5 s around each event, the share of detected
%      animals that are moving (identity-free: an animal rests when some
%      detection lies within RestSpeedMm*1 s of it 1 s before and 1 s after;
%      frames with an animal missing nearby are not scored). Response =
%      mean in [0, RespWin) s minus mean in [-BaseWin, -1] s.
%   2. WAKING OF RESTING ANIMALS: every animal detected at the same spot
%      (within SameMm) throughout the 'RestBeforeS' s before the event. It
%      WOKE if, within RespWin s after, no detection is within WakeMm of that
%      spot in 2 consecutive frames that hold at least as many detections as
%      the event frame (so a missed animal does not count as waking).
%   Sounds are compared with the matched control times (same phase, no
%   sound): difference and its 95% confidence interval (bootstrap over
%   events for 1; Wilson / Newcombe interval and Fisher's exact test for 2).
%   The upper confidence limit is the largest response the data allow.
%
%   Options
%     'FrameRate'   real frames per second (default: video header)
%     'PxPerMm'     4.97      'RestSpeedMm' 2.5     'WakeMm' 5     'SameMm' 2
%     'RespWin' 3   'BaseWin' 10   'RestBeforeS' 10   'Pre' 30   'Post' 30
%     'BodyNodes'   {'tectum','left eye','right eye','gut'}
%     'Plot'        true
%     'Kept'        folder with the "<video>_kept.txt" logs (keptFrames.bat), if
%                   SLEAP ran on reduced videos (default: the videos folder).
%                   Without a log, a video with k times more frames than SLEAP
%                   is taken as every k-th frame. Positions are put on a
%                   regular 0.5-s grid (a dropped frame = unchanged image).
    p = inputParser;
    p.addParameter('FrameRate', []);
    p.addParameter('PxPerMm', 4.97);
    p.addParameter('RestSpeedMm', 2.5);
    p.addParameter('WakeMm', 5);
    p.addParameter('SameMm', 2);
    p.addParameter('RespWin', 3);
    p.addParameter('BaseWin', 10);
    p.addParameter('RestBeforeS', 10);
    p.addParameter('Pre', 30);
    p.addParameter('Post', 30);
    p.addParameter('BodyNodes', {'tectum', 'left eye', 'right eye', 'gut'});
    p.addParameter('Plot', true);
    p.addParameter('StartTime', []);
    p.addParameter('NControls', 3);
    p.addParameter('MinDistanceMin', 10);
    p.addParameter('LightsOff', '20:38');
    p.addParameter('LightsOn', '08:31');
    p.addParameter('ClockOffset', 0);
    p.addParameter('ControlsFromMin', 0);
    p.addParameter('Kept', []);
    p.parse(varargin{:}); opt = p.Results;
    rng(1);   % fixed seed: shuffle/rotation P values are the same in every run
    mm = opt.PxPerMm;

    % ---- positions on one time axis -------------------------------------
    [X, Y, t, fps, VI] = loadPositions(h5Folder, videos, opt);
    dtF = 1 / fps; lag = max(1, round(1 * fps));
    trk = any(isfinite(X), 2);
    fprintf('%d frames with positions (%.1f h tracked of %.1f h of video), %.2f animals per tracked frame, %.2f s per frame\n', ...
            sum(trk), sum(trk) * dtF / 3600, numel(t) * dtF / 3600, mean(sum(isfinite(X(trk, :)), 2)), dtF);

    % ---- events --------------------------------------------------------
    isLog = iscell(E) || ((ischar(E) || isstring(E)) && any(endsWith(lower(char(E)), {'.txt', '.log'})));
    if isLog
        E = eventsFromLog(E, t, X, opt, VI);
    elseif (ischar(E) || isstring(E)) && endsWith(lower(char(E)), '.mat')
        % events.mat from groupActivity(..., 'Events', true): time in s from the
        % first frame, type 'sound'/'control', phase 1 = light, 0 = dark
        L = load(char(E)); Ev = L.events;
        tp = strrep({Ev.type}, 'sound', 'playback');
        phs = repmat({'dark'}, 1, numel(Ev)); phs([Ev.phase] == 1) = {'light'};
        E = struct('type', tp, 'minutesIn', num2cell([Ev.time] / 60), 'phase', phs);
    elseif ischar(E) || isstring(E)
        T = readtable(char(E), 'TextType', 'char');
        E = struct('type', T.type, 'minutesIn', num2cell(T.minutesIn), 'phase', T.phase);
    end
    typ = lower({E.type}); ph = lower({E.phase}); tEv = [E.minutesIn] * 60;
    isSnd = strcmp(typ, 'playback');

    rel = (-opt.Pre:dtF:opt.Post);
    nE = numel(tEv); mov = nan(nE, numel(rel));
    nRestE = zeros(nE, 1); nWoke = zeros(nE, 1); inside = false(nE, 1);
    for e = 1:nE
        f0 = round((tEv(e) - t(1)) / dtF) + 1;
        if f0 - round((opt.Pre + 1) / dtF) < 1 || f0 + round((opt.Post + 1) / dtF) > numel(t), continue; end
        if mean(any(isfinite(X(f0 - round(opt.BaseWin / dtF):f0 + round(opt.RespWin / dtF), :)), 2)) < 0.9, continue; end
        inside(e) = true;
        for k = 1:numel(rel)
            f = f0 + round(rel(k) / dtF);
            mov(e, k) = movingShare(X, Y, f, lag, opt.RestSpeedMm * mm);
        end
        [nRestE(e), nWoke(e)] = waking(X, Y, f0, round(opt.RestBeforeS / dtF), round(opt.RespWin / dtF), ...
                                       opt.SameMm * mm, opt.WakeMm * mm, lag);
    end
    fprintf('%d of %d events inside the tracked time (%d playbacks, %d controls)\n', sum(inside), nE, ...
            sum(inside(:) & isSnd(:)), sum(inside(:) & ~isSnd(:)));
    post = rel >= 0 & rel < opt.RespWin; base = rel >= -opt.BaseWin & rel <= -1;
    resp = mean(mov(:, post), 2, 'omitnan') - mean(mov(:, base), 2, 'omitnan');

    % ---- summaries per phase ----------------------------------------------
    R = struct(); R.rel = rel; R.moving = mov; R.response = resp; R.isSound = isSnd(:); R.phase = ph(:);
    R.restingAtEvent = nRestE; R.woke = nWoke; R.inside = inside;
    rows = {};
    for P = {'light', 'dark', 'all'}
        w = inside(:) & (strcmp(P{1}, 'all') | strcmp(ph(:), P{1}));
        s = w & isSnd(:); c = w & ~isSnd(:);
        if sum(s) < 2 || sum(c) < 2, continue; end
        rs = resp(s); rc = resp(c);
        d = 100 * (mean(rs, 'omitnan') - mean(rc, 'omitnan'));
        ci = 100 * bootDiff(rs, rc);
        ks = sum(nWoke(s)); ns = sum(nRestE(s)); kc = sum(nWoke(c)); nc = sum(nRestE(c));
        [pdl, pdh] = newcombe(ks, ns, kc, nc);
        pf = fisher2(ks, ns - ks, kc, nc - kc);
        fprintf(['\n%s: %d playbacks, %d controls\n', ...
                 '  GROUP MOVEMENT (share moving, %g s after minus before)\n', ...
                 '    playbacks %+.1f, controls %+.1f percentage points; difference %+.1f (95%% CI %+.1f to %+.1f)\n', ...
                 '  WAKING of animals resting >= %g s before the event (left the spot within %g s)\n', ...
                 '    playbacks %d of %d (%.0f%%), controls %d of %d (%.0f%%); difference %+.1f (95%% CI %+.1f to %+.1f) percentage points, Fisher p = %.2g\n'], ...
                upper(P{1}), sum(s), sum(c), opt.RespWin, 100 * mean(rs, 'omitnan'), 100 * mean(rc, 'omitnan'), d, ci(1), ci(2), ...
                opt.RestBeforeS, opt.RespWin, ks, ns, 100 * ks / max(ns, 1), kc, nc, 100 * kc / max(nc, 1), ...
                100 * (ks / max(ns, 1) - kc / max(nc, 1)), 100 * pdl, 100 * pdh, pf);
        rows(end + 1, :) = {P{1}, sum(s), sum(c), d, ci(1), ci(2), ks, ns, kc, nc, ...
                            100 * (ks / max(ns, 1) - kc / max(nc, 1)), 100 * pdl, 100 * pdh, pf}; %#ok<AGROW>
    end
    if ~isempty(rows)
        R.table = cell2table(rows, 'VariableNames', {'phase', 'playbacks', 'controls', 'moveDiffPct', 'moveCIlo', 'moveCIhi', ...
            'wokeSound', 'restingSound', 'wokeControl', 'restingControl', 'wakeDiffPct', 'wakeCIlo', 'wakeCIhi', 'fisherP'});
        fprintf('\n  The upper confidence limits are the largest effects of the sounds that these data still allow.\n');
    end

    if opt.Plot
        figure('Color', 'w', 'Name', 'Playback responses (identity-free)');
        phs = {'light', 'dark'}; np = 0;
        for q = 1:2
            w = inside(:) & strcmp(ph(:), phs{q});
            if ~any(w & isSnd(:)), continue; end
            np = np + 1; subplot(1, 2, np); hold on
            plot(rel, 100 * mean(mov(w & ~isSnd(:), :), 1, 'omitnan'), 'Color', [0.6 0.6 0.6], 'LineWidth', 1.5);
            plot(rel, 100 * mean(mov(w & isSnd(:), :), 1, 'omitnan'), 'k', 'LineWidth', 1.5);
            xline(0, 'r:'); xlabel('time from event (s)'); ylabel('animals moving (%)');
            title(sprintf('%s (%d sounds)', phs{q}, sum(w & isSnd(:)))); legend({'controls', 'sounds'}, 'Box', 'off');
        end
    end
end


% =========================================================================
function m = movingShare(X, Y, f, lag, maxD)
% share of animals at frame f that move: no detection within maxD of it
% around t-1 s OR around t+1 s (nearest over 3 frames there, so one missed
% detection does not count as movement)
    a = isfinite(X(f, :)); m = NaN;
    if ~any(a), return; end
    x = X(f, a)'; y = Y(f, a)';
    db = nearestOver(X, Y, f - lag + (-1:1), x, y); dc = nearestOver(X, Y, f + lag + (-1:1), x, y);
    if all(isnan(db)) || all(isnan(dc)), return; end
    m = 1 - mean(db <= maxD & dc <= maxD);
end


function d = nearestOver(X, Y, fr, x, y)
    fr = fr(fr >= 1 & fr <= size(X, 1)); d = inf(numel(x), 1);
    for f = fr
        ok = isfinite(X(f, :)); if ~any(ok), continue; end
        d = min(d, min(hypot(x - X(f, ok), y - Y(f, ok)), [], 2));
    end
    d(isinf(d)) = NaN;
end


function [nRest, nWoke] = waking(X, Y, f0, nBefore, nAfter, sameD, wakeD, lag)
% resting = a detection within sameD of the spot in every frame of the
% nBefore frames up to f0 (gaps of up to lag frames allowed)
    nRest = 0; nWoke = 0;
    a = find(isfinite(X(f0, :)));
    nRef = sum(isfinite(X(f0, :)));
    for j = a
        x0 = X(f0, j); y0 = Y(f0, j); miss = 0; ok = true;
        for f = f0 - nBefore:f0 - 1
            d = min(hypot(X(f, :) - x0, Y(f, :) - y0));
            if isfinite(d) && d <= sameD, miss = 0; else, miss = miss + 1; end
            if miss > lag, ok = false; break; end
        end
        if ~ok, continue; end
        nRest = nRest + 1; run = 0;
        for f = f0 + 1:f0 + nAfter
            if sum(isfinite(X(f, :))) < nRef, run = 0; continue; end      % someone missing: no decision
            d = min(hypot(X(f, :) - x0, Y(f, :) - y0));
            if ~(d <= wakeD), run = run + 1; else, run = 0; end
            if run >= 2, nWoke = nWoke + 1; break; end
        end
    end
end


function [X, Y, t, fps, VI] = loadPositions(h5Folder, videos, opt)
    V = aviDir(videos);
    if isempty(V), error('sleapEventResponse:videos', 'No videos for %s', char(videos)); end
    F = dir(fullfile(h5Folder, '**', '*.h5'));
    keys = cell(1, numel(F));
    for k = 1:numel(F)
        f = fullfile(F(k).folder, F(k).name);
        try
            vp = cellstr(string(h5read(f, '/video_path'))); [~, keys{k}] = fileparts(regexprep(vp{1}, '[\x00\s]+$', ''));
        catch
            [~, keys{k}] = fileparts(F(k).name);
        end
        keys{k} = lower(regexprep(keys{k}, '(_edit|\.analysis)$', ''));
    end
    Xc = {}; Yc = {}; tc = {}; tOff = 0; fps = opt.FrameRate;
    keptDir = opt.Kept; if isempty(keptDir), keptDir = V(1).folder; end
    VI = struct('name', {}, 't0', {}, 't1', {}, 'tracked', {});
    for v = 1:numel(V)
        vf = fullfile(V(v).folder, V(v).name); [~, nm] = fileparts(V(v).name);
        nF = videoFrames(vf);
        if isempty(opt.FrameRate), r = VideoReader(vf); fpsV = r.FrameRate; else, fpsV = opt.FrameRate; end
        if isempty(fps), fps = fpsV; end
        j = find(strcmp(keys, lower(nm)), 1);
        tv = tOff + (0:nF - 1)' / fpsV;
        VI(end + 1) = struct('name', V(v).name, 't0', tOff, 't1', tOff + nF / fpsV, 'tracked', ~isempty(j)); %#ok<AGROW>
        tOff = tOff + nF / fpsV;
        if isempty(j)
            fprintf('  %s: no .h5 (gap)\n', V(v).name);
            step = max(1, round(fpsV / 2)); g = (1:step:nF)';
            Xc{end + 1} = nan(numel(g), 1); Yc{end + 1} = nan(numel(g), 1); tc{end + 1} = tv(g); %#ok<AGROW>
            continue
        end
        f = fullfile(F(j).folder, F(j).name);
        tr = h5read(f, '/tracks');                                      % frames x nodes x 2 x tracks
        if ndims(tr) < 4, tr = reshape(tr, size(tr, 1), size(tr, 2), size(tr, 3), 1); end
        nodes = lower(regexprep(cellstr(string(h5read(f, '/node_names'))), '[\s\x00]+$', ''));
        use = ismember(nodes, lower(opt.BodyNodes)); if ~any(use), use = true(size(nodes)); end
        x = squeeze(mean(tr(:, use, 1, :), 2, 'omitnan')); y = squeeze(mean(tr(:, use, 2, :), 2, 'omitnan'));
        if isvector(x), x = x(:); y = y(:); end
        nS = size(x, 1);
        if nS ~= nF
            kept = [];
            kf = fullfile(keptDir, [nm '_kept.txt']);
            if exist(kf, 'file')
                txt = fileread(kf);
                tok = regexp(txt, 'Parsed_showinfo[^\n]*?pts_time:\s*([-\d.eE]+)', 'tokens');
                kept = round(cellfun(@(c) str2double(c{1}), tok) * fpsV) + 1; kept = kept(:);
                if numel(kept) ~= nS, kept = []; end
            end
            if isempty(kept) && mod(nF, nS) == 0 || isempty(kept) && abs(nF / nS - round(nF / nS)) < 0.01
                kept = round((0:nS - 1)' * nF / nS) + 1;                 % every k-th frame
            end
            if isempty(kept)
                warning('sleapEventResponse:frames', '%s: %d SLEAP frames, %d video frames, no kept log - skipped.', V(v).name, nS, nF);
                x = nan(1, 1); y = x; kept = 1;
            end
            % regular grid: 0.5 s if the video holds copies, else every frame
            step = max(1, round(fpsV / 2));
            g = (1:step:nF)';
            idx = arrayfun(@(q) find(kept <= q, 1, 'last'), g, 'UniformOutput', false);
            idx(cellfun(@isempty, idx)) = {NaN}; idx = cell2mat(idx);
            xg = nan(numel(g), size(x, 2)); yg = xg; ok = isfinite(idx);
            xg(ok, :) = x(idx(ok), :); yg(ok, :) = y(idx(ok), :);
            x = xg; y = yg; tv = tv(g);
            if isempty(fps) || fps == fpsV, fps = fpsV / step; end
        end
        Xc{end + 1} = x; Yc{end + 1} = y; tc{end + 1} = tv; %#ok<AGROW>
    end
    w = max(cellfun(@(a) size(a, 2), Xc));
    pad = @(a) [a, nan(size(a, 1), w - size(a, 2))];
    X = cell2mat(cellfun(pad, Xc(:), 'UniformOutput', false));
    Y = cell2mat(cellfun(pad, Yc(:), 'UniformOutput', false));
    t = cell2mat(tc(:));
end


function ci = bootDiff(a, b)
    a = a(isfinite(a)); b = b(isfinite(b)); B = 2000; d = zeros(B, 1);
    rs = RandStream('mt19937ar', 'Seed', 1);
    for i = 1:B
        d(i) = mean(a(randi(rs, numel(a), numel(a), 1))) - mean(b(randi(rs, numel(b), numel(b), 1)));
    end
    d = sort(d); ci = [d(max(1, round(0.025 * B))), d(round(0.975 * B))];
end


function [lo, hi] = newcombe(k1, n1, k2, n2)
% 95% CI of p1 - p2 from Wilson intervals (Newcombe method 10)
    [l1, u1] = wilson(k1, n1); [l2, u2] = wilson(k2, n2);
    p1 = k1 / max(n1, 1); p2 = k2 / max(n2, 1);
    lo = (p1 - p2) - sqrt((p1 - l1) ^ 2 + (u2 - p2) ^ 2);
    hi = (p1 - p2) + sqrt((u1 - p1) ^ 2 + (p2 - l2) ^ 2);
end


function [l, u] = wilson(k, n)
    if n == 0, l = 0; u = 1; return; end
    z = 1.96; p = k / n; den = 1 + z ^ 2 / n;
    c = (p + z ^ 2 / (2 * n)) / den; h = z * sqrt(p * (1 - p) / n + z ^ 2 / (4 * n ^ 2)) / den;
    l = max(0, c - h); u = min(1, c + h);
end


function p = fisher2(a, b, c, d)
% two-sided Fisher exact test for [a b; c d]
    n = a + b + c + d; r1 = a + b; c1 = a + c;
    lo = max(0, c1 - (n - r1)); hi = min(r1, c1);
    lp = @(x) gammaln(r1 + 1) + gammaln(n - r1 + 1) + gammaln(c1 + 1) + gammaln(n - c1 + 1) ...
              - gammaln(n + 1) - gammaln(x + 1) - gammaln(r1 - x + 1) - gammaln(c1 - x + 1) - gammaln(n - r1 - c1 + x + 1);
    pr = exp(arrayfun(lp, lo:hi)); p0 = exp(lp(a));
    p = min(1, sum(pr(pr <= p0 * (1 + 1e-7))));
end


function E = eventsFromLog(logs, t, X, opt, VI)
% sounds from the playback log(s); controls drawn from tracked time
    if isempty(opt.StartTime), error('sleapEventResponse:start', 'Give ''StartTime'' (clock time of the first frame) with a playback log.'); end
    st = opt.StartTime; if ischar(st) || isstring(st), st = datenum(char(st), 'yyyy-mm-dd HH:MM:SS'); end
    if ~iscell(logs), logs = {char(logs)}; end
    tS = [];
    for q = 1:numel(logs)
        txt = fileread(logs{q});
        tk = regexp(txt, 'Sound at time\s+(\d{1,2}):(\d{2}):(\d{2}(?:\.\d+)?)', 'tokens');
        day = floor(st); prev = st - 1 / 24;
        for k = 1:numel(tk)
            tod = (str2double(tk{k}{1}) + str2double(tk{k}{2}) / 60 + str2double(tk{k}{3}) / 3600) / 24;
            c = day + tod;
            while c < prev, day = day + 1; c = day + tod; end
            tS(end + 1, 1) = (c - st) * 86400 + opt.ClockOffset; prev = c; %#ok<AGROW>
        end
    end
    tS = sort(tS);
    if ~isempty(tS)
        fprintf('Sounds in the log from %s to %s; per video (* = tracked):\n', datestr(st + tS(1) / 86400, 'dd mmm HH:MM'), datestr(st + tS(end) / 86400, 'dd mmm HH:MM'));
        for v = 1:numel(VI)
            w = tS >= VI(v).t0 & tS < VI(v).t1;
            if ~any(w), continue; end
            fprintf('  %s%s (%s-%s): %d sound(s) at %s\n', VI(v).name, ternaryStr(VI(v).tracked, ' *', ''), ...
                    datestr(st + VI(v).t0 / 86400, 'HH:MM'), datestr(st + VI(v).t1 / 86400, 'HH:MM'), sum(w), ...
                    strjoin(cellstr(datestr(st + tS(w) / 86400, 'HH:MM:SS')), ', '));
        end
    end
    tracked = any(isfinite(X), 2);
    win = [opt.Pre + 2, opt.Post + 2];
    okT = @(tt) tt >= t(1) + win(1) && tt <= t(end) - win(2) && ...
                mean(tracked(abs(t - tt) <= max(opt.BaseWin, opt.RespWin) + 2)) > 0.9;
    inT = arrayfun(okT, tS);
    fprintf('%d sounds in the log, %d inside the tracked time (%s - %s)\n', numel(tS), sum(inT), ...
            datestr(st + t(1) / 86400, 'dd mmm HH:MM'), datestr(st + t(end) / 86400, 'dd mmm HH:MM'));
    tS = tS(inT);
    off = sscanf(opt.LightsOff, '%d:%d'); on = sscanf(opt.LightsOn, '%d:%d');
    off = (off(1) * 60 + off(2)) / 1440; on = (on(1) * 60 + on(2)) / 1440;
    phaseOf = @(tt) 1 - double(mod(st + tt / 86400, 1) >= off || mod(st + tt / 86400, 1) < on);   % 1 = light
    rs = RandStream('mt19937ar', 'Seed', 1);
    tC = []; mC = [];
    for e = 1:numel(tS)
        for c = 1:opt.NControls
            for attempt = 1:2000
                tc = t(1) + win(1) + rand(rs) * (t(end) - t(1) - sum(win));
                if min(abs([tS; tC] - tc)) < opt.MinDistanceMin * 60, continue; end
                if tc < opt.ControlsFromMin * 60, continue; end
                if phaseOf(tc) ~= phaseOf(tS(e)) || ~okT(tc), continue; end
                tC(end + 1, 1) = tc; mC(end + 1, 1) = e; %#ok<AGROW>
                break
            end
        end
    end
    fprintf('%d control times drawn (%d per sound, same phase, >= %g min from any sound)\n', numel(tC), opt.NControls, opt.MinDistanceMin);
    tt = [tS; tC]; ty = [repmat({'playback'}, numel(tS), 1); repmat({'control'}, numel(tC), 1)];
    phs = arrayfun(@(x) ternaryStr(phaseOf(x) == 1, 'light', 'dark'), tt, 'UniformOutput', false);
    E = struct('type', ty, 'minutesIn', num2cell(tt / 60), 'phase', phs);
end


function s = ternaryStr(c, a, b)
    if c, s = a; else, s = b; end
end
